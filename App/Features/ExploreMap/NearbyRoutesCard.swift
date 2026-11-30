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
import SwiftUI

enum NearbyRouteFilter: String, CaseIterable, Identifiable {
    case all
    case saved
    case recorded

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .all: "map_filter_all"
        case .saved: "map_filter_saved"
        case .recorded: "map_filter_recorded"
        }
    }
}

struct NearbyRoutesCard: View {

    @Environment(UserPreferences.self) private var userPreferences
    @Environment(\.locale) private var locale

    let routes: [NearbyRouteItem]
    @Binding var filter: NearbyRouteFilter
    @Binding var selectedRoute: NearbyRouteItem?
    @Binding var isExpanded: Bool
    let onFollowRoute: (NearbyRouteItem) -> Void
    let onOpenWorkout: (Workout.ID) -> Void
    let onDeletePlannedRoute: (UUID) -> Void
    let onCreateRoute: () -> Void
    let onShareRoute: (NearbyRouteItem, BackupType) -> Void
    let onImportRoute: () -> Void

    @State private var routePendingDeletion: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: .small) {
            header
            if let selectedRoute {
                selectedRouteBanner(selectedRoute)
            }
            if routes.isEmpty {
                emptyState
            } else if isExpanded {
                expandedList
            } else {
                collapsedCarousel
            }
        }
        .padding(.horizontal, .regular)
        .padding(.vertical, 12)
        .compatibleRegularGlassEffect(in: .rect(cornerRadius: .large))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .confirmationDialog(
            "delete",
            isPresented: Binding(
                get: { routePendingDeletion != nil },
                set: { if !$0 { routePendingDeletion = nil } }
            )
        ) {
            Button("delete", role: .destructive) {
                if let id = routePendingDeletion {
                    onDeletePlannedRoute(id)
                    routePendingDeletion = nil
                }
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        VStack(spacing: 8) {
            Capsule()
                .fill(.secondary.opacity(0.35))
                .frame(width: 36, height: 4)
                .onTapGesture {
                    withAnimation(.snappy) {
                        isExpanded.toggle()
                    }
                }

            HStack(spacing: .small) {
                Text("map_routes_nearby")
                    .font(.headline)
                if !routes.isEmpty {
                    Text(verbatim: "\(routes.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: .capsule)
                }
                Spacer()
                Button(action: onImportRoute) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(.quaternary.opacity(0.7), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("map_import_route")

                Menu {
                    Picker("filter", selection: $filter) {
                        ForEach(NearbyRouteFilter.allCases) { option in
                            Text(option.titleKey).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(filter.titleKey)
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary.opacity(0.7), in: .capsule)
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.snappy) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(.quaternary.opacity(0.7), in: .circle)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func selectedRouteBanner(_ item: NearbyRouteItem) -> some View {
        HStack(spacing: .small) {
            RouteThumbnailView(coordinates: item.coordinates, tint: item.workoutType.color)
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    WorkoutMetricText(metricValue: .longDistanceMeasurement(.init(value: item.distance, unit: .meters)))
                    if let away = formattedDistanceAway(item.distanceFromReference) {
                        Text(verbatim: "·")
                        Text(verbatim: away)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            Spacer(minLength: 4)

            Button {
                onFollowRoute(item)
            } label: {
                Label("map_route_follow", systemImage: "figure.run")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            shareMenu(for: item) {
                Image(systemName: "square.and.arrow.up")
                    .font(.body)
            }
            .buttonStyle(.plain)

            switch item.source {
            case .workout(let id):
                Button {
                    onOpenWorkout(id)
                } label: {
                    Image(systemName: "info.circle")
                        .font(.title3)
                }
                .buttonStyle(.plain)
            case .planned(let planned):
                Button(role: .destructive) {
                    routePendingDeletion = planned.id
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }

            Button {
                withAnimation(.snappy) {
                    selectedRoute = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(.background.opacity(0.65), in: .rect(cornerRadius: .regular))
    }

    @ViewBuilder
    private var collapsedCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: .small) {
                ForEach(routes) { item in
                    routeChip(item)
                }
            }
        }
    }

    @ViewBuilder
    private var expandedList: some View {
        ScrollView {
            LazyVStack(spacing: .small) {
                ForEach(routes) { item in
                    routeRow(item)
                }
            }
        }
        .frame(maxHeight: 280)
    }

    @ViewBuilder
    private func routeChip(_ item: NearbyRouteItem) -> some View {
        let isSelected = selectedRoute?.id == item.id
        Button {
            withAnimation(.snappy) {
                selectedRoute = item
            }
        } label: {
            HStack(spacing: 10) {
                RouteThumbnailView(coordinates: item.coordinates, tint: item.workoutType.color)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if item.isPlanned {
                            Image(systemName: "point.bottomleft.forward.to.point.topright.scurvepath")
                                .font(.caption2)
                                .foregroundStyle(.tint)
                        }
                    }
                    HStack(spacing: 4) {
                        WorkoutMetricText(metricValue: .longDistanceMeasurement(.init(value: item.distance, unit: .meters)))
                        if let away = formattedDistanceAway(item.distanceFromReference) {
                            Text("·")
                            Text(away)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }
            .padding(8)
            .frame(minWidth: 195, alignment: .leading)
            .background(
                isSelected ? AnyShapeStyle(userPreferences.appTheme.accentColor.opacity(0.18)) : AnyShapeStyle(.background.opacity(0.55)),
                in: .rect(cornerRadius: .regular)
            )
            .overlay(
                RoundedRectangle(cornerRadius: .regular)
                    .stroke(isSelected ? userPreferences.appTheme.accentColor : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            routeContextMenu(for: item)
        }
    }

    @ViewBuilder
    private func routeRow(_ item: NearbyRouteItem) -> some View {
        let isSelected = selectedRoute?.id == item.id
        Button {
            withAnimation(.snappy) {
                selectedRoute = item
            }
        } label: {
            HStack(spacing: .small) {
                RouteThumbnailView(coordinates: item.coordinates, tint: item.workoutType.color)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(item.isPlanned ? "map_route_planned_badge" : "map_route_recorded_badge")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(item.isPlanned ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary.opacity(0.7), in: .capsule)
                    }
                    HStack(spacing: 6) {
                        Text(item.workoutType.description)
                        Text(verbatim: "·")
                        WorkoutMetricText(metricValue: .longDistanceMeasurement(.init(value: item.distance, unit: .meters)))
                        if let away = formattedDistanceAway(item.distanceFromReference) {
                            Text(verbatim: "·")
                            Text(verbatim: away)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
            .background(
                isSelected ? AnyShapeStyle(userPreferences.appTheme.accentColor.opacity(0.18)) : AnyShapeStyle(.background.opacity(0.55)),
                in: .rect(cornerRadius: .regular)
            )
            .overlay(
                RoundedRectangle(cornerRadius: .regular)
                    .stroke(isSelected ? userPreferences.appTheme.accentColor : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            routeContextMenu(for: item)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        HStack {
            Text("map_no_routes_nearby")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Button("map_import_route", systemImage: "square.and.arrow.down", action: onImportRoute)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("map_create_route", systemImage: "plus", action: onCreateRoute)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func shareMenu<LabelContent: View>(
        for item: NearbyRouteItem,
        @ViewBuilder label: () -> LabelContent
    ) -> some View {
        Menu {
            ForEach(BackupType.exportableCases) { type in
                Button("\(Text(type.titleKey)) (.\(type.fileExtension))") {
                    onShareRoute(item, type)
                }
            }
        } label: {
            label()
        }
    }

    @ViewBuilder
    private func routeContextMenu(for item: NearbyRouteItem) -> some View {
        Button("map_route_follow", systemImage: "figure.run") {
            onFollowRoute(item)
        }
        Menu("share", systemImage: "square.and.arrow.up") {
            ForEach(BackupType.exportableCases) { type in
                Button("\(Text(type.titleKey)) (.\(type.fileExtension))") {
                    onShareRoute(item, type)
                }
            }
        }
    }

    private func formattedDistanceAway(_ meters: CLLocationDistance?) -> String? {
        guard let meters else { return nil }
        let unit = userPreferences.safeDistanceUnit(for: locale)
        let measurement = Measurement(value: meters, unit: UnitLength.meters).converted(to: unit)
        let formatted = measurement.formatted(.measurement(
            width: .abbreviated,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0...1))
        ).locale(locale))
        return String(localized: "map_route_away_format_\(formatted)")
    }
}
