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
    case authenticationFailed
    case serverError(statusCode: Int, message: String?)

    var errorDescription: String? {
        switch self {
        case .notConfigured: String(localized: "endurain_error_not_configured")
        case .invalidServerURL: String(localized: "endurain_error_invalid_url")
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
        guard let apiRoot = currentAPIRoot() else {
            throw EndurainSyncError.invalidServerURL
        }
        let endpoint = apiRoot.appendingPathComponent("users/me")
        var request = try await authorizedRequest(url: endpoint, method: "GET", apiRoot: apiRoot)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SyncError.networkError
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            if authMethod == .password, let token = try? await loginAndStoreToken(apiRoot: apiRoot) {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                let (_, retryResponse) = try await URLSession.shared.data(for: request)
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

        var (data, response) = try await URLSession.shared.data(for: request)
        var http = response as? HTTPURLResponse

        if (http?.statusCode == 401 || http?.statusCode == 403), authMethod == .password {
            let freshToken = try await loginAndStoreToken(apiRoot: apiRoot)
            request.setValue("Bearer \(freshToken)", forHTTPHeaderField: "Authorization")
            (data, response) = try await URLSession.shared.data(for: request)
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

    static func normalizedAPIRoot(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              components.host?.isEmpty == false
        else { return nil }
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
        return components.url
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

        let (data, response) = try await URLSession.shared.data(for: request)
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
