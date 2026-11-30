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

enum ExploreMapStyle: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case standard
    case topo
    case outdoor
    case hybrid
    case imagery

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .standard: "workout_map_style_standard"
        case .topo: "workout_map_style_topo"
        case .outdoor: "workout_map_style_outdoor"
        case .hybrid: "workout_map_style_hybrid"
        case .imagery: "workout_map_style_imagery"
        }
    }

    var systemImage: String {
        switch self {
        case .standard: "map"
        case .topo: "mountain.2.fill"
        case .outdoor: "figure.run"
        case .hybrid: "map.fill"
        case .imagery: "globe.europe.africa.fill"
        }
    }

    var usesCustomBaseTiles: Bool {
        self == .topo || self == .outdoor
    }

    var mapConfiguration: MKMapConfiguration {
        switch self {
        case .standard, .topo, .outdoor:
            MKStandardMapConfiguration(elevationStyle: .realistic)
        case .hybrid:
            MKHybridMapConfiguration(elevationStyle: .realistic)
        case .imagery:
            MKImageryMapConfiguration(elevationStyle: .realistic)
        }
    }

    func makeBaseTileOverlay() -> CustomURLTileOverlay? {
        switch self {
        case .topo:
            return CustomURLTileOverlay(
                urlTemplate: "https://{s}.tile.opentopomap.org/{z}/{x}/{y}.png",
                subdomains: ["a", "b", "c"],
                canReplaceMapContent: true,
                minimumZ: 1,
                maximumZ: 16
            )
        case .outdoor:
            return CustomURLTileOverlay(
                urlTemplate: "https://{s}.tile-cyclosm.openstreetmap.fr/cyclosm/{z}/{x}/{y}.png",
                subdomains: ["a", "b", "c"],
                canReplaceMapContent: true,
                minimumZ: 1,
                maximumZ: 17
            )
        case .standard, .hybrid, .imagery:
            return nil
        }
    }
}

struct ExploreMapCameraCommand: Equatable {
    enum Action: Equatable {
        case centerOnUser
        case fitCoordinates([PlannedRoute.Coordinate])
    }

    let id = UUID()
    let action: Action
}

struct ExploreMapView: UIViewRepresentable {

