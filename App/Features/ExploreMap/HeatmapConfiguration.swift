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
import OutRunCore
import SwiftUI
import UIKit

enum ExploreHeatmapMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case personal
    case area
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

enum HeatmapPalette: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case emerald
    case ice
    case electric
    case fire

    var id: String { rawValue }

    var accentColor: Color {
        switch self {
        case .emerald: Color(red: 0.06, green: 0.72, blue: 0.50)
        case .ice: Color(red: 0.08, green: 0.52, blue: 0.96)
        case .electric: Color(red: 0.70, green: 0.24, blue: 0.94)
        case .fire: Color(red: 0.96, green: 0.36, blue: 0.12)
        }
    }

    var uiAccentColor: UIColor {
        switch self {
        case .emerald: UIColor(red: 0.06, green: 0.72, blue: 0.50, alpha: 1.0)
        case .ice: UIColor(red: 0.08, green: 0.52, blue: 0.96, alpha: 1.0)
        case .electric: UIColor(red: 0.70, green: 0.24, blue: 0.94, alpha: 1.0)
        case .fire: UIColor(red: 0.96, green: 0.36, blue: 0.12, alpha: 1.0)
        }
    }

    var alternateIconName: String? {
        switch self {
        case .emerald: nil
        case .ice: "AppIconIce"
        case .electric: "AppIconElectric"
        case .fire: "AppIconFire"
        }
    }

    var emptyStateIllustrationName: String {
        switch self {
        case .emerald: "illustration"
        case .ice: "illustration_ice"
        case .electric: "illustration_electric"
        case .fire: "illustration_fire"
        }
    }

    func emptyStateIllustrationName(for sex: Sex?) -> String {
        guard sex == .female else { return emptyStateIllustrationName }
        switch self {
        case .emerald: return "illustration_emerald_female"
        case .ice: return "illustration_ice_female"
        case .electric: return "illustration_electric_female"
        case .fire: return "illustration_fire_female"
        }
    }

    var titleKey: LocalizedStringKey {
        switch self {
        case .fire: "map_palette_fire"
        case .electric: "map_palette_electric"
        case .emerald: "map_palette_emerald"
        case .ice: "map_palette_ice"
        }
    }

    var previewColors: [Color] {
        switch self {
        case .fire: [.red, .orange, .yellow]
        case .electric: [.purple, .pink, .cyan]
        case .emerald: [.teal, .green, .yellow]
        case .ice: [.blue, .cyan, .white]
        }
    }

    private static let fireLUT: [UInt32] = buildLUT(stops: [
        (0.00, 0.90, 0.12, 0.02, 0.25),
        (0.25, 1.00, 0.32, 0.02, 0.72),
        (0.60, 1.00, 0.78, 0.10, 0.92),
        (0.88, 1.00, 0.96, 0.55, 0.98),
        (1.00, 1.00, 1.00, 0.95, 1.00),
    ])

    private static let electricLUT: [UInt32] = buildLUT(stops: [
        (0.00, 0.42, 0.08, 0.85, 0.28),
        (0.30, 0.86, 0.12, 0.72, 0.74),
        (0.65, 1.00, 0.28, 0.58, 0.92),
        (0.90, 0.35, 0.92, 1.00, 0.98),
        (1.00, 0.92, 1.00, 1.00, 1.00),
    ])

    private static let emeraldLUT: [UInt32] = buildLUT(stops: [
        (0.00, 0.02, 0.50, 0.42, 0.28),
        (0.30, 0.05, 0.78, 0.42, 0.74),
        (0.65, 0.45, 0.95, 0.24, 0.92),
        (0.90, 0.88, 1.00, 0.45, 0.98),
        (1.00, 0.98, 1.00, 0.90, 1.00),
    ])

    private static let iceLUT: [UInt32] = buildLUT(stops: [
        (0.00, 0.08, 0.28, 0.90, 0.28),
        (0.30, 0.08, 0.58, 1.00, 0.74),
        (0.65, 0.22, 0.90, 1.00, 0.92),
        (0.90, 0.75, 0.98, 1.00, 0.98),
        (1.00, 1.00, 1.00, 1.00, 1.00),
    ])

    static func lut(for palette: HeatmapPalette) -> [UInt32] {
        switch palette {
        case .fire: fireLUT
        case .electric: electricLUT
        case .emerald: emeraldLUT
        case .ice: iceLUT
        }
    }

    private static func buildLUT(stops: [(t: Double, r: Double, g: Double, b: Double, a: Double)]) -> [UInt32] {
        var lut = [UInt32](repeating: 0, count: 256)
        for index in 1..<256 {
            let t = Double(index) / 255.0
            var lower = stops[0]
            var upper = stops[stops.count - 1]
            for sIndex in 0..<(stops.count - 1) {
                if t >= stops[sIndex].t && t <= stops[sIndex + 1].t {
                    lower = stops[sIndex]
                    upper = stops[sIndex + 1]
                    break
                }
            }
            let span = max(0.0001, upper.t - lower.t)
            let u = min(1.0, max(0.0, (t - lower.t) / span))
            let r = lower.r + (upper.r - lower.r) * u
            let g = lower.g + (upper.g - lower.g) * u
            let b = lower.b + (upper.b - lower.b) * u
            let a = lower.a + (upper.a - lower.a) * u

            let red = UInt32(min(255.0, max(0.0, (r * a * 255.0).rounded())))
            let green = UInt32(min(255.0, max(0.0, (g * a * 255.0).rounded())))
            let blue = UInt32(min(255.0, max(0.0, (b * a * 255.0).rounded())))
            let alpha = UInt32(min(255.0, max(0.0, (a * 255.0).rounded())))

            lut[index] = red | (green << 8) | (blue << 16) | (alpha << 24)
        }
        return lut
    }
}

