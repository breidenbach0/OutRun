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
import TFRouting

struct RouteBuilderRoute: RouteProtocol {

    let initialCenter: PlannedRoute.Coordinate?
    let heatmapTracks: [[PlannedRoute.Coordinate]]
    var initialMapStyle: ExploreMapStyle = .standard
    var initialHeatmapMode: ExploreHeatmapMode = .personal
    var initialPalette: HeatmapPalette = .fire
    var initialTrailsLayer: WaymarkedTrailsLayer = .none

    func content(in context: RouteContext) -> some View {
        RouteBuilderScene(
            initialCenter: initialCenter?.clCoordinate,
            heatmapTracks: heatmapTracks.map { $0.map(\.clCoordinate) },
            initialMapStyle: initialMapStyle,
            initialHeatmapMode: initialHeatmapMode,
            initialPalette: initialPalette,
            initialTrailsLayer: initialTrailsLayer
        )
    }
}
