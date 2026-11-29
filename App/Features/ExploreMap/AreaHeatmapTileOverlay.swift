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

import CoreGraphics
import Foundation
import MapKit
import SwiftUI
import UIKit

enum ExploreHeatmapMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case area
    case personal
    case combined
    case off

    var id: String { rawValue }

    var isEnabled: Bool { self != .off }
    var showsArea: Bool { self == .area || self == .combined }
    var showsPersonal: Bool { self == .personal || self == .combined }

    var titleKey: LocalizedStringKey {
        switch self {
        case .area: "map_heatmap_mode_area"
        case .personal: "map_heatmap_mode_personal"
        case .combined: "map_heatmap_mode_combined"
        case .off: "map_heatmap_mode_off"
        }
    }

    var systemImage: String {
        switch self {
        case .area: "flame.fill"
        case .personal: "figure.run"
        case .combined: "flame.circle.fill"
        case .off: "flame"
        }
    }
}

final class AreaHeatmapTileOverlay: MKTileOverlay, @unchecked Sendable {

    private static let tileDimension = 256

    private static let emptyTilePNG: Data = {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var pixel: UInt32 = 0
        let data = unsafe withUnsafeMutableBytes(of: &pixel) { rawBytes -> Data? in
            guard let ctx = unsafe CGContext(
                data: rawBytes.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ),
            let image = ctx.makeImage()
            else { return nil }
            return UIImage(cgImage: image).pngData()
        }
        return data ?? Data()
    }()

    /// Strava-inspired premultiplied RGBA8888 LUT for area movement traction.
    private static let heatLUT: [UInt32] = {
        var lut = [UInt32](repeating: 0, count: 256)
        for index in 1..<256 {
            let t = Double(index) / 255.0
            let r: Double
            let g: Double
            let b: Double
            let a: Double

            switch t {
            case ..<0.25:
                let u = t / 0.25
                r = 0.92 + 0.08 * u
                g = 0.16 + 0.18 * u
                b = 0.02
                a = 0.30 + 0.40 * u
            case 0.25..<0.6:
                let u = (t - 0.25) / 0.35
                r = 1.0
                g = 0.34 + 0.44 * u
                b = 0.02 + 0.08 * u
                a = 0.70 + 0.22 * u
            case 0.6..<0.88:
                let u = (t - 0.6) / 0.28
                r = 1.0
                g = 0.78 + 0.18 * u
                b = 0.10 + 0.45 * u
                a = 0.92 + 0.06 * u
            default:
                let u = (t - 0.88) / 0.12
                r = 1.0
                g = 0.96 + 0.04 * u
                b = 0.55 + 0.40 * u
                a = 0.98
            }

            let red = UInt32((r * a * 255.0).rounded().clamped(to: 0...255))
            let green = UInt32((g * a * 255.0).rounded().clamped(to: 0...255))
            let blue = UInt32((b * a * 255.0).rounded().clamped(to: 0...255))
            let alpha = UInt32((a * 255.0).rounded().clamped(to: 0...255))

            lut[index] = red | (green << 8) | (blue << 16) | (alpha << 24)
        }
        return lut
    }()

