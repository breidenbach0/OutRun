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

import Accelerate
import CoreGraphics
import CoreLocation
import Foundation
import MapKit
import UIKit

private final class AreaHeatmapMemoryCaches: @unchecked Sendable {
    let densityCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 600
        return cache
    }()

    let imageCache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 400
        return cache
    }()
}

final class AreaHeatmapOverlay: NSObject, MKOverlay, @unchecked Sendable {

    static let tileDimension = 256
    static let minZoom = 2
    static let maxZoom = 15

    private static let sharedCaches = AreaHeatmapMemoryCaches()

    static func clearMemoryCaches() {
        sharedCaches.densityCache.removeAllObjects()
        sharedCaches.imageCache.removeAllObjects()
    }

    let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    let boundingMapRect = MKMapRect.world

    private let stateLock = NSLock()
    private var inFlightKeys: Set<String> = []
    private let subdomains = ["a", "b", "c"]

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = ExternalTileCache.urlCache
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 12
        config.httpAdditionalHeaders = ["User-Agent": "PaceTrack/2.0 (iOS)"]
        return URLSession(configuration: config)
    }()

    enum CachedTileResult {
        case image(CGImage)
        case empty
        case miss
    }

    func cachedTile(z: Int, x: Int, y: Int, palette: HeatmapPalette) -> CachedTileResult {
        let tileKey = "\(z)/\(x)/\(y)"
        let imageKey = "\(palette.rawValue)/\(tileKey)" as NSString
        if let cgImage = Self.sharedCaches.imageCache.object(forKey: imageKey) {
            return .image(cgImage)
        }

        if let densityData = Self.sharedCaches.densityCache.object(forKey: tileKey as NSString) as Data? {
            if densityData.isEmpty {
                return .empty
            }
            if let cgImage = Self.buildTileCGImage(densityData: densityData, palette: palette) {
                Self.sharedCaches.imageCache.setObject(cgImage, forKey: imageKey)
                return .image(cgImage)
            }
            return .empty
        }

        return .miss
    }

    func requestTile(z: Int, x: Int, y: Int, onReady: @escaping @Sendable (MKMapRect) -> Void) {
        let tileKey = "\(z)/\(x)/\(y)"
        let shouldStart: Bool = stateLock.withLock {
            if inFlightKeys.contains(tileKey) {
                return false
            }
            inFlightKeys.insert(tileKey)
            return true
        }
        guard shouldStart else { return }

        let subdomain = subdomains[(x + y) % subdomains.count]
        guard let url = URL(string: "https://gps-\(subdomain).tile.openstreetmap.org/lines/\(z)/\(x)/\(y).png") else {
            _ = stateLock.withLock { inFlightKeys.remove(tileKey) }
            return
        }

        let tileRect = Self.mapRect(forTileX: x, y: y, z: z)
        let session = self.session
        let densityCache = Self.sharedCaches.densityCache

        Task.detached(priority: .userInitiated) { [weak self] in
            defer {
                self?.finishInFlight(key: tileKey)
            }

            if let result = await Self.fetchAndProcessTile(url: url, session: session) {
                densityCache.setObject(result as NSData, forKey: tileKey as NSString)
                if !result.isEmpty {
                    onReady(tileRect)
                }
            }
        }
    }

    private func finishInFlight(key: String) {
        _ = stateLock.withLock { inFlightKeys.remove(key) }
    }

    static func mapRect(forTileX x: Int, y: Int, z: Int) -> MKMapRect {
        let tileCount = Double(1 << z)
        let tileWorldSize = MKMapSize.world.width / tileCount
        return MKMapRect(
            x: Double(x) * tileWorldSize,
            y: Double(y) * tileWorldSize,
            width: tileWorldSize,
            height: tileWorldSize
        )
    }

    private static func fetchAndProcessTile(url: URL, session: URLSession) async -> Data? {
        for attempt in 0..<2 {
            do {
                let (data, response) = try await session.data(from: url)
                if let httpResponse = response as? HTTPURLResponse {
                    if httpResponse.statusCode == 404 || httpResponse.statusCode == 204 {
                        return Data()
                    }
                    if httpResponse.statusCode == 429 || httpResponse.statusCode >= 500 {
                        if attempt == 0 {
                            try? await Task.sleep(for: .milliseconds(350))
                            continue
                        }
                        return nil
                    }
                    guard (200..<300).contains(httpResponse.statusCode) else {
                        return nil
                    }
                }
                guard !data.isEmpty else { return Data() }
                return extractDensityMap(fromPNGData: data) ?? Data()
            } catch {
                if attempt == 0 {
                    try? await Task.sleep(for: .milliseconds(350))
                    continue
                }
                return nil
            }
        }
        return nil
    }

    private static func extractDensityMap(fromPNGData pngData: Data) -> Data? {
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

        var blurred = [UInt8](repeating: 0, count: pixelCount)
        let blurSucceeded = alpha.withUnsafeMutableBufferPointer { srcPtr -> Bool in
            blurred.withUnsafeMutableBufferPointer { dstPtr -> Bool in
                guard let srcBase = unsafe srcPtr.baseAddress,
                      let dstBase = unsafe dstPtr.baseAddress
                else { return false }

                var srcBuffer = unsafe vImage_Buffer(
                    data: srcBase,
                    height: vImagePixelCount(height),
                    width: vImagePixelCount(width),
                    rowBytes: width
                )
                var dstBuffer = unsafe vImage_Buffer(
                    data: dstBase,
                    height: vImagePixelCount(height),
                    width: vImagePixelCount(width),
                    rowBytes: width
                )
                let error = unsafe vImageBoxConvolve_Planar8(
                    &srcBuffer,
                    &dstBuffer,
                    nil,
                    0,
                    0,
                    5,
                    5,
                    0,
                    vImage_Flags(kvImageEdgeExtend)
                )
                return error == kvImageNoError
            }
        }

        var density = [UInt8](repeating: 0, count: pixelCount)
        if blurSucceeded {
            for i in 0..<pixelCount {
                let orig = Int(alpha[i])
                let soft = (Int(blurred[i]) * 145) / 100
                let combined = min(255, max(orig, soft))
                density[i] = UInt8(combined)
            }
        } else {
            density = alpha
        }

        return Data(density)
    }

    private static func buildTileCGImage(densityData: Data, palette: HeatmapPalette) -> CGImage? {
        let width = tileDimension
        let height = tileDimension
        let pixelCount = width * height
        guard densityData.count == pixelCount else { return nil }

        let lut = HeatmapPalette.lut(for: palette)
        var outputRGBA = [UInt32](repeating: 0, count: pixelCount)
        var hasHeat = false

        densityData.withUnsafeBytes { rawBytes in
            guard let ptr = unsafe rawBytes.bindMemory(to: UInt8.self).baseAddress else { return }
            for i in 0..<pixelCount {
                let d = Int(unsafe ptr[i])
                if d > 0 {
                    outputRGBA[i] = lut[d]
                    hasHeat = true
                }
            }
        }
        guard hasHeat else { return nil }

        let rgbSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        return outputRGBA.withUnsafeMutableBytes { rawBytes -> CGImage? in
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
    }
}

