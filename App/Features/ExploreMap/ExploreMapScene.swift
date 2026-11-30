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
import UniformTypeIdentifiers

struct ExploreMapScene: View {

    @Environment(PlannedRouteStore.self) private var routeStore
    @Environment(UserPreferences.self) private var userPreferences
    @Environment(Router.self) private var router
    @Environment(RouterNode.self) private var node
    @Query private var finishedWorkouts: [Workout]

    @State private var heatmapSettings = HeatmapFilterSettings()
    @State private var mapStyle: ExploreMapStyle = .standard
    @State private var filter: NearbyRouteFilter = .all
    @State private var isNearbyCardExpanded: Bool = false
    @State private var selectedRoute: NearbyRouteItem?
    @State private var mapCenterCoordinate: CLLocationCoordinate2D?
    @State private var cameraCommand: ExploreMapCameraCommand?
    @State private var showHeatmapFilters: Bool = false
    @State private var showGPSTracksList: Bool = false
    @State private var showRouteImporter: Bool = false
    @State private var exportedRouteFile: ExportedRouteFile?
    @State private var transferError: Error?
    @State private var focusedTrackID: String?

    @State private var allPersonalTracks: [PersonalTrack] = []
    @State private var recordedRouteItems: [NearbyRouteItem] = []

    private var effectiveHeatmapSettings: HeatmapFilterSettings {
        var settings = heatmapSettings
        settings.palette = userPreferences.appTheme
        return settings
    }

    private var workoutsSignature: String {
        finishedWorkouts
            .map { "\($0.id.uuidString):\($0.lastEditDate.timeIntervalSinceReferenceDate)" }
            .joined(separator: "|")
    }

    private var filteredPersonalTracks: [[CLLocationCoordinate2D]] {
        if let focusedTrackID {
            return allPersonalTracks
                .filter { $0.routeItemID == focusedTrackID }
                .map(\.coordinates)
        }
        let cutoff = heatmapSettings.personalTimeRange.cutoffDate
        return allPersonalTracks.compactMap { track in
            if let requiredType = heatmapSettings.personalWorkoutType, track.workoutType != requiredType {
                return nil
            }
            if let cutoff, track.date < cutoff {
                return nil
            }
            return track.coordinates
        }
    }

