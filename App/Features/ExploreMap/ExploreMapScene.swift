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

import CoreLocation
import OutRunCore
import SwiftData
import SwiftUI
import TFRouting

struct ExploreMapScene: View {

    @Environment(PlannedRouteStore.self) private var routeStore
    @Environment(Router.self) private var router
    @Environment(RouterNode.self) private var node
    @Query private var finishedWorkouts: [Workout]

    @State private var heatmapMode: ExploreHeatmapMode = .area
    @State private var mapStyle: ExploreMapStyle = .standard
    @State private var filter: NearbyRouteFilter = .all
    @State private var isNearbyCardExpanded: Bool = false
    @State private var selectedRoute: NearbyRouteItem?
    @State private var mapCenterCoordinate: CLLocationCoordinate2D?
    @State private var cameraCommand: ExploreMapCameraCommand?

    @State private var heatmapTracks: [[CLLocationCoordinate2D]] = []
    @State private var heatmapSignature: Int = 0
    @State private var recordedRouteItems: [NearbyRouteItem] = []

    private var workoutsSignature: String {
        finishedWorkouts
            .map { "\($0.id.uuidString):\($0.lastEditDate.timeIntervalSinceReferenceDate)" }
            .joined(separator: "|")
    }

    private var filteredNearbyRoutes: [NearbyRouteItem] {
        let plannedItems: [NearbyRouteItem] = routeStore.routes.compactMap { route in
            guard !route.coordinates.isEmpty else { return nil }
            return NearbyRouteItem(
                id: "planned-\(route.id.uuidString)",
                source: .planned(route),
                title: route.name,
                workoutType: route.workoutType,
                distance: route.distance,
                coordinates: route.polylineCoordinates.isEmpty ? route.waypoints : route.polylineCoordinates,
                date: route.createdAt
            )
        }

        let combined: [NearbyRouteItem] = switch filter {
        case .all: plannedItems + recordedRouteItems
        case .saved: plannedItems
        case .recorded: recordedRouteItems
        }

        let reference = mapCenterCoordinate ?? recordedRouteItems.first?.startCoordinate ?? plannedItems.first?.startCoordinate
        return combined
            .map { $0.withDistance(from: reference) }
            .sorted { lhs, rhs in
                switch (lhs.distanceFromReference, rhs.distanceFromReference) {
                case let (l?, r?):
                    if abs(l - r) > 50 { return l < r }
                    return lhs.date > rhs.date
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.date > rhs.date
                }
            }
    }

    init() {
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate<Workout> { $0.endDate != nil },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        descriptor.relationshipKeyPathsForPrefetching = [\.route]
        _finishedWorkouts = Query(descriptor)
    }

