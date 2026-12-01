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
        // Cheap rejection for everything far away from China (the common case outside Asia).
        guard lat >= 17.8 && lat <= 53.6 && lon >= 73.4 && lon <= 135.1 else {
            return false
        }
        guard contains(mainlandChinaOutline, lon: lon, lat: lat) else { return false }
        for excludedArea in excludedAreas where contains(excludedArea, lon: lon, lat: lat) {
            return false
        }
        return true
    }

    /// Simplified outline of mainland China (incl. Hainan) as `(longitude, latitude)` vertices. Land borders follow the actual
    /// borders to within a few kilometres near populated areas, so neighbouring countries (Korea, Japan, Taiwan, Vietnam,
    /// Laos, Myanmar, India, Nepal, Bhutan, Pakistan, Central Asia, Mongolia and Russia) stay outside. Coastal edges run
    /// offshore. A misclassification right at a border only shifts the drawn route by a few hundred metres.
    private static let mainlandChinaOutline: [(lon: Double, lat: Double)] = [
        // Russia (Argun, Amur, Ussuri) and the Khanka/Primorye border
        (121.2, 53.35), (123.3, 53.6), (125.7, 53.0), (126.9, 52.0), (127.45, 50.35), (127.62, 50.2), (130.6, 48.9),
        (132.5, 47.7),
        (134.8, 48.4), (134.2, 47.2), (133.2, 45.9), (131.9, 45.3), (131.1, 44.8), (131.2, 44.0), (130.9, 43.0),
        (130.7, 42.4),
        // North Korea (Tumen and Yalu)
        (130.15, 42.85), (129.6, 42.45), (128.9, 42.05), (128.1, 41.98), (128.15, 41.4), (127.0, 41.7), (126.2, 41.1),
        (125.0, 40.5), (124.3, 39.8),
        // Coast, offshore and west of Korea and Taiwan
        (123.6, 38.6), (123.3, 37.5), (123.5, 30.5), (121.6, 27.3), (120.4, 25.2), (119.6, 24.2), (117.8, 23.0),
        (116.5, 22.3), (114.8, 21.9), (113.0, 21.5),
        // Hainan and the Gulf of Tonkin
        (111.3, 19.8), (110.3, 17.9), (108.5, 18.4), (108.4, 19.4), (108.2, 21.3), (108.0, 21.55),
        // Vietnam
        (107.35, 21.62), (106.7, 21.98), (106.75, 22.45), (106.3, 22.85), (105.35, 23.38), (104.6, 23.0), (103.95, 22.5),
        (103.3, 22.75), (102.15, 22.4),
        // Laos
        (101.75, 21.2), (101.15, 21.55),
        // Myanmar
        (100.15, 21.45), (99.95, 22.05), (99.2, 22.15), (99.5, 22.95), (98.9, 23.2), (98.7, 23.95), (97.7, 23.9),
        (97.55, 24.8), (97.9, 25.3), (98.7, 25.9), (98.7, 27.5), (98.3, 28.3), (97.4, 28.25),
        // India (Arunachal Pradesh), Bhutan and Sikkim
        (96.2, 29.4), (94.7, 29.3), (93.4, 28.9), (92.0, 27.9), (91.6, 27.95), (90.4, 28.3), (89.6, 28.2), (89.2, 27.6),
        (88.9, 27.3), (88.8, 27.4), (88.85, 27.9), (88.15, 27.87),
        // Nepal
        (86.95, 27.98), (86.0, 27.95), (85.3, 28.3), (84.1, 28.65), (83.5, 29.2), (82.2, 30.0), (81.0, 30.25),
        // India (Uttarakhand, Himachal Pradesh, Ladakh)
        (80.2, 30.8), (79.3, 31.05), (78.7, 31.9), (78.4, 32.6), (79.5, 32.75), (78.7, 33.6), (79.1, 34.3), (77.8, 35.5),
        // Pakistan, Afghanistan, Tajikistan and Kyrgyzstan
        (76.5, 35.85), (75.4, 36.9), (74.85, 37.1), (75.1, 37.4), (75.0, 38.6), (73.7, 38.9), (73.5, 39.45), (73.85, 39.8),
        (75.5, 40.6), (77.8, 41.05), (78.5, 41.6), (80.2, 42.2),
        // Kazakhstan
        (80.75, 43.2), (80.4, 44.3), (80.8, 45.0), (82.5, 45.2), (82.3, 45.6), (83.0, 47.2), (85.6, 47.0), (85.8, 48.4),
        (87.0, 49.1), (87.8, 49.2),
        // Mongolia
        (90.0, 47.9), (90.9, 46.2), (91.0, 45.3), (93.5, 44.95), (95.4, 44.25), (96.4, 42.75), (100.8, 42.65),
        (105.0, 41.6), (107.2, 42.25), (110.2, 42.65), (111.9, 43.7), (113.8, 44.95), (117.0, 46.6), (119.9, 46.7),
        (119.7, 47.6), (117.8, 47.9), (115.6, 47.9), (116.7, 49.85),
        // Russia (Argun)
        (117.8, 49.55), (119.2, 50.3), (120.1, 51.7), (120.9, 52.6),
    ]

    /// Areas inside the outline that do not use GCJ-02: Hong Kong, Macau and the Taiwan-administered Kinmen and Matsu islands.
    private static let excludedAreas: [[(lon: Double, lat: Double)]] = [
        // Hong Kong, with the northern edge along the Shenzhen River
        [(113.82, 22.40), (113.88, 22.50), (114.07, 22.51), (114.11, 22.53), (114.22, 22.555), (114.33, 22.56),
         (114.50, 22.45), (114.50, 22.10), (113.80, 22.10)],
        // Macau
        [(113.52, 22.10), (113.60, 22.10), (113.60, 22.22), (113.52, 22.22)],
        // Kinmen
        [(118.21, 24.38), (118.50, 24.38), (118.50, 24.55), (118.21, 24.55)],
        // Matsu
        [(119.90, 25.93), (120.52, 25.93), (120.52, 26.40), (119.90, 26.40)],
    ]

    /// Even-odd ray casting point-in-polygon test on longitude/latitude, which is accurate enough at this scale.
    private static func contains(_ polygon: [(lon: Double, lat: Double)], lon: Double, lat: Double) -> Bool {
        var isInside = false
        var previous = polygon[polygon.count - 1]
        for current in polygon {
            if (current.lat > lat) != (previous.lat > lat) {
                let crossingLon = (previous.lon - current.lon) * (lat - current.lat) / (previous.lat - current.lat) + current.lon
                if lon < crossingLon { isInside.toggle() }
            }
            previous = current
        }
        return isInside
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
