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

            for coord in simplified where CLLocationCoordinate2DIsValid(coord) {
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

final class MovementHeatmapOverlayRenderer: MKOverlayRenderer {

    private static let tilePixelSize = 256

    /// Precomputed 256-entry premultiplied RGBA8888 lookup table for Strava-style thermal heat rendering.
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
                r = 0.90 + 0.10 * u
                g = 0.14 + 0.18 * u
                b = 0.02
                a = 0.28 + 0.42 * u
            case 0.25..<0.6:
                let u = (t - 0.25) / 0.35
                r = 1.0
                g = 0.32 + 0.46 * u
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
                b = 0.55 + 0.42 * u
                a = 0.98
            }

            let red = UInt32((r * a * 255.0).rounded().clamped(to: 0...255))
            let green = UInt32((g * a * 255.0).rounded().clamped(to: 0...255))
            let blue = UInt32((b * a * 255.0).rounded().clamped(to: 0...255))
            let alpha = UInt32((a * 255.0).rounded().clamped(to: 0...255))

            // Little-endian RGBA8888 (byteOrder32Big | premultipliedLast expects R at lowest byte)
            lut[index] = red | (green << 8) | (blue << 16) | (alpha << 24)
        }
        return lut
    }()

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let heatmapOverlay = overlay as? MovementHeatmapOverlay,
              !heatmapOverlay.tracks.isEmpty,
              mapRect.size.width > 0,
              mapRect.size.height > 0,
              zoomScale > 0
        else { return }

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
        let lut = Self.heatLUT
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

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