    private let cache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 400
        return cache
    }()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(
            memoryCapacity: 50 * 1024 * 1024,
            diskCapacity: 150 * 1024 * 1024
        )
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpAdditionalHeaders = ["User-Agent": "OutRun/2.0 (iOS)"]
        return URLSession(configuration: config)
    }()

    init() {
        super.init(urlTemplate: "https://gps-tile.openstreetmap.org/lines/{z}/{x}/{y}.png")
        self.canReplaceMapContent = false
        self.minimumZ = 2
        self.maximumZ = 18
        self.tileSize = CGSize(width: Self.tileDimension, height: Self.tileDimension)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let cacheKey = "\(path.z)/\(path.x)/\(path.y)" as NSString
        if let cached = cache.object(forKey: cacheKey) {
            result(cached as Data, nil)
            return
        }

        let callback = CallbackBox(result)
        let tileURL = url(forTilePath: path)
        let session = self.session
        let cache = self.cache

        Task.detached(priority: .userInitiated) {
            do {
                let (data, response) = try await session.data(from: tileURL)
                if let httpResponse = response as? HTTPURLResponse {
                    if httpResponse.statusCode == 404 || httpResponse.statusCode == 204 {
                        let empty = Self.emptyTilePNG
                        cache.setObject(empty as NSData, forKey: cacheKey)
                        callback.invoke(empty, nil)
                        return
                    }
                    guard (200..<300).contains(httpResponse.statusCode) else {
                        callback.invoke(nil, URLError(.badServerResponse))
                        return
                    }
                }

                guard !data.isEmpty else {
                    let empty = Self.emptyTilePNG
                    cache.setObject(empty as NSData, forKey: cacheKey)
                    callback.invoke(empty, nil)
                    return
                }

                let output = Self.recolorTileToHeatmap(pngData: data) ?? Self.emptyTilePNG
                cache.setObject(output as NSData, forKey: cacheKey)
                callback.invoke(output, nil)
            } catch {
                callback.invoke(nil, error)
            }
        }
    }

    private static func recolorTileToHeatmap(pngData: Data) -> Data? {
        guard let sourceImage = UIImage(data: pngData)?.cgImage else { return nil }
        let width = tileDimension
        let height = tileDimension
        let pixelCount = width * height

        let rgbSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        var sourceRGBA = [UInt8](repeating: 0, count: pixelCount * 4)
        let decoded = sourceRGBA.withUnsafeMutableBytes { rawBytes -> Bool in
            guard let ctx = unsafe CGContext(
                data: rawBytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: rgbSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            ctx.draw(sourceImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard decoded else { return nil }

        var alpha = [UInt8](repeating: 0, count: pixelCount)
        var maxAlpha: UInt8 = 0
        for i in 0..<pixelCount {
            let a = sourceRGBA[i * 4 + 3]
            alpha[i] = a
            if a > maxAlpha { maxAlpha = a }
        }
        guard maxAlpha > 0 else { return nil }

        let blurred = boxBlur(alpha, width: width, height: height, radius: 2)

        var outputRGBA = [UInt32](repeating: 0, count: pixelCount)
        let lut = heatLUT
        for i in 0..<pixelCount {
            let orig = Int(alpha[i])
            let soft = (blurred[i] * 145) / 100
            let density = min(255, max(orig, soft))
            if density > 0 {
                outputRGBA[i] = lut[density]
            }
        }

        let outImage = outputRGBA.withUnsafeMutableBytes { rawBytes -> CGImage? in
            guard let ctx = unsafe CGContext(
                data: rawBytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: rgbSpace,
                bitmapInfo: bitmapInfo
            ) else { return nil }
            return ctx.makeImage()
        }
        return outImage.flatMap { UIImage(cgImage: $0).pngData() }
    }

    private static func boxBlur(_ input: [UInt8], width: Int, height: Int, radius: Int) -> [Int] {
        let count = width * height
        var horiz = [Int](repeating: 0, count: count)
        var vert = [Int](repeating: 0, count: count)

        for y in 0..<height {
            let rowStart = y * width
            for x in 0..<width {
                let lo = max(0, x - radius)
                let hi = min(width - 1, x + radius)
                var sum = 0
                for kx in lo...hi {
                    sum += Int(input[rowStart + kx])
                }
                horiz[rowStart + x] = sum / (hi - lo + 1)
            }
        }

        for y in 0..<height {
            let lo = max(0, y - radius)
            let hi = min(height - 1, y + radius)
            let span = hi - lo + 1
            for x in 0..<width {
                var sum = 0
                for ky in lo...hi {
                    sum += horiz[ky * width + x]
                }
                vert[y * width + x] = sum / span
            }
        }

        return vert
    }
}

private final class CallbackBox: @unchecked Sendable {
    private let closure: (Data?, (any Error)?) -> Void

    init(_ closure: @escaping (Data?, (any Error)?) -> Void) {
        self.closure = closure
    }

    func invoke(_ data: Data?, _ error: (any Error)?) {
        closure(data, error)
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
