//
// OutRun
// Copyright (C) 2026 agnoss
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. If not, see https://www.gnu.org/licenses/.
//

import Foundation
import GPXKit
import Network
import OSLog
import OutRunCore

enum EndurainAuthMethod: Int, Codable, CaseIterable, Identifiable, Sendable {
    case apiKey = 0
    case password = 1

    var id: Int { rawValue }
}

enum EndurainSyncError: LocalizedError, Sendable {
    case notConfigured
    case invalidServerURL
    case insecureServerURL
    case authenticationFailed
    case serverError(statusCode: Int, message: String?)

    var errorDescription: String? {
        switch self {
        case .notConfigured: String(localized: "endurain_error_not_configured")
        case .invalidServerURL: String(localized: "endurain_error_invalid_url")
        case .insecureServerURL: String(localized: "endurain_error_insecure_url")
        case .authenticationFailed: String(localized: "endurain_error_auth_failed")
        case .serverError(let code, let message):
            if let message, !message.isEmpty {
                "HTTP \(code): \(message)"
            } else {
                "HTTP \(code)"
            }
        }
    }
}

@Observable
final class EndurainSyncService: SyncService, @unchecked Sendable {

    static let serviceIdentifier = "com.agnoss.pacetrack.endurain"

    private static let serverURLKey = "com.agnoss.pacetrack.endurain.serverURL"
    private static let authMethodKey = "com.agnoss.pacetrack.endurain.authMethod"
    private static let usernameKey = "com.agnoss.pacetrack.endurain.username"
    private static let syncModeKey = "com.agnoss.pacetrack.endurain.syncMode"

    private let logger = Logger(category: "EndurainSyncService")
    private let stateLock = NSLock()

    let identifier = EndurainSyncService.serviceIdentifier
    let relevantAttributes: Set<PartialKeyPath<Workout> & Sendable> = [
        \.type, \.distance, \.startDate, \.endDate, \.name, \.comment
    ]

    private var _delegate: (any SyncDelegate)?
    private(set) var serverURL: String = ""
    private(set) var authMethod: EndurainAuthMethod = .apiKey
    private(set) var username: String = ""
    private(set) var cachedOutwardSyncMode: SyncMode = .disabled

    var outwardSyncMode: SyncMode {
        get async {
            stateLock.withLock { cachedOutwardSyncMode }
        }
    }

    var isAuthorizedToSyncOutward: Bool {
        get async {
            stateLock.withLock { isConfiguredUnlocked }
        }
    }

    var isConfigured: Bool {
        stateLock.withLock { isConfiguredUnlocked }
    }

    private var isConfiguredUnlocked: Bool {
        guard let url = Self.normalizedAPIRoot(from: serverURL), !url.absoluteString.isEmpty else {
            return false
        }
        switch authMethod {
        case .apiKey:
            return !(EndurainKeychain.load(for: .apiKey) ?? "").isEmpty
        case .password:
            let hasUser = !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasCreds = !(EndurainKeychain.load(for: .password) ?? "").isEmpty
                || !(EndurainKeychain.load(for: .accessToken) ?? "").isEmpty
            return hasUser && hasCreds
        }
    }

    func initialize(with delegate: any SyncDelegate) async throws {
        stateLock.withLock {
            _delegate = delegate
            serverURL = (delegate.devicePreference(for: Self.serverURLKey) as? String) ?? ""
            if let rawMethod = delegate.devicePreference(for: Self.authMethodKey) as? Int,
               let parsed = EndurainAuthMethod(rawValue: rawMethod) {
                authMethod = parsed
            }
            username = (delegate.devicePreference(for: Self.usernameKey) as? String) ?? ""
            if let modeData = delegate.devicePreference(for: Self.syncModeKey) as? Data,
               let decoded = try? JSONDecoder().decode(SyncMode.self, from: modeData) {
                cachedOutwardSyncMode = decoded
            }
        }
        // Keychain items survive deleting the app while the preferences above do not. Without a configured server the
        // stored credentials are leftovers (e.g. from a previous installation) and must not be reused or pre-filled.
        if stateLock.withLock({ serverURL.isEmpty }) {
            EndurainKeychain.clearAll()
        }
    }

