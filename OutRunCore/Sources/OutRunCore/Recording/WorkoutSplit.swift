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

import Foundation

/// Represents a distance split completed during live workout recording (e.g., every 1 km or 1 mi).
public struct WorkoutSplit: Equatable, Sendable {

    public let number: Int
    public let length: Double
    public let splitDuration: TimeInterval
    public let totalDistance: Double
    public let date: Date

    public init(
        number: Int,
        length: Double,
        splitDuration: TimeInterval,
        totalDistance: Double,
        date: Date
    ) {
        self.number = number
        self.length = length
        self.splitDuration = splitDuration
        self.totalDistance = totalDistance
        self.date = date
    }
}
