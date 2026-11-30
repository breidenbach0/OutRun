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

import CoreLocation
import Foundation

/// Converts standard WGS-84 coordinates into GCJ-02 display coordinates when rendering maps
/// inside mainland China, leaving stored coordinates, exports, and distance calculations untouched.
public enum CoordinateConverter {

    private static let a: Double = 6378245.0
    private static let ee: Double = 0.00669342162296594323

    /// Returns whether the coordinate lies inside mainland China (excluding Hong Kong, Macau, and Taiwan)
    /// and therefore needs WGS-84 → GCJ-02 conversion for MapKit overlay alignment.
    public static func needsGCJ02Conversion(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let lat = coordinate.latitude
        let lon = coordinate.longitude
        guard lat >= 0.8293 && lat <= 55.8271 && lon >= 72.004 && lon <= 137.8347 else {
            return false
        }
        // Exclude Taiwan
        if lat >= 21.8 && lat <= 25.4 && lon >= 119.3 && lon <= 122.1 {
            return false
        }
        // Exclude Hong Kong
        if lat >= 22.15 && lat <= 22.56 && lon >= 113.83 && lon <= 114.41 {
            return false
        }
        // Exclude Macau
        if lat >= 22.11 && lat <= 22.22 && lon >= 113.52 && lon <= 113.60 {
            return false
        }
        return true
    }

    /// Converts a WGS-84 coordinate to GCJ-02 for MapKit display if inside mainland China.
    public static func displayCoordinate(for wgs84: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard CLLocationCoordinate2DIsValid(wgs84), needsGCJ02Conversion(wgs84) else {
            return wgs84
        }
        let dLat = transformLat(wgs84.longitude - 105.0, wgs84.latitude - 35.0)
        let dLon = transformLon(wgs84.longitude - 105.0, wgs84.latitude - 35.0)
        let radLat = wgs84.latitude / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let adjustedLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        let adjustedLon = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(
            latitude: wgs84.latitude + adjustedLat,
            longitude: wgs84.longitude + adjustedLon
        )
    }

    /// Converts an array of WGS-84 coordinates for MapKit display.
    public static func displayCoordinates(for coordinates: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        guard let sample = coordinates.first, needsGCJ02Conversion(sample) || coordinates.contains(where: needsGCJ02Conversion) else {
            return coordinates
        }
        return coordinates.map(displayCoordinate(for:))
    }

    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLon(_ x: Double, _ y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}