    private var filteredTracksSignature: Int {
        var hasher = Hasher()
        hasher.combine(workoutsSignature)
        hasher.combine(focusedTrackID)
        hasher.combine(heatmapSettings.personalWorkoutType?.rawValue)
        hasher.combine(heatmapSettings.personalTimeRange)
        return hasher.finalize()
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
            heatmapTracks: filteredPersonalTracks,
            heatmapSignature: filteredTracksSignature,
            heatmapSettings: effectiveHeatmapSettings,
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
            gpsTracksPill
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
                onCreateRoute: openRouteBuilder,
                onShareRoute: shareRoute,
                onImportRoute: {
                    showRouteImporter = true
                }
            )
            .padding(.horizontal, .small)
            .padding(.bottom, .small)
        }
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(
            isPresented: $showRouteImporter,
            allowedContentTypes: [.json, UTType(filenameExtension: "gpx")].compactMap(\.self),
            allowsMultipleSelection: true,
            onCompletion: handleRouteImport
        )
        .sheet(item: $exportedRouteFile) { file in
            ShareSheet(items: [file.url]) {
                try? FileManager.default.removeItem(at: file.url)
                exportedRouteFile = nil
            }
        }
        .errorAlert($transferError)
        .sheet(isPresented: $showHeatmapFilters) {
            HeatmapFilterSheet(
                settings: $heatmapSettings,
                personalTrackCount: filteredPersonalTracks.count
            )
        }
        .sheet(isPresented: $showGPSTracksList) {
            GPSTracksListSheet(
                tracks: recordedRouteItems,
                focusedTrackID: focusedTrackID,
                onSelectAll: {
                    focusedTrackID = nil
                    if !heatmapSettings.mode.showsPersonal {
                        heatmapSettings.mode = .personal
                    }
                },
                onSelectTrack: { item in
                    focusedTrackID = item.id
                    heatmapSettings.mode = .personal
                    if !item.storedCoordinates.isEmpty {
                        cameraCommand = ExploreMapCameraCommand(action: .fitCoordinates(item.storedCoordinates))
                    }
                }
            )
        }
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
    private var gpsTracksPill: some View {
        HStack(spacing: 6) {
            Button {
                showGPSTracksList = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: focusedTrackID != nil ? "figure.run" : "flame.fill")
                        .foregroundStyle(userPreferences.appTheme.accentColor)
                    if let focusedTrackID,
                       let focusedTrack = recordedRouteItems.first(where: { $0.id == focusedTrackID }) {
                        Text(focusedTrack.title)
                            .lineLimit(1)
                    } else if recordedRouteItems.isEmpty {
                        Text("map_heatmap_empty_notice")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("map_gps_tracks_count_\(recordedRouteItems.count)")
                    }
                }
            }
            .buttonStyle(.plain)

            if focusedTrackID != nil {
                Button {
                    focusedTrackID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .compatibleRegularGlassEffect(in: .capsule)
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
            .tint(userPreferences.appTheme.accentColor)

            VStack(spacing: 0) {
                Button {
                    showHeatmapFilters = true
                } label: {
                    Image(systemName: heatmapSettings.mode.isEnabled ? "flame.fill" : "flame")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(heatmapSettings.mode.isEnabled ? userPreferences.appTheme.accentColor : .primary)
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
        let tracks = filteredPersonalTracks.map { $0.map(PlannedRoute.Coordinate.init) }
        let center = (mapCenterCoordinate ?? recordedRouteItems.first?.startCoordinate).map(PlannedRoute.Coordinate.init)
        node.route(RouteBuilderRoute(
            initialCenter: center,
            heatmapTracks: tracks,
            initialMapStyle: mapStyle,
            initialHeatmapMode: heatmapSettings.mode,
            initialPalette: userPreferences.appTheme,
            initialTrailsLayer: heatmapSettings.trailsOverlay
        ))
    }

    private func shareRoute(_ item: NearbyRouteItem, format: BackupType) {
        do {
            exportedRouteFile = try RouteTransferService.exportFile(for: item, format: format)
        } catch {
            transferError = error
        }
    }

    private func handleRouteImport(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            let imported = try RouteTransferService.importRoutes(from: urls)
            for route in imported.reversed() {
                routeStore.add(route)
            }
            if let first = imported.first {
                filter = .all
                let coords = first.coordinates
                if !coords.isEmpty {
                    cameraCommand = ExploreMapCameraCommand(action: .fitCoordinates(coords.map(PlannedRoute.Coordinate.init)))
                }
            }
        } catch {
            transferError = error
        }
    }

    private func rebuildWorkoutDerivedData() {
        var tracks: [PersonalTrack] = []
        var items: [NearbyRouteItem] = []

        for workout in finishedWorkouts {
            let sorted = workout.route.sorted { $0.timestamp < $1.timestamp }
            guard sorted.count > 1 else { continue }
            let coords = sorted.map(\.coordinate)
            let routeItemID = "workout-\(workout.id.uuidString)"
            tracks.append(PersonalTrack(routeItemID: routeItemID, workoutType: workout.type, date: workout.startDate, coordinates: coords))

            let title = workout.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? workout.name!
                : "\(workout.type.description) · \(workout.startDate.formatted(date: .abbreviated, time: .omitted))"

            items.append(NearbyRouteItem(
                id: routeItemID,
                source: .workout(workout.id),
                title: title,
                workoutType: workout.type,
                distance: workout.distance,
                coordinates: coords.map(PlannedRoute.Coordinate.init),
                date: workout.startDate
            ))
        }

        allPersonalTracks = tracks
        recordedRouteItems = items
    }

    private struct PersonalTrack {
        let routeItemID: String
        let workoutType: WorkoutType
        let date: Date
        let coordinates: [CLLocationCoordinate2D]
    }
}
