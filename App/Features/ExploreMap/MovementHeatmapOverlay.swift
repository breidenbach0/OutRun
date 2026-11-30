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
import CoreLocation
import MapKit
import OutRunCore

final class MovementHeatmapOverlay: NSObject, MKOverlay, @unchecked Sendable {

    struct Track: Sendable {
        let points: [MKMapPoint]
        let boundingRect: MKMapRect
    }

    let tracks: [Track]
    let coordinate: CLLocationCoordinate2D
    let boundingMapRect: MKMapRect

    init(coordinateTracks: [[CLLocationCoordinate2D]]) {
        var builtTracks: [Track] = []
        builtTracks.reserveCapacity(coordinateTracks.count)

        var unionRect = MKMapRect.null

        for coordinates in coordinateTracks {
            guard coordinates.count > 1 else { continue }
            let simplified = Self.downsample(coordinates, maxPoints: 900)
            var points: [MKMapPoint] = []
            points.reserveCapacity(simplified.count)

            var minX = Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude
            var maxX = -Double.greatestFiniteMagnitude
            var maxY = -Double.greatestFiniteMagnitude

            for coord in CoordinateConverter.displayCoordinates(for: simplified) where CLLocationCoordinate2DIsValid(coord) {
                let point = MKMapPoint(coord)
                points.append(point)
                minX = min(minX, point.x)
                minY = min(minY, point.y)
                maxX = max(maxX, point.x)
                maxY = max(maxY, point.y)
            }

            guard points.count > 1 else { continue }
            let rect = MKMapRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
            builtTracks.append(Track(points: points, boundingRect: rect))
            unionRect = unionRect.isNull ? rect : unionRect.union(rect)
        }

        self.tracks = builtTracks
        if unionRect.isNull {
            self.boundingMapRect = .null
            self.coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        } else {
            let expanded = unionRect.insetBy(dx: -5_000, dy: -5_000)
            self.boundingMapRect = expanded
            self.coordinate = MKMapPoint(x: expanded.midX, y: expanded.midY).coordinate
        }
        super.init()
    }

    private static func downsample(_ coordinates: [CLLocationCoordinate2D], maxPoints: Int) -> [CLLocationCoordinate2D] {
        guard coordinates.count > maxPoints, maxPoints > 2 else { return coordinates }
        let strideStep = Double(coordinates.count - 1) / Double(maxPoints - 1)
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(maxPoints)
        for index in 0..<(maxPoints - 1) {
            let sourceIndex = Int((Double(index) * strideStep).rounded(.down))
            result.append(coordinates[sourceIndex])
        }
        if let last = coordinates.last {
            result.append(last)
        }
        return result
    }
}

final class MovementHeatmapOverlayRenderer: MKOverlayRenderer, @unchecked Sendable {

    private static let tilePixelSize = 256

    private let configLock = NSLock()
    private var _palette: HeatmapPalette

    init(overlay: MovementHeatmapOverlay, palette: HeatmapPalette = .fire, alpha: CGFloat = 0.85) {
        self._palette = palette
        super.init(overlay: overlay)
        self.alpha = alpha
    }

    func update(palette: HeatmapPalette, alpha: CGFloat) {
        let needsRedraw = configLock.withLock { () -> Bool in
            let changed = _palette != palette
            _palette = palette
            return changed
        }
        if abs(self.alpha - alpha) > 0.001 {
            self.alpha = alpha
        }
        if needsRedraw {
            setNeedsDisplay()
        }
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let heatmapOverlay = overlay as? MovementHeatmapOverlay,
              !heatmapOverlay.tracks.isEmpty,
              mapRect.size.width > 0,
              mapRect.size.height > 0,
              zoomScale > 0
        else { return }

        let activePalette = configLock.withLock { _palette }

        let haloWidthInMapPoints = 16.0 / Double(zoomScale)
        let coreWidthInMapPoints = 4.5 / Double(zoomScale)
        let margin = max(haloWidthInMapPoints, 24.0 / Double(zoomScale))
        let searchRect = mapRect.insetBy(dx: -margin, dy: -margin)

        let visibleTracks = heatmapOverlay.tracks.filter { $0.boundingRect.intersects(searchRect) }
        guard !visibleTracks.isEmpty else { return }

        let width = Self.tilePixelSize
        let height = Self.tilePixelSize
        let pixelCount = width * height

        var grayBuffer = [UInt8](repeating: 0, count: pixelCount)
        let graySpace = CGColorSpaceCreateDeviceGray()
        let scaleX = CGFloat(width) / CGFloat(mapRect.size.width)
        let scaleY = CGFloat(height) / CGFloat(mapRect.size.height)
        let pixelScale = max(scaleX, scaleY)

        let haloPixelWidth = max(3.0, CGFloat(haloWidthInMapPoints) * pixelScale)
        let corePixelWidth = max(1.5, CGFloat(coreWidthInMapPoints) * pixelScale)

        let didDrawGray = grayBuffer.withUnsafeMutableBytes { rawGray -> Bool in
            guard let grayContext = unsafe CGContext(
                data: rawGray.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: graySpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }

            grayContext.setBlendMode(.plusLighter)
            grayContext.setLineCap(.round)
            grayContext.setLineJoin(.round)

            for track in visibleTracks {
                let path = CGMutablePath()
                for (index, mapPoint) in track.points.enumerated() {
                    let px = CGFloat(mapPoint.x - mapRect.minX) * scaleX
                    let py = CGFloat(mapPoint.y - mapRect.minY) * scaleY
                    if index == 0 {
                        path.move(to: CGPoint(x: px, y: py))
                    } else {
                        path.addLine(to: CGPoint(x: px, y: py))
                    }
                }

                grayContext.setStrokeColor(gray: 0.14, alpha: 1.0)
                grayContext.setLineWidth(haloPixelWidth)
                grayContext.addPath(path)
                grayContext.strokePath()

                grayContext.setStrokeColor(gray: 0.30, alpha: 1.0)
                grayContext.setLineWidth(corePixelWidth)
                grayContext.addPath(path)
                grayContext.strokePath()
            }
            return true
        }
        guard didDrawGray else { return }

        var rgbaBuffer = [UInt32](repeating: 0, count: pixelCount)
        let lut = HeatmapPalette.lut(for: activePalette)
        var hasHeat = false
        for idx in 0..<pixelCount {
            let intensity = Int(grayBuffer[idx])
            if intensity > 0 {
                rgbaBuffer[idx] = lut[intensity]
                hasHeat = true
            }
        }
        guard hasHeat else { return }

        let rgbSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let colorImage = rgbaBuffer.withUnsafeMutableBytes({ rawBytes -> CGImage? in
            guard let colorContext = unsafe CGContext(
                data: rawBytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: rgbSpace,
                bitmapInfo: bitmapInfo
            ) else { return nil }
            return colorContext.makeImage()
        }) else { return }

        let destRect = rect(for: mapRect)
        context.draw(colorImage, in: destRect)
    }
}