    func deinitialize() async {
        disconnect()
        stateLock.withLock { _delegate = nil }
    }

    func configure(
        serverURL: String,
        authMethod: EndurainAuthMethod,
        apiKey: String,
        username: String,
        password: String
    ) {
        let trimmedURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        stateLock.withLock {
            self.serverURL = trimmedURL
            self.authMethod = authMethod
            self.username = trimmedUser
            _delegate?.setDevicePreference(trimmedURL, for: Self.serverURLKey)
            _delegate?.setDevicePreference(authMethod.rawValue, for: Self.authMethodKey)
            _delegate?.setDevicePreference(trimmedUser, for: Self.usernameKey)
        }
        switch authMethod {
        case .apiKey:
            EndurainKeychain.save(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: .apiKey)
        case .password:
            if !password.isEmpty {
                EndurainKeychain.save(password, for: .password)
                EndurainKeychain.save("", for: .accessToken)
            }
        }
    }

    func setOutwardSyncMode(_ mode: SyncMode) {
        stateLock.withLock {
            cachedOutwardSyncMode = mode
            if let data = try? JSONEncoder().encode(mode) {
                _delegate?.setDevicePreference(data, for: Self.syncModeKey)
            }
        }
    }

    func disconnect() {
        EndurainKeychain.clearAll()
        stateLock.withLock {
            serverURL = ""
            username = ""
            cachedOutwardSyncMode = .disabled
            _delegate?.setDevicePreference("", for: Self.serverURLKey)
            _delegate?.setDevicePreference("", for: Self.usernameKey)
            if let data = try? JSONEncoder().encode(SyncMode.disabled) {
                _delegate?.setDevicePreference(data, for: Self.syncModeKey)
            }
        }
    }

