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

/// Controls whether live workout recording displays speed (e.g. km/h or mph) or pace (e.g. min/km or min/mi).
public enum LiveSpeedDisplayMode: String, CaseIterable, Codable, Hashable, Sendable, CustomStringConvertible {
    /// Displays pace for running, walking, and hiking, and speed for cycling and skating.
    case automatic
    /// Always displays pace (duration per distance unit).
    case pace
    /// Always displays speed in the user's configured speed unit (e.g. km/h or mph).
    case speed

    public var description: String {
        switch self {
        case .automatic: .init(localized: "live_speed_display_mode_automatic", bundle: .module)
        case .pace: .init(localized: "live_speed_display_mode_pace", bundle: .module)
        case .speed: .init(localized: "live_speed_display_mode_speed", bundle: .module)
        }
    }

    public func showsSpeed(for workoutType: WorkoutType) -> Bool {
        switch self {
        case .automatic:
            workoutType == .cycling || workoutType == .skating
        case .speed:
            true
        case .pace:
            false
        }
    }
}