    let heatmapTracks: [[CLLocationCoordinate2D]]
    let heatmapSignature: Int
    let heatmapSettings: HeatmapFilterSettings
    let nearbyRoutes: [NearbyRouteItem]
    let selectedRoute: NearbyRouteItem?
    let mapStyle: ExploreMapStyle
    let cameraCommand: ExploreMapCameraCommand?
    let onRegionDidChange: (CLLocationCoordinate2D) -> Void
    let onSelectRouteID: (String) -> Void
    var onLocationPermissionDenied: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onRegionDidChange: onRegionDidChange,
            onSelectRouteID: onSelectRouteID,
            onLocationPermissionDenied: onLocationPermissionDenied
        )
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        context.coordinator.boundMapView = mapView
        context.coordinator.locationManager.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsScale = true
        mapView.showsCompass = false
        mapView.pointOfInterestFilter = .includingAll
        mapView.preferredConfiguration = mapStyle.mapConfiguration
        mapView.userTrackingMode = .follow
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onRegionDidChange = onRegionDidChange
        coordinator.onSelectRouteID = onSelectRouteID
        coordinator.onLocationPermissionDenied = onLocationPermissionDenied

        let styleChanged = coordinator.lastMapStyle != mapStyle
        let modeChanged = coordinator.lastHeatmapMode != heatmapSettings.mode
        let trailsChanged = coordinator.lastTrailsOverlay != heatmapSettings.trailsOverlay
        let tracksChanged = coordinator.lastHeatmapSignature != heatmapSignature
        let paletteOrOpacityChanged = coordinator.lastPalette != heatmapSettings.palette
            || abs(coordinator.lastOpacity - heatmapSettings.opacity) > 0.001

        if styleChanged {
            coordinator.lastMapStyle = mapStyle
            mapView.preferredConfiguration = mapStyle.mapConfiguration
        }

        coordinator.activePalette = heatmapSettings.palette
        coordinator.activeAlpha = CGFloat(heatmapSettings.opacity)
        coordinator.activeHeatmapMode = heatmapSettings.mode

        if styleChanged || modeChanged || trailsChanged || tracksChanged {
            coordinator.lastHeatmapMode = heatmapSettings.mode
            coordinator.lastTrailsOverlay = heatmapSettings.trailsOverlay
            coordinator.lastHeatmapSignature = heatmapSignature
            coordinator.lastPalette = heatmapSettings.palette
            coordinator.lastOpacity = heatmapSettings.opacity

            coordinator.rebuildOverlays(
                on: mapView,
                mapStyle: mapStyle,
                settings: heatmapSettings,
                heatmapTracks: heatmapTracks,
                selectedRoute: selectedRoute
            )
            coordinator.lastSelectedRouteID = selectedRoute?.id
        } else if paletteOrOpacityChanged {
            coordinator.lastPalette = heatmapSettings.palette
            coordinator.lastOpacity = heatmapSettings.opacity
            let areaAlpha = coordinator.areaAlpha(for: heatmapSettings)
            coordinator.areaHeatmapRenderer?.update(palette: heatmapSettings.palette, alpha: areaAlpha)
            coordinator.personalHeatmapRenderer?.update(palette: heatmapSettings.palette, alpha: CGFloat(heatmapSettings.opacity))
        }

        let selectedID = selectedRoute?.id
        if coordinator.lastSelectedRouteID != selectedID {
            coordinator.lastSelectedRouteID = selectedID
            coordinator.updateSelectedRouteOverlays(on: mapView, selectedRoute: selectedRoute)
        }

        let routeIDs = nearbyRoutes.map(\.id)
        if coordinator.lastNearbyRouteIDs != routeIDs || coordinator.lastAnnotatedSelectedID != selectedID {
            coordinator.lastNearbyRouteIDs = routeIDs
            coordinator.lastAnnotatedSelectedID = selectedID

            let oldRouteAnnotations = mapView.annotations.filter { $0 is RoutePinAnnotation }
            mapView.removeAnnotations(oldRouteAnnotations)

            var annotations: [RoutePinAnnotation] = []
            for item in nearbyRoutes.prefix(25) where item.id != selectedID {
                let pinCoordinate = mapStyle.usesCustomBaseTiles
                    ? item.startCoordinate
                    : CoordinateConverter.displayCoordinate(for: item.startCoordinate)
                annotations.append(RoutePinAnnotation(
                    routeID: item.id,
                    title: item.title,
                    coordinate: pinCoordinate,
                    kind: .nearby(item.workoutType, isPlanned: item.isPlanned)
                ))
            }
            if let selectedRoute {
                if let start = selectedRoute.coordinates.first {
                    let startCoord = mapStyle.usesCustomBaseTiles ? start : CoordinateConverter.displayCoordinate(for: start)
                    annotations.append(RoutePinAnnotation(
                        routeID: selectedRoute.id,
                        title: selectedRoute.title,
                        coordinate: startCoord,
                        kind: .selectedStart
                    ))
                }
                if let end = selectedRoute.coordinates.last, selectedRoute.coordinates.count > 1 {
                    let endCoord = mapStyle.usesCustomBaseTiles ? end : CoordinateConverter.displayCoordinate(for: end)
                    annotations.append(RoutePinAnnotation(
                        routeID: selectedRoute.id,
                        title: nil,
                        coordinate: endCoord,
                        kind: .selectedEnd
                    ))
                }
            }
            mapView.addAnnotations(annotations)
        }

        if let cameraCommand, coordinator.lastCameraCommandID != cameraCommand.id {
            coordinator.lastCameraCommandID = cameraCommand.id
            switch cameraCommand.action {
            case .centerOnUser:
                coordinator.handleCenterOnUserRequest(on: mapView)
            case .fitCoordinates(let storedCoords):
                let rawCoords = storedCoords.map(\.clCoordinate)
                let coords = mapStyle.usesCustomBaseTiles ? rawCoords : CoordinateConverter.displayCoordinates(for: rawCoords)
                guard !coords.isEmpty else { break }
                if coords.count == 1, let only = coords.first {
                    let region = MKCoordinateRegion(center: only, latitudinalMeters: 1500, longitudinalMeters: 1500)
                    mapView.setRegion(region, animated: true)
                } else {
                    let polyline = unsafe MKPolyline(coordinates: coords, count: coords.count)
                    let padding = UIEdgeInsets(top: 90, left: 48, bottom: 260, right: 48)
                    mapView.setVisibleMapRect(polyline.boundingMapRect, edgePadding: padding, animated: true)
                }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, CLLocationManagerDelegate {
        var onRegionDidChange: (CLLocationCoordinate2D) -> Void
        var onSelectRouteID: (String) -> Void
        var onLocationPermissionDenied: (() -> Void)?

        let locationManager = CLLocationManager()
        weak var boundMapView: MKMapView?
        var pendingCenterOnUser = false

        var lastMapStyle: ExploreMapStyle?
        var lastHeatmapSignature: Int?
        var lastHeatmapMode: ExploreHeatmapMode?
        var lastTrailsOverlay: WaymarkedTrailsLayer?
        var lastPalette: HeatmapPalette = .emerald
        var lastOpacity: Double = 0.85
        var lastSelectedRouteID: String?
        var lastAnnotatedSelectedID: String?
        var lastNearbyRouteIDs: [String] = []
        var lastCameraCommandID: UUID?

        var activePalette: HeatmapPalette = .emerald
        var activeAlpha: CGFloat = 0.85
        var activeHeatmapMode: ExploreHeatmapMode = .personal

        var baseTileOverlay: CustomURLTileOverlay?
        var areaHeatmapOverlay: AreaHeatmapOverlay?
        weak var areaHeatmapRenderer: AreaHeatmapOverlayRenderer?
        var trailsTileOverlay: CustomURLTileOverlay?
        var personalHeatmapOverlay: MovementHeatmapOverlay?
        weak var personalHeatmapRenderer: MovementHeatmapOverlayRenderer?
        fileprivate var selectedCasingPolyline: RouteCasingPolyline?
        fileprivate var selectedRoutePolyline: RouteHighlightPolyline?
        var selectedRouteColor: Color = .accentColor
        private var didInitialFocusOnData = false

        init(
            onRegionDidChange: @escaping (CLLocationCoordinate2D) -> Void,
            onSelectRouteID: @escaping (String) -> Void,
            onLocationPermissionDenied: (() -> Void)?
        ) {
            self.onRegionDidChange = onRegionDidChange
            self.onSelectRouteID = onSelectRouteID
            self.onLocationPermissionDenied = onLocationPermissionDenied
        }

        func handleCenterOnUserRequest(on mapView: MKMapView) {
            switch locationManager.authorizationStatus {
            case .notDetermined:
                pendingCenterOnUser = true
                locationManager.requestWhenInUseAuthorization()
            case .authorizedWhenInUse, .authorizedAlways:
                centerNowOrRequestFix(on: mapView)
            case .denied, .restricted:
                pendingCenterOnUser = false
                onLocationPermissionDenied?()
            @unknown default:
                pendingCenterOnUser = true
                locationManager.requestWhenInUseAuthorization()
            }
        }

        private func centerNowOrRequestFix(on mapView: MKMapView) {
            mapView.showsUserLocation = true
            if let location = mapView.userLocation.location ?? locationManager.location {
                pendingCenterOnUser = false
                let region = MKCoordinateRegion(
                    center: location.coordinate,
                    latitudinalMeters: 2500,
                    longitudinalMeters: 2500
                )
                mapView.setRegion(region, animated: true)
            } else {
                pendingCenterOnUser = true
                locationManager.requestLocation()
                mapView.setUserTrackingMode(.follow, animated: true)
            }
        }

        nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let status = self.locationManager.authorizationStatus
                switch status {
                case .authorizedWhenInUse, .authorizedAlways:
                    self.boundMapView?.showsUserLocation = true
                    if self.pendingCenterOnUser, let mapView = self.boundMapView {
                        self.centerNowOrRequestFix(on: mapView)
                    }
                case .denied, .restricted:
                    if self.pendingCenterOnUser {
                        self.pendingCenterOnUser = false
                        self.onLocationPermissionDenied?()
                    }
                case .notDetermined:
                    break
                @unknown default:
                    break
                }
            }
        }

        nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            guard let coord = locations.last?.coordinate else { return }
            Task { @MainActor [weak self] in
                guard let self, self.pendingCenterOnUser, let mapView = self.boundMapView else { return }
                self.pendingCenterOnUser = false
                let region = MKCoordinateRegion(center: coord, latitudinalMeters: 2500, longitudinalMeters: 2500)
                mapView.setRegion(region, animated: true)
            }
        }

        nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            Task { @MainActor [weak self] in
                self?.pendingCenterOnUser = false
            }
        }

        func areaAlpha(for settings: HeatmapFilterSettings) -> CGFloat {
            settings.mode == .combined ? CGFloat(settings.opacity * 0.72) : CGFloat(settings.opacity)
        }

        func rebuildOverlays(
            on mapView: MKMapView,
            mapStyle: ExploreMapStyle,
            settings: HeatmapFilterSettings,
            heatmapTracks: [[CLLocationCoordinate2D]],
            selectedRoute: NearbyRouteItem?
        ) {
            mapView.removeOverlays(mapView.overlays)
            baseTileOverlay = nil
            areaHeatmapOverlay = nil
            areaHeatmapRenderer = nil
            trailsTileOverlay = nil
            personalHeatmapOverlay = nil
            personalHeatmapRenderer = nil
            selectedCasingPolyline = nil
            selectedRoutePolyline = nil

            let overlayLevel: MKOverlayLevel = mapStyle.usesCustomBaseTiles ? .aboveLabels : .aboveRoads

            if let base = mapStyle.makeBaseTileOverlay() {
                baseTileOverlay = base
                mapView.addOverlay(base, level: .aboveLabels)
            }

            if settings.mode.showsArea {
                let area = AreaHeatmapOverlay()
                areaHeatmapOverlay = area
                mapView.addOverlay(area, level: overlayLevel)
            }

            if let template = settings.trailsOverlay.urlTemplate {
                let trails = CustomURLTileOverlay(
                    urlTemplate: template,
                    canReplaceMapContent: false,
                    minimumZ: 8,
                    maximumZ: 16
                )
                trailsTileOverlay = trails
                mapView.addOverlay(trails, level: overlayLevel)
            }

            if settings.mode.showsPersonal, !heatmapTracks.isEmpty {
                let personal = MovementHeatmapOverlay(coordinateTracks: heatmapTracks)
                personalHeatmapOverlay = personal
                mapView.addOverlay(personal, level: overlayLevel)
            }

            updateSelectedRouteOverlays(on: mapView, selectedRoute: selectedRoute)
        }

        func updateSelectedRouteOverlays(on mapView: MKMapView, selectedRoute: NearbyRouteItem?) {
            if let existingCasing = selectedCasingPolyline {
                mapView.removeOverlay(existingCasing)
                selectedCasingPolyline = nil
            }
            if let existingPolyline = selectedRoutePolyline {
                mapView.removeOverlay(existingPolyline)
                selectedRoutePolyline = nil
            }
            selectedRouteColor = selectedRoute?.workoutType.color ?? activePalette.accentColor

            if let selectedRoute, selectedRoute.coordinates.count > 1 {
                let coords = mapView.preferredConfiguration is MKStandardMapConfiguration || mapView.preferredConfiguration is MKImageryMapConfiguration
                    ? CoordinateConverter.displayCoordinates(for: selectedRoute.coordinates)
                    : selectedRoute.coordinates
                let casing = unsafe RouteCasingPolyline(coordinates: coords, count: coords.count)
                let inner = unsafe RouteHighlightPolyline(coordinates: coords, count: coords.count)
                selectedCasingPolyline = casing
                selectedRoutePolyline = inner
                mapView.addOverlay(casing, level: .aboveLabels)
                mapView.addOverlay(inner, level: .aboveLabels)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let area = overlay as? AreaHeatmapOverlay {
                let alpha = activeHeatmapMode == .combined ? activeAlpha * 0.72 : activeAlpha
                let renderer = AreaHeatmapOverlayRenderer(overlay: area, palette: activePalette, alpha: alpha)
                areaHeatmapRenderer = renderer
                return renderer
            }
            if let heatmap = overlay as? MovementHeatmapOverlay {
                let renderer = MovementHeatmapOverlayRenderer(overlay: heatmap, palette: activePalette, alpha: activeAlpha)
                personalHeatmapRenderer = renderer
                return renderer
            }
            if let tileOverlay = overlay as? CustomURLTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tileOverlay)
            }
            if let casing = overlay as? RouteCasingPolyline {
                let renderer = MKPolylineRenderer(polyline: casing)
                renderer.strokeColor = UIColor.black.withAlphaComponent(0.45)
                renderer.lineWidth = 9
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            if let highlight = overlay as? RouteHighlightPolyline {
                let renderer = MKPolylineRenderer(polyline: highlight)
                renderer.strokeColor = UIColor(selectedRouteColor)
                renderer.lineWidth = 5.5
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? RoutePinAnnotation else { return nil }
            let identifier = "ExploreRoutePin"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: pin, reuseIdentifier: identifier)
            view.annotation = pin
            view.canShowCallout = false
            switch pin.kind {
            case .nearby(let workoutType, let isPlanned):
                view.markerTintColor = UIColor(workoutType.color)
                view.glyphImage = UIImage(systemName: isPlanned ? "point.bottomleft.forward.to.point.topright.scurvepath" : "figure.run")
                view.displayPriority = .defaultLow
            case .selectedStart:
                view.markerTintColor = .systemGreen
                view.glyphImage = UIImage(systemName: "play.fill")
                view.displayPriority = .required
            case .selectedEnd:
                view.markerTintColor = .systemRed
                view.glyphImage = UIImage(systemName: "flag.checkered")
                view.displayPriority = .required
            }
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            guard let pin = annotation as? RoutePinAnnotation else { return }
            mapView.deselectAnnotation(annotation, animated: false)
            onSelectRouteID(pin.routeID)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            onRegionDidChange(mapView.centerCoordinate)
        }

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            if let coord = userLocation.location?.coordinate {
                if pendingCenterOnUser {
                    pendingCenterOnUser = false
                    let region = MKCoordinateRegion(center: coord, latitudinalMeters: 2500, longitudinalMeters: 2500)
                    mapView.setRegion(region, animated: true)
                }
                if !didInitialFocusOnData {
                    didInitialFocusOnData = true
                    let region = MKCoordinateRegion(center: coord, latitudinalMeters: 4000, longitudinalMeters: 4000)
                    mapView.setRegion(region, animated: false)
                    onRegionDidChange(coord)
                }
            }
        }
    }
}

extension UserPreferenceKeys {
    static let mapStyle = preferenceKey(for: "mapStyle")
}

extension UserPreferences {
    var mapStyle: ExploreMapStyle {
        get { value(for: UserPreferenceKeys.mapStyle) ?? .standard }
        set { setValue(newValue, for: UserPreferenceKeys.mapStyle) }
    }
}

private final class RouteCasingPolyline: MKPolyline {}
private final class RouteHighlightPolyline: MKPolyline {}

private final class RoutePinAnnotation: NSObject, MKAnnotation {
    enum Kind {
        case nearby(WorkoutType, isPlanned: Bool)
        case selectedStart
        case selectedEnd
    }

    let routeID: String
    let title: String?
    let coordinate: CLLocationCoordinate2D
    let kind: Kind

    init(routeID: String, title: String?, coordinate: CLLocationCoordinate2D, kind: Kind) {
        self.routeID = routeID
        self.title = title
        self.coordinate = coordinate
        self.kind = kind
        super.init()
    }
}
