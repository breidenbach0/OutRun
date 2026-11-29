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

import ActivityKit
import Foundation
import OutRunCore

public struct WorkoutAttributes: ActivityAttributes {

    public struct ContentState: Codable, Hashable, Sendable {
        public var type: WorkoutType
        public var isPaused: Bool
        public var duration: DynamicTimeInterval
        public var distance: Measurement<UnitLength>
        public var speed: Measurement<UnitSpeed>
        /// The preferences of the user recording the workout, used to display metrics in the preferred units.
        public var preferences: RawPreferences

        private enum CodingKeys: String, CodingKey {
            case type
            case isPaused
            case duration
            case distance
            case speed
            case preferences
        }

        public init(
            type: WorkoutType,
            isPaused: Bool,
            duration: DynamicTimeInterval,
            distance: Measurement<UnitLength>,
            speed: Measurement<UnitSpeed> = .init(value: 0, unit: .metersPerSecond),
            preferences: RawPreferences
        ) {
            self.type = type
            self.isPaused = isPaused
            self.duration = duration
            self.distance = distance
            self.speed = speed
            self.preferences = preferences
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.type = try container.decode(WorkoutType.self, forKey: .type)
            self.isPaused = try container.decode(Bool.self, forKey: .isPaused)
            self.duration = try container.decode(DynamicTimeInterval.self, forKey: .duration)
            self.distance = try container.decode(Measurement<UnitLength>.self, forKey: .distance)
            self.speed = try container.decodeIfPresent(Measurement<UnitSpeed>.self, forKey: .speed)
                ?? .init(value: 0, unit: .metersPerSecond)
            self.preferences = try container.decode(RawPreferences.self, forKey: .preferences)
        }
    }

    public init() {}
}