    var body: some View {
        ExploreMapView(
            heatmapTracks: heatmapTracks,
            heatmapSignature: heatmapSignature,
            heatmapMode: heatmapMode,
            nearbyRoutes: filteredNearbyRoutes,
            selectedRoute: selectedRoute,
            mapStyle: mapStyle,
            cameraCommand: cameraCommand,
            onRegionDidChange: { center in
                mapCenterCoordinate = center
            },
            onSelectRouteID: { routeID in
                if let match = filteredNearbyRoutes.first(where: { $0.id == routeID }) {
                    withAnimation(.snappy) {
                        selectedRoute = match
                    }
                    cameraCommand = ExploreMapCameraCommand(action: .fitCoordinates(match.storedCoordinates))
                }
            }
        )
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            if heatmapMode.isEnabled {
                heatmapStatusPill
            }
        }
        .overlay(alignment: .topTrailing) {
            topRightControls
        }
        .overlay(alignment: .bottom) {
            NearbyRoutesCard(
                routes: filteredNearbyRoutes,
                filter: $filter,
                selectedRoute: $selectedRoute,
                isExpanded: $isNearbyCardExpanded,
                onFollowRoute: { item in
                    routeStore.setGuidedRoute(item)
                    router.route(MainTab.training)
                },
                onOpenWorkout: { workoutID in
                    node.route(WorkoutDetailRoute(id: workoutID))
                },
                onDeletePlannedRoute: { plannedID in
                    if case .planned(let current) = selectedRoute?.source, current.id == plannedID {
                        selectedRoute = nil
                    }
                    routeStore.delete(id: plannedID)
                },
                onCreateRoute: openRouteBuilder
            )
            .padding(.horizontal, .small)
            .padding(.bottom, .small)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: workoutsSignature) {
            rebuildWorkoutDerivedData()
        }
        .onChange(of: selectedRoute?.id) { _, newID in
            guard let newID,
                  let match = filteredNearbyRoutes.first(where: { $0.id == newID }),
                  !match.storedCoordinates.isEmpty
            else { return }
            cameraCommand = ExploreMapCameraCommand(action: .fitCoordinates(match.storedCoordinates))
        }
        .onChange(of: routeStore.routes.first?.id) { oldID, newID in
            guard let newID, oldID != newID,
                  let created = filteredNearbyRoutes.first(where: { $0.id == "planned-\(newID.uuidString)" })
            else { return }
            withAnimation(.snappy) {
                selectedRoute = created
            }
        }
    }

    @ViewBuilder
    private var heatmapStatusPill: some View {
        Menu {
            Picker("map_heatmap", selection: $heatmapMode) {
                ForEach(ExploreHeatmapMode.allCases) { mode in
                    Label(mode.titleKey, systemImage: mode.systemImage).tag(mode)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: heatmapMode.systemImage)
                    .foregroundStyle(.orange)
                switch heatmapMode {
                case .area:
                    Text("map_heatmap_area_badge")
                case .personal:
                    if heatmapTracks.isEmpty {
                        Text("map_heatmap_empty_notice")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("map_heatmap_tracks_count_\(heatmapTracks.count)")
                    }
                case .combined:
                    Text("map_heatmap_combined_count_\(heatmapTracks.count)")
                case .off:
                    EmptyView()
                }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .compatibleRegularGlassEffect(in: .capsule)
        }
        .buttonStyle(.plain)
        .padding(.leading, .regular)
        .padding(.top, .small)
    }

    @ViewBuilder
    private var topRightControls: some View {
        VStack(alignment: .trailing, spacing: 10) {
            Button(action: openRouteBuilder) {
                Label("map_create_route", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .compatibleRegularGlassEffect(in: .capsule)
            }
            .buttonStyle(.plain)
            .tint(.accentColor)

            VStack(spacing: 0) {
                Menu {
                    Picker("map_heatmap", selection: $heatmapMode) {
                        ForEach(ExploreHeatmapMode.allCases) { mode in
                            Label(mode.titleKey, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                } label: {
                    Image(systemName: heatmapMode.isEnabled ? "flame.fill" : "flame")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(heatmapMode.isEnabled ? .orange : .primary)
                        .frame(width: 42, height: 42)
                }
                .accessibilityLabel("map_heatmap")

                Divider().frame(width: 26)

                Menu {
                    Picker("workout_map_style", selection: $mapStyle) {
                        ForEach(ExploreMapStyle.allCases) { style in
                            Label(style.titleKey, systemImage: style.systemImage).tag(style)
                        }
                    }
                } label: {
                    Image(systemName: mapStyle.systemImage)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 42, height: 42)
                }
                .accessibilityLabel("workout_map_style")

                Divider().frame(width: 26)

                Button {
                    cameraCommand = ExploreMapCameraCommand(action: .centerOnUser)
                } label: {
                    Image(systemName: "location.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 42, height: 42)
                }
                .accessibilityLabel("center")
            }
            .compatibleRegularGlassEffect(in: .rect(cornerRadius: .regular))
        }
        .padding(.trailing, .regular)
        .padding(.top, .small)
    }

    private func openRouteBuilder() {
        let tracks = heatmapTracks.map { $0.map(PlannedRoute.Coordinate.init) }
        let center = (mapCenterCoordinate ?? recordedRouteItems.first?.startCoordinate).map(PlannedRoute.Coordinate.init)
        node.route(RouteBuilderRoute(initialCenter: center, heatmapTracks: tracks))
    }

    private func rebuildWorkoutDerivedData() {
        var tracks: [[CLLocationCoordinate2D]] = []
        var items: [NearbyRouteItem] = []

        for workout in finishedWorkouts {
            let sorted = workout.route.sorted { $0.timestamp < $1.timestamp }
            guard sorted.count > 1 else { continue }
            let coords = sorted.map(\.coordinate)
            tracks.append(coords)

            let title = workout.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? workout.name!
                : "\(workout.type.description) · \(workout.startDate.formatted(date: .abbreviated, time: .omitted))"

            items.append(NearbyRouteItem(
                id: "workout-\(workout.id.uuidString)",
                source: .workout(workout.id),
                title: title,
                workoutType: workout.type,
                distance: workout.distance,
                coordinates: coords.map(PlannedRoute.Coordinate.init),
                date: workout.startDate
            ))
        }

        heatmapTracks = tracks
        heatmapSignature &+= 1
        recordedRouteItems = items
    }
}
