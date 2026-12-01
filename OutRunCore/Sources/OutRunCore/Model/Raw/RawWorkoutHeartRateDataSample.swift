//
// OutRun
// Copyright (C) 2025 Tim Fraedrich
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

public struct RawWorkoutHeartRateDataSample: Codable, Sendable, WorkoutHeartRateDataSampleProtocol {
    
    public var heartRate: UInt8
    public var timestamp: Date
    
    public init(heartRate: UInt8, timestamp: Date) {
        self.heartRate = heartRate
        self.timestamp = timestamp
    }
    
    public init(from sample: any WorkoutHeartRateDataSampleProtocol) {
        self.init(
            heartRate: sample.heartRate,
            timestamp: sample.timestamp
        )
    }

    /// Converts an externally provided heart rate (e.g. from HealthKit) into the stored `UInt8` representation.
    /// - returns: The rounded heart rate, or `nil` if the value is not finite, below 1 bpm, or does not fit into `UInt8`.
    ///   Converting with `UInt8(_: Double)` directly would trap on such values.
    public static func heartRate(fromBeatsPerMinute value: Double) -> UInt8? {
        guard value.isFinite else { return nil }
        let rounded = value.rounded()
        guard rounded >= 1 else { return nil }
        return UInt8(exactly: rounded)
    }
}
