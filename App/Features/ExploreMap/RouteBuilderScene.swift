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
import MapKit
import OutRunCore
import SwiftUI

struct RouteBuilderScene: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(PlannedRouteStore.self) private var routeStore
    @Environment(UserPreferences.self) private var userPreferences

    let initialCenter: CLLocationCoordinate2D?
    let heatmapTracks: [[CLLocationCoordinate2D]]
    let palette: HeatmapPalette
    let trailsLayer: WaymarkedTrailsLayer

    @State private var waypoints: [CLLocationCoordinate2D] = []
    @State private var segments: [[CLLocationCoordinate2D]] = []
    @State private var snapToPaths: Bool = true
    @State private var workoutType: WorkoutType = .running
    @State private var heatmapMode: ExploreHeatmapMode
    @State private var mapStyle: ExploreMapStyle
    @State private var isRouting: Bool = false
    @State private var routingGeneration: Int = 0
    @State private var showSaveAlert: Bool = false
    @State private var routeName: String = ""

    init(
        initialCenter: CLLocationCoordinate2D?,
        heatmapTracks: [[CLLocationCoordinate2D]],
        initialMapStyle: ExploreMapStyle = .standard,
        initialHeatmapMode: ExploreHeatmapMode = .personal,
        initialPalette: HeatmapPalette = .fire,
        initialTrailsLayer: WaymarkedTrailsLayer = .none
    ) {
        self.initialCenter = initialCenter
        self.heatmapTracks = heatmapTracks
        self.palette = initialPalette
        self.trailsLayer = initialTrailsLayer
        self._mapStyle = State(initialValue: initialMapStyle)
        self._heatmapMode = State(initialValue: initialHeatmapMode)
    }

    private var combinedPolyline: [CLLocationCoordinate2D] {
        guard !segments.isEmpty else { return waypoints }
        var result: [CLLocationCoordinate2D] = []
        for (index, segment) in segments.enumerated() {
            if index == 0 {
                result.append(contentsOf: segment)
            } else {
                result.append(contentsOf: segment.dropFirst())
            }
        }
        return result
    }

    private var totalDistanceMeters: Double {
        let coords = combinedPolyline
        guard coords.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<coords.count {
            let prev = CLLocation(latitude: coords[index - 1].latitude, longitude: coords[index - 1].longitude)
            let curr = CLLocation(latitude: coords[index].latitude, longitude: coords[index].longitude)
            total += prev.distance(from: curr)
        }
        return total
    }

    private var estimatedDurationSeconds: TimeInterval {
        guard totalDistanceMeters > 0 else { return 0 }
        let speedMetersPerSecond: Double = switch workoutType {
        case .running: 10.0 / 3.6
        case .walking: 5.0 / 3.6
        case .hiking: 4.0 / 3.6
        case .cycling: 20.0 / 3.6
        case .skating: 15.0 / 3.6
        case .unknown: 8.0 / 3.6
        }
        return totalDistanceMeters / speedMetersPerSecond
    }

    var body: some View {
        RouteBuilderMapView(
            initialCenter: initialCenter,
            waypoints: waypoints,
            polylineCoordinates: combinedPolyline,
            heatmapTracks: heatmapTracks,
            heatmapMode: heatmapMode,
            palette: userPreferences.appTheme,
            trailsLayer: trailsLayer,
            mapStyle: mapStyle,
            onAddWaypoint: addWaypoint
        )
        .ignoresSafeArea()
        .navigationTitle("route_builder_title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbar(content: toolbarContent)
        .overlay(alignment: .bottom) {
            bottomControlCard
        }
        .alert("route_builder_save", isPresented: $showSaveAlert) {
            TextField("route_builder_name_placeholder", text: $routeName)
            Button("save", action: saveRoute)
            Button("cancel", role: .cancel) {}
        }
    }

    @ToolbarContentBuilder
    private func toolbarContent() -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("close", systemImage: "xmark", action: dismiss.callAsFunction)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("recording_workout_type", selection: $workoutType) {
                    ForEach(WorkoutType.allCases, id: \.rawValue) { type in
                        Text(type.description).tag(type)
                    }
                }
            } label: {
                Image(systemName: workoutTypeIcon)
            }

            Menu {
                Picker("workout_map_style", selection: $mapStyle) {
                    ForEach(ExploreMapStyle.allCases) { style in
                        Label(style.titleKey, systemImage: style.systemImage).tag(style)
                    }
                }
            } label: {
                Image(systemName: mapStyle.systemImage)
            }

            Menu {
                Picker("map_heatmap_source", selection: $heatmapMode) {
                    ForEach(ExploreHeatmapMode.allCases) { mode in
                        Label(mode.titleKey, systemImage: mode.systemImage).tag(mode)
                    }
                }
            } label: {
                Image(systemName: heatmapMode.isEnabled ? "flame.fill" : "flame")
                    .foregroundStyle(heatmapMode.isEnabled ? userPreferences.appTheme.accentColor : .primary)
            }

            Button {
                routeName = defaultRouteName
                showSaveAlert = true
            } label: {
                Text("save").fontWeight(.semibold)
            }
            .disabled(waypoints.count < 2 || isRouting)
        }
    }

    @ViewBuilder
    private var bottomControlCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: .regular) {
                statBlock(verbatim: WorkoutMetric.distance.description) {
                    WorkoutMetricText(metricValue: .longDistanceMeasurement(.init(value: totalDistanceMeters, unit: .meters)))
                }
                Divider().frame(height: 28)
                statBlock(title: "route_builder_estimated_time") {
                    WorkoutMetricText(metricValue: .duration(estimatedDurationSeconds))
                }
                Divider().frame(height: 28)
                statBlock(title: "route_builder_waypoints") {
                    Text(verbatim: "\(waypoints.count)")
                }
            }
            .monospacedDigit()

            HStack(spacing: .small) {
                Picker("routing_mode", selection: $snapToPaths) {
                    Text("route_builder_snap_to_paths").tag(true)
                    Text("route_builder_direct").tag(false)
                }
                .pickerStyle(.segmented)

                if isRouting {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if waypoints.count < 2 {
                Text("route_builder_tap_hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: .small) {
                builderActionButton("route_builder_undo", systemImage: "arrow.uturn.backward", disabled: waypoints.isEmpty || isRouting, action: undo)
                builderActionButton("route_builder_close_loop", systemImage: "arrow.trianglehead.2.clockwise.rotate.90", disabled: waypoints.count < 2 || isRouting, action: closeLoop)
                builderActionButton("route_builder_reverse", systemImage: "arrow.left.arrow.right", disabled: waypoints.count < 2 || isRouting, action: reverseRoute)
                builderActionButton("route_builder_clear", systemImage: "trash", role: .destructive, disabled: waypoints.isEmpty || isRouting, action: clearAll)
            }
        }
        .padding(.horizontal, .regular)
        .padding(.vertical, 14)
        .compatibleRegularGlassEffect(in: .rect(cornerRadius: .large))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, .small)
        .padding(.bottom, .small)
    }

    @ViewBuilder
    private func statBlock<Value: View>(title: LocalizedStringKey, @ViewBuilder value: () -> Value) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            value()
                .font(.headline.weight(.bold))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func statBlock<Value: View>(verbatim title: String, @ViewBuilder value: () -> Value) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            value()
                .font(.headline.weight(.bold))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func builderActionButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        role: ButtonRole? = nil,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .disabled(disabled)
    }

    private var workoutTypeIcon: String {
        switch workoutType {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .cycling: "figure.outdoor.cycle"
        case .skating: "figure.skating"
        case .hiking: "figure.hiking"
        case .unknown: "figure.mixed.cardio"
        }
    }

    private var defaultRouteName: String {
        "\(workoutType.description) Route"
    }

    // MARK: Actions

    private func addWaypoint(_ coordinate: CLLocationCoordinate2D) {
        guard !isRouting else { return }
        guard let previous = waypoints.last else {
            waypoints.append(coordinate)
            return
        }
        appendSegment(from: previous, to: coordinate)
    }

    private func closeLoop() {
        guard waypoints.count >= 2, let first = waypoints.first, let last = waypoints.last else { return }
        let dist = CLLocation(latitude: first.latitude, longitude: first.longitude)
            .distance(from: CLLocation(latitude: last.latitude, longitude: last.longitude))
        guard dist > 5 else { return }
        appendSegment(from: last, to: first)
    }

    private func appendSegment(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) {
        if !snapToPaths {
            waypoints.append(end)
            segments.append([start, end])
            return
        }

        let currentGen = routingGeneration
        isRouting = true
        let activeType = workoutType

        Task {
            let routedCoords = await Self.computePath(from: start, to: end, workoutType: activeType)
            guard currentGen == routingGeneration else { return }
            waypoints.append(end)
            segments.append(routedCoords)
            isRouting = false
        }
    }

    private func undo() {
        guard !waypoints.isEmpty else { return }
        waypoints.removeLast()
        if !segments.isEmpty {
            segments.removeLast()
        }
    }

    private func reverseRoute() {
        guard waypoints.count >= 2 else { return }
        waypoints.reverse()
        segments = segments.reversed().map { $0.reversed() }
    }

    private func clearAll() {
        routingGeneration += 1
        isRouting = false
        waypoints.removeAll()
        segments.removeAll()
    }

    private func saveRoute() {
        let trimmedName = routeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? defaultRouteName : trimmedName
        let planned = PlannedRoute(
            name: finalName,
            workoutType: workoutType,
            waypoints: waypoints.map(PlannedRoute.Coordinate.init),
            polylineCoordinates: combinedPolyline.map(PlannedRoute.Coordinate.init),
            distance: totalDistanceMeters
        )
        routeStore.add(planned)
        dismiss()
    }

    private static func computePath(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        workoutType: WorkoutType
    ) async -> [CLLocationCoordinate2D] {
        let preferredTransport: MKDirectionsTransportType = workoutType == .cycling ? .cycling : .walking
        if let coords = await requestDirections(from: start, to: end, transportType: preferredTransport) {
            return coords
        }
        if preferredTransport == .cycling,
           let fallbackCoords = await requestDirections(from: start, to: end, transportType: .walking) {
            return fallbackCoords
        }
        return [start, end]
    }

    private static func requestDirections(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        transportType: MKDirectionsTransportType
    ) async -> [CLLocationCoordinate2D]? {
        let request = MKDirections.Request()
        request.source = makeMapItem(for: start)
        request.destination = makeMapItem(for: end)
        request.transportType = transportType

        let directions = MKDirections(request: request)
        guard let response = try? await directions.calculate(),
              let route = response.routes.first
        else { return nil }

        let polyline = route.polyline
        let count = polyline.pointCount
        guard count > 1 else { return nil }
        var coords = Array(repeating: kCLLocationCoordinate2DInvalid, count: count)
        unsafe polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))
        return coords.filter { CLLocationCoordinate2DIsValid($0) }
    }

    private static func makeMapItem(for coordinate: CLLocationCoordinate2D) -> MKMapItem {
        if #available(iOS 26.0, *) {
            return MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
        } else {
            return MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        }
    }
}
