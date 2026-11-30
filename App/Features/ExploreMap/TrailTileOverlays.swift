//
// OutRun
// Copyright (C) 2026 Tim Fraedrich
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
import MapKit

enum ExternalTileCache {
    private static let cacheDirectoryURL: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("OutRunExternalTiles", isDirectory: true)
    }()

    static let urlCache: URLCache = URLCache(
        memoryCapacity: 80 * 1024 * 1024,
        diskCapacity: 250 * 1024 * 1024,
        directory: cacheDirectoryURL
    )

    static var diskUsage: Int {
        urlCache.currentDiskUsage
    }

    static func clear() {
        urlCache.removeAllCachedResponses()
        CustomURLTileOverlay.clearMemoryCache()
        AreaHeatmapOverlay.clearMemoryCaches()
    }
}

private final class CustomTileMemoryCache: @unchecked Sendable {
    let cache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 450
        return cache
    }()
}

final class CustomURLTileOverlay: MKTileOverlay, @unchecked Sendable {

    private static let sharedCache = CustomTileMemoryCache()

    static func clearMemoryCache() {
        sharedCache.cache.removeAllObjects()
    }

    private let subdomains: [String]

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = ExternalTileCache.urlCache
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 12
        config.httpAdditionalHeaders = ["User-Agent": "PaceTrack/2.0 (iOS)"]
        return URLSession(configuration: config)
    }()

    init(
        urlTemplate: String,
        subdomains: [String] = [],
        canReplaceMapContent: Bool,
        minimumZ: Int = 1,
        maximumZ: Int = 17
    ) {
        self.subdomains = subdomains
        super.init(urlTemplate: urlTemplate)
        self.canReplaceMapContent = canReplaceMapContent
        self.minimumZ = minimumZ
        self.maximumZ = maximumZ
        self.tileSize = CGSize(width: 256, height: 256)
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        guard let template = urlTemplate else {
            return super.url(forTilePath: path)
        }
        var urlString = template
            .replacingOccurrences(of: "{z}", with: "\(path.z)")
            .replacingOccurrences(of: "{x}", with: "\(path.x)")
            .replacingOccurrences(of: "{y}", with: "\(path.y)")
        if !subdomains.isEmpty {
            let sub = subdomains[(path.x + path.y) % subdomains.count]
            urlString = urlString.replacingOccurrences(of: "{s}", with: sub)
        }
        return URL(string: urlString) ?? super.url(forTilePath: path)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let cacheKey = "\(urlTemplate ?? "")/\(path.z)/\(path.x)/\(path.y)" as NSString
        let cache = Self.sharedCache.cache
        if let cached = cache.object(forKey: cacheKey) {
            result(cached as Data, nil)
            return
        }

        let callback = TileCallbackBox(result)
        let tileURL = url(forTilePath: path)
        let session = self.session

        Task.detached(priority: .userInitiated) {
            do {
                let (data, response) = try await session.data(from: tileURL)
                if let httpResponse = response as? HTTPURLResponse {
                    guard (200..<300).contains(httpResponse.statusCode) else {
                        callback.invoke(nil, URLError(.badServerResponse))
                        return
                    }
                }
                cache.setObject(data as NSData, forKey: cacheKey)
                callback.invoke(data, nil)
            } catch {
                callback.invoke(nil, error)
            }
        }
    }
}

private final class TileCallbackBox: @unchecked Sendable {
    private let closure: (Data?, (any Error)?) -> Void

    init(_ closure: @escaping (Data?, (any Error)?) -> Void) {
        self.closure = closure
    }

    func invoke(_ data: Data?, _ error: (any Error)?) {
        closure(data, error)
    }
}