enum HeatmapTimeRange: String, CaseIterable, Identifiable, Hashable, Sendable {
    case allTime
    case lastYear
    case lastThreeMonths
    case lastMonth

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .allTime: "map_time_all"
        case .lastYear: "map_time_year"
        case .lastThreeMonths: "map_time_three_months"
        case .lastMonth: "map_time_month"
        }
    }

    var cutoffDate: Date? {
        let calendar = Calendar.current
        switch self {
        case .allTime: return nil
        case .lastYear: return calendar.date(byAdding: .year, value: -1, to: .now)
        case .lastThreeMonths: return calendar.date(byAdding: .month, value: -3, to: .now)
        case .lastMonth: return calendar.date(byAdding: .month, value: -1, to: .now)
        }
    }
}

enum WaymarkedTrailsLayer: String, CaseIterable, Identifiable, Hashable, Sendable {
    case none
    case hiking
    case cycling
    case mtb
    case skating

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .none: "map_trails_none"
        case .hiking: "map_trails_hiking"
        case .cycling: "map_trails_cycling"
        case .mtb: "map_trails_mtb"
        case .skating: "map_trails_skating"
        }
    }

    var urlTemplate: String? {
        switch self {
        case .none: nil
        case .hiking: "https://tile.waymarkedtrails.org/hiking/{z}/{x}/{y}.png"
        case .cycling: "https://tile.waymarkedtrails.org/cycling/{z}/{x}/{y}.png"
        case .mtb: "https://tile.waymarkedtrails.org/mtb/{z}/{x}/{y}.png"
        case .skating: "https://tile.waymarkedtrails.org/skating/{z}/{x}/{y}.png"
        }
    }
}

struct HeatmapFilterSettings: Equatable, Hashable, Sendable {
    var mode: ExploreHeatmapMode = .personal
    var palette: HeatmapPalette = .emerald
    var opacity: Double = 0.85
    var personalWorkoutType: WorkoutType? = nil
    var personalTimeRange: HeatmapTimeRange = .allTime
    var trailsOverlay: WaymarkedTrailsLayer = .none
}

extension UserPreferenceKeys {
    static let appTheme = preferenceKey(for: "appTheme")
}

extension UserPreferences {
    var appTheme: HeatmapPalette {
        get { value(for: UserPreferenceKeys.appTheme) ?? .emerald }
        set { setValue(newValue, for: UserPreferenceKeys.appTheme) }
    }
}

@MainActor
enum AppIconManager {
    static func apply(theme: HeatmapPalette) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        let target = theme.alternateIconName
        guard UIApplication.shared.alternateIconName != target else { return }
        Task { @MainActor in
            try? await UIApplication.shared.setAlternateIconName(target)
        }
    }
}
