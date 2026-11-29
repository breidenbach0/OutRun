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

import OutRunCore
import SwiftUI
import WidgetKit

struct WorkoutLiveActivityPaceText: View {

    @Environment(\.locale) private var locale
    @Environment(UserPreferences.self) private var userPreferences: UserPreferences?

    let context: ActivityViewContext<WorkoutAttributes>
    var showUnit: Bool = true

    private var longDistanceUnit: UnitLength {
        userPreferences?.distanceUnit ?? UserPreferences.fallbackDistanceUnit(for: locale)
    }

    private var showsSpeed: Bool {
        let mode = userPreferences?.liveSpeedDisplayMode ?? .automatic
        return mode.showsSpeed(for: context.state.type)
    }

    var body: some View {
        if showsSpeed {
            WorkoutMetricText(metricValue: .speedMeasurement(context.state.speed))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                WorkoutMetricText(metricValue: .paceMeasurement(context.state.speed))
                if showUnit {
                    Text("/\(longDistanceUnit.symbol)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