final class AreaHeatmapOverlayRenderer: MKOverlayRenderer, @unchecked Sendable {

    private let configLock = NSLock()
    private var _palette: HeatmapPalette

    init(overlay: AreaHeatmapOverlay, palette: HeatmapPalette = .fire, alpha: CGFloat = 0.85) {
        self._palette = palette
        super.init(overlay: overlay)
        self.alpha = alpha
    }

    func update(palette: HeatmapPalette, alpha: CGFloat) {
        let needsRedraw = configLock.withLock { () -> Bool in
            let paletteChanged = _palette != palette
            _palette = palette
            return paletteChanged
        }
        if abs(self.alpha - alpha) > 0.001 {
            self.alpha = alpha
        }
        if needsRedraw {
            setNeedsDisplay()
        }
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let areaOverlay = overlay as? AreaHeatmapOverlay,
              mapRect.size.width > 0,
              mapRect.size.height > 0,
              zoomScale > 0
        else { return }

        let activePalette = configLock.withLock { _palette }
        let rawZoom = Int(round(log2(Double(zoomScale)) + 20.0))
        let z = max(AreaHeatmapOverlay.minZoom, min(AreaHeatmapOverlay.maxZoom, rawZoom))
        let maxIndex = (1 << z) - 1
        let tileWorldSize = MKMapSize.world.width / Double(1 << z)

        let minX = max(0, Int(floor(mapRect.minX / tileWorldSize)))
        let maxX = min(maxIndex, Int(floor((mapRect.maxX - 0.0001) / tileWorldSize)))
        let minY = max(0, Int(floor(mapRect.minY / tileWorldSize)))
        let maxY = min(maxIndex, Int(floor((mapRect.maxY - 0.0001) / tileWorldSize)))

        guard minX <= maxX, minY <= maxY else { return }

        for x in minX...maxX {
            for y in minY...maxY {
                let tileRect = AreaHeatmapOverlay.mapRect(forTileX: x, y: y, z: z)
                let destRect = rect(for: tileRect)

                switch areaOverlay.cachedTile(z: z, x: x, y: y, palette: activePalette) {
                case .image(let cgImage):
                    drawFlipped(cgImage, in: destRect, context: context)
                case .empty:
                    continue
                case .miss:
                    areaOverlay.requestTile(z: z, x: x, y: y) { [weak self] readyRect in
                        DispatchQueue.main.async {
                            self?.setNeedsDisplay(readyRect)
                        }
                    }
                    if let fallbackImage = findParentFallback(
                        overlay: areaOverlay,
                        z: z,
                        x: x,
                        y: y,
                        palette: activePalette
                    ) {
                        drawFlipped(fallbackImage, in: destRect, context: context)
                    }
                }
            }
        }
    }

    private func findParentFallback(
        overlay: AreaHeatmapOverlay,
        z: Int,
        x: Int,
        y: Int,
        palette: HeatmapPalette
    ) -> CGImage? {
        for dz in 1...3 {
            let parentZ = z - dz
            guard parentZ >= AreaHeatmapOverlay.minZoom else { break }
            let parentX = x >> dz
            let parentY = y >> dz

            if case .image(let parentImage) = overlay.cachedTile(z: parentZ, x: parentX, y: parentY, palette: palette) {
                let subCount = 1 << dz
                let subSize = Double(AreaHeatmapOverlay.tileDimension) / Double(subCount)
                let localX = x & (subCount - 1)
                let localY = y & (subCount - 1)
                let cropRect = CGRect(
                    x: Double(localX) * subSize,
                    y: Double(localY) * subSize,
                    width: subSize,
                    height: subSize
                )
                return parentImage.cropping(to: cropRect)
            }
        }
        return nil
    }

    private func drawFlipped(_ image: CGImage, in destRect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: destRect.minX, y: destRect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: destRect.size))
        context.restoreGState()
    }
}
