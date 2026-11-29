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

import SwiftUI
import TFRouting

enum MainTab: String, CaseIterable, RouteProtocol {

    case home
    case map
    case training
    case calendar

    var defaultPresentation: RoutePresentation { .selection }

    var titleKey: LocalizedStringKey {
        switch self {
        case .home: "tab_home"
        case .map: "tab_map"
        case .training: "tab_training"
        case .calendar: "tab_calendar"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .map: "map"
        case .training: "figure.run"
        case .calendar: "calendar"
        }
    }

    func content(in context: RouteContext) -> some View {
        switch self {
        case .home: HomeScene()
        case .map: ExploreMapScene()
        case .training: TrainingScene()
        case .calendar: CalendarScene(addCloseButton: false)
        }
    }

    func scope() -> (any RoutingScope)? {
        switch self {
        case .home: HomeTabRoutingScope()
        case .map: MapTabRoutingScope()
        case .training: TrainingTabRoutingScope()
        case .calendar: CalendarRoutingScope()
        }
    }
}

struct HomeTabRoutingScope: RoutingScope {
    func decide(_ route: any RouteProtocol, in node: RouterNodeSnapshot) -> RoutingDecision {
        switch route {
        case is WorkoutEditRoute,
            is SettingsRoute:
            .present(.sheet)
        case is WorkoutDetailRoute,
            is WorkoutMapRoute,
            is RecordingRoute:
            .present(.fullScreenCover)
        default:
            .pass
        }
    }
}

struct MapTabRoutingScope: RoutingScope {
    func decide(_ route: any RouteProtocol, in node: RouterNodeSnapshot) -> RoutingDecision {
        switch route {
        case is SettingsRoute:
            .present(.sheet)
        case is RouteBuilderRoute,
            is WorkoutDetailRoute,
            is WorkoutMapRoute:
            .present(.fullScreenCover)
        default:
            .pass
        }
    }
}

struct TrainingTabRoutingScope: RoutingScope {
    func decide(_ route: any RouteProtocol, in node: RouterNodeSnapshot) -> RoutingDecision {
        switch route {
        case is WorkoutEditRoute,
            is SettingsRoute:
            .present(.sheet)
        case is WorkoutDetailRoute,
            is WorkoutMapRoute:
            .present(.fullScreenCover)
        default:
            .pass
        }
    }
}
