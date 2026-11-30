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

struct FollowRoutePickerSheet: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(UserPreferences.self) private var userPreferences
    @Environment(PlannedRouteStore.self) private var routeStore: PlannedRouteStore?
    @Environment(Router.self) private var router: Router?
    @Query private var finishedWorkouts: [Workout]

    init() {
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate<Workout> { $0.endDate != nil },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        descriptor.relationshipKeyPathsForPrefetching = [\.route]
        _finishedWorkouts = Query(descriptor)
    }

    private var savedRouteItems: [NearbyRouteItem] {
        (routeStore?.routes ?? []).compactMap { route in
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
    }

    private var recordedRouteItems: [NearbyRouteItem] {
        finishedWorkouts.compactMap { workout in
            let sorted = workout.route.sorted { $0.timestamp < $1.timestamp }
            guard sorted.count > 1 else { return nil }
            let coords = sorted.map { PlannedRoute.Coordinate($0.coordinate) }
            let trimmed = workout.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = trimmed.isEmpty
                ? "\(workout.type.description) · \(workout.startDate.formatted(date: .abbreviated, time: .omitted))"
                : trimmed
            return NearbyRouteItem(
                id: "workout-\(workout.id.uuidString)",
                source: .workout(workout.id),
                title: title,
                workoutType: workout.type,
                distance: workout.distance,
                coordinates: coords,
                date: workout.startDate
            )
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if savedRouteItems.isEmpty && recordedRouteItems.isEmpty {
                    emptyState
                } else {
                    routeList
                }
            }
            .navigationTitle("training_follow_route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("close", systemImage: "xmark", action: dismiss.callAsFunction)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var emptyState: some View {
        ContentUnavailableView {
            Label("training_follow_route", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath")
        } description: {
            Text("training_follow_route_empty")
        } actions: {
            if let router {
                Button("training_open_map") {
                    dismiss()
                    router.route(MainTab.map)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    @ViewBuilder
    private var routeList: some View {
        List {
            if let activeRoute = routeStore?.activeGuidedRoute {
                Section {
                    Button(role: .destructive) {
                        routeStore?.clearGuidedRoute()
                        dismiss()
                    } label: {
                        Label("training_stop_following_route", systemImage: "xmark.circle")
                    }
                    .foregroundStyle(.red)
                    .tag(activeRoute.id)
                }
            }

            if !savedRouteItems.isEmpty {
                Section("map_filter_saved") {
                    ForEach(savedRouteItems) { item in
                        routeRow(item, sourceID: item.plannedUUID)
                    }
                }
            }

            if !recordedRouteItems.isEmpty {
                Section("map_filter_recorded") {
                    ForEach(recordedRouteItems) { item in
                        routeRow(item, sourceID: item.workoutUUID)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func routeRow(_ item: NearbyRouteItem, sourceID: UUID?) -> some View {
        let isActive = sourceID != nil && routeStore?.activeGuidedRoute?.id == sourceID
        Button {
            routeStore?.setGuidedRoute(item)
            dismiss()
        } label: {
            HStack(spacing: .small) {
                RouteThumbnailView(coordinates: item.coordinates, tint: item.workoutType.color)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(item.workoutType.description)
                        Text(verbatim: "·")
                        WorkoutMetricText(metricValue: .longDistanceMeasurement(.init(value: item.distance, unit: .meters)))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
                Spacer()
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(userPreferences.appTheme.accentColor)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private extension NearbyRouteItem {
    var plannedUUID: UUID? {
        if case .planned(let route) = source { return route.id }
        return nil
    }

    var workoutUUID: UUID? {
        if case .workout(let id) = source { return id }
        return nil
    }
}