    func testConnection() async throws {
        let raw = stateLock.withLock { serverURL }
        let apiRoot: URL
        switch Self.validateServerURL(raw) {
        case .valid(let url): apiRoot = url
        case .insecure: throw EndurainSyncError.insecureServerURL
        case .invalid: throw EndurainSyncError.invalidServerURL
        }
        let endpoint = apiRoot.appendingPathComponent("users/me")
        var request = try await authorizedRequest(url: endpoint, method: "GET", apiRoot: apiRoot)
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SyncError.networkError
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            if authMethod == .password, let token = try? await loginAndStoreToken(apiRoot: apiRoot) {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                let (_, retryResponse) = try await Self.session.data(for: request)
                guard let retryHTTP = retryResponse as? HTTPURLResponse, (200..<300).contains(retryHTTP.statusCode) else {
                    throw EndurainSyncError.authenticationFailed
                }
                return
            }
            throw EndurainSyncError.authenticationFailed
        }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8)
            throw EndurainSyncError.serverError(statusCode: http.statusCode, message: msg)
        }
    }

    func upsert(_ workout: RawWorkout, replacingNewerVersion: Bool) async throws -> (id: String?, url: String?) {
        guard let apiRoot = currentAPIRoot() else {
            throw EndurainSyncError.notConfigured
        }
        let gpxString = GPXExporter(track: GPXTrack(from: workout), creatorName: "PaceTrack").xmlString
        guard let gpxData = gpxString.data(using: .utf8) else {
            throw SyncError.unknown
        }

        let boundary = "PaceTrackBoundary-\(UUID().uuidString)"
        let uploadURL = apiRoot.appendingPathComponent("activities/upload")
        var body = Data()
        body.append("--\(boundary)\r\n".utf8)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"pacetrack-\(workout.id.uuidString).gpx\"\r\n".utf8)
        body.append("Content-Type: application/gpx+xml\r\n\r\n".utf8)
        body.append(gpxData)
        body.append("\r\n--\(boundary)--\r\n".utf8)

        var request = try await authorizedRequest(url: uploadURL, method: "POST", apiRoot: apiRoot)
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(workout.id.uuidString, forHTTPHeaderField: "Idempotency-Key")
        request.httpBody = body

        var (data, response) = try await Self.session.data(for: request)
        var http = response as? HTTPURLResponse

        if (http?.statusCode == 401 || http?.statusCode == 403), authMethod == .password {
            let freshToken = try await loginAndStoreToken(apiRoot: apiRoot)
            request.setValue("Bearer \(freshToken)", forHTTPHeaderField: "Authorization")
            (data, response) = try await Self.session.data(for: request)
            http = response as? HTTPURLResponse
        }

        guard let http else { throw SyncError.networkError }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw SyncError.authenticationRequired
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8)
            logger.error("Endurain upload failed with status \(http.statusCode): \(message ?? "")")
            throw EndurainSyncError.serverError(statusCode: http.statusCode, message: message)
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let externalID: String?
            if let activityId = json["activity_id"] {
                externalID = String(describing: activityId)
            } else if let jobId = json["id"] {
                externalID = String(describing: jobId)
            } else {
                externalID = nil
            }
            return (externalID, externalID.map { serverBaseURL(from: apiRoot).appendingPathComponent("activity/\($0)").absoluteString })
        }
        return (nil, nil)
    }

    func delete(workoutWith identifier: UUID) async throws {
        // Endurain does not require deleting remote records when deleting local copies.
    }

    func fetchWorkout(for mapping: RawSyncServiceMapping) async throws -> RawWorkout {
        throw SyncError.workoutNotFoundOnService
    }

    // MARK: Networking Helpers

    private func currentAPIRoot() -> URL? {
        let raw = stateLock.withLock { serverURL }
        return Self.normalizedAPIRoot(from: raw)
    }

    enum ServerURLValidation: Equatable {
        case valid(URL)
        /// A plain `http://` URL for a server that is not on the local network.
        case insecure
        case invalid
    }

    /// An ephemeral session (no cookies or response cache on disk) that refuses redirects which would send the credentials
    /// in the request headers to another host or downgrade the connection from https to http.
    private static let session = URLSession(
        configuration: .ephemeral,
        delegate: EndurainRedirectPolicy(),
        delegateQueue: nil
    )

    static func normalizedAPIRoot(from raw: String) -> URL? {
        guard case .valid(let url) = validateServerURL(raw) else { return nil }
        return url
    }

    /// Validates the server URL entered by the user. `https` is required, except for servers on the local network (private
    /// and link-local IP addresses, `localhost`, `.local` and unqualified host names), which are commonly reached over plain
    /// `http`. App Transport Security blocks plain `http` to other host names anyway.
    static func validateServerURL(_ raw: String) -> ServerURLValidation {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty
        else { return .invalid }
        if scheme == "http", !isLocalNetworkHost(host) {
            return .insecure
        }
        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        if !path.hasSuffix("/api/v1") {
            path += "/api/v1"
        }
        components.path = path
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil
        guard let url = components.url else { return .invalid }
        return .valid(url)
    }

    /// Returns the stored link to an activity if it points to the configured Endurain server. Links are restored from
    /// backups, which are untrusted input, so any other URL (another host or scheme such as `tel:` or `pacetrack:`) is
    /// rejected instead of being opened.
    func trustedActivityURL(from string: String?) -> URL? {
        Self.trustedActivityURL(from: string, serverURL: stateLock.withLock { serverURL })
    }

    static func trustedActivityURL(from string: String?, serverURL: String) -> URL? {
        guard let string, let url = URL(string: string),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(),
              let serverRoot = normalizedAPIRoot(from: serverURL),
              host == serverRoot.host?.lowercased(),
              scheme == serverRoot.scheme?.lowercased()
        else { return nil }
        return url
    }

    /// Whether the host is only reachable on the local network (or a private overlay network such as Tailscale).
    static func isLocalNetworkHost(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if let ipv4 = IPv4Address(host) {
            let bytes = [UInt8](ipv4.rawValue)
            guard bytes.count == 4 else { return false }
            switch (bytes[0], bytes[1]) {
            case (10, _), (127, _): return true
            case (172, 16...31): return true
            case (192, 168): return true
            case (169, 254): return true
            case (100, 64...127): return true // carrier-grade NAT range, used by Tailscale
            default: return false
            }
        }
        if let ipv6 = IPv6Address(host) {
            let bytes = [UInt8](ipv6.rawValue)
            guard bytes.count == 16 else { return false }
            return ipv6.isLoopback
                || ipv6.isLinkLocal
                || (bytes[0] & 0xFE) == 0xFC // unique local addresses fc00::/7
        }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") {
            return true
        }
        // Unqualified host names (e.g. "nas") only resolve on the local network. Purely numeric "names" are excluded, as the
        // resolver treats them as IPv4 addresses in decimal or hex notation (e.g. 134744072 or 0x08080808 is 8.8.8.8).
        let looksNumeric = host.allSatisfy(\.isNumber) || host.hasPrefix("0x")
        return !host.contains(".") && !host.contains(":") && !looksNumeric
    }

    /// Whether following a redirect keeps the request on the same server without downgrading from https to http.
    static func isAllowedRedirect(from original: URL?, to target: URL?) -> Bool {
        guard let original, let target,
              let originalScheme = original.scheme?.lowercased(), let targetScheme = target.scheme?.lowercased(),
              let originalHost = original.host?.lowercased(), originalHost == target.host?.lowercased()
        else { return false }
        switch (originalScheme, targetScheme) {
        case ("https", "https"), ("http", "http"):
            return effectivePort(of: original) == effectivePort(of: target)
        case ("http", "https"):
            return true
        default:
            return false
        }
    }

    private static func effectivePort(of url: URL) -> Int? {
        url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
    }

    private func serverBaseURL(from apiRoot: URL) -> URL {
        let path = apiRoot.path
        if path.hasSuffix("/api/v1") {
            return apiRoot.deletingLastPathComponent().deletingLastPathComponent()
        }
        return apiRoot
    }

    private func authorizedRequest(url: URL, method: String, apiRoot: URL) async throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        let methodType = stateLock.withLock { authMethod }
        switch methodType {
        case .apiKey:
            guard let apiKey = EndurainKeychain.load(for: .apiKey), !apiKey.isEmpty else {
                throw EndurainSyncError.notConfigured
            }
            request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        case .password:
            let token: String
            if let cached = EndurainKeychain.load(for: .accessToken), !cached.isEmpty {
                token = cached
            } else {
                token = try await loginAndStoreToken(apiRoot: apiRoot)
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func loginAndStoreToken(apiRoot: URL) async throws -> String {
        let user = stateLock.withLock { username }
        guard !user.isEmpty, let password = EndurainKeychain.load(for: .password), !password.isEmpty else {
            throw EndurainSyncError.notConfigured
        }
        let loginURL = apiRoot.appendingPathComponent("login")
        var request = URLRequest(url: loginURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("mobile", forHTTPHeaderField: "X-Client-Type")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "username", value: user),
            URLQueryItem(name: "password", value: password)
        ]
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SyncError.networkError }
        guard (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String,
              !token.isEmpty
        else {
            throw EndurainSyncError.authenticationFailed
        }
        EndurainKeychain.save(token, for: .accessToken)
        return token
    }
}

private extension Data {
    mutating func append(_ utf8: String.UTF8View) {
        append(contentsOf: utf8)
    }
}

/// Only follows redirects that stay on the same server, so the API key or bearer token in the request headers is never
/// forwarded to another host or sent over a downgraded http connection.
private final class EndurainRedirectPolicy: NSObject, URLSessionTaskDelegate, Sendable {

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let original = task.originalRequest?.url ?? response.url
        completionHandler(EndurainSyncService.isAllowedRedirect(from: original, to: request.url) ? request : nil)
    }
}
