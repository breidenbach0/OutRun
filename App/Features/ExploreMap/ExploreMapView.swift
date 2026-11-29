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

enum ExploreMapStyle: String, CaseIterable, Identifiable, Hashable {
    case standard, hybrid, imagery

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .standard: "workout_map_style_standard"
        case .hybrid: "workout_map_style_hybrid"
        case .imagery: "workout_map_style_imagery"
        }
    }

    var systemImage: String {
        switch self {
        case .standard: "map"
        case .hybrid: "map.fill"
        case .imagery: "globe.europe.africa.fill"
        }
    }

    var mapConfiguration: MKMapConfiguration {
        switch self {
        case .standard: MKStandardMapConfiguration(elevationStyle: .realistic)
        case .hybrid: MKHybridMapConfiguration(elevationStyle: .realistic)
        case .imagery: MKImageryMapConfiguration(elevationStyle: .realistic)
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
    let heatmapMode: ExploreHeatmapMode
    let nearbyRoutes: [NearbyRouteItem]
    let selectedRoute: NearbyRouteItem?
    let mapStyle: ExploreMapStyle
    let cameraCommand: ExploreMapCameraCommand?
    let onRegionDidChange: (CLLocationCoordinate2D) -> Void
    let onSelectRouteID: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onRegionDidChange: onRegionDidChange, onSelectRouteID: onSelectRouteID)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsScale = true
        mapView.showsCompass = false
        mapView.pointOfInterestFilter = .includingAll
        mapView.preferredConfiguration = mapStyle.mapConfiguration
        mapView.userTrackingMode = .follow
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.onRegionDidChange = onRegionDidChange
        context.coordinator.onSelectRouteID = onSelectRouteID

        if context.coordinator.lastMapStyle != mapStyle {
            context.coordinator.lastMapStyle = mapStyle
            mapView.preferredConfiguration = mapStyle.mapConfiguration
        }

        let needsHeatmapUpdate = context.coordinator.lastHeatmapSignature != heatmapSignature
            || context.coordinator.lastHeatmapMode != heatmapMode
        if needsHeatmapUpdate {
            context.coordinator.lastHeatmapSignature = heatmapSignature
            context.coordinator.lastHeatmapMode = heatmapMode

            if let existingArea = context.coordinator.areaHeatmapOverlay {
                mapView.removeOverlay(existingArea)
                context.coordinator.areaHeatmapOverlay = nil
            }
            if let existingPersonal = context.coordinator.heatmapOverlay {
                mapView.removeOverlay(existingPersonal)
                context.coordinator.heatmapOverlay = nil
            }

            if heatmapMode.showsArea {
                let areaOverlay = AreaHeatmapTileOverlay()
                context.coordinator.areaHeatmapOverlay = areaOverlay
                mapView.addOverlay(areaOverlay, level: .aboveRoads)
            }
            if heatmapMode.showsPersonal, !heatmapTracks.isEmpty {
                let overlay = MovementHeatmapOverlay(coordinateTracks: heatmapTracks)
                context.coordinator.heatmapOverlay = overlay
                mapView.addOverlay(overlay, level: .aboveRoads)
            }
        }

        let selectedID = selectedRoute?.id
        if context.coordinator.lastSelectedRouteID != selectedID {
            context.coordinator.lastSelectedRouteID = selectedID
            if let existingCasing = context.coordinator.selectedCasingPolyline {
                mapView.removeOverlay(existingCasing)
                context.coordinator.selectedCasingPolyline = nil
            }
            if let existingPolyline = context.coordinator.selectedRoutePolyline {
                mapView.removeOverlay(existingPolyline)
                context.coordinator.selectedRoutePolyline = nil
            }
            context.coordinator.selectedRouteColor = selectedRoute?.workoutType.color ?? .accentColor

            if let selectedRoute, selectedRoute.coordinates.count > 1 {
                let coords = selectedRoute.coordinates
                let casing = unsafe RouteCasingPolyline(coordinates: coords, count: coords.count)
                let inner = unsafe RouteHighlightPolyline(coordinates: coords, count: coords.count)
                context.coordinator.selectedCasingPolyline = casing
                context.coordinator.selectedRoutePolyline = inner
                mapView.addOverlay(casing, level: .aboveLabels)
                mapView.addOverlay(inner, level: .aboveLabels)
            }
        }

        let routeIDs = nearbyRoutes.map(\.id)
        if context.coordinator.lastNearbyRouteIDs != routeIDs || context.coordinator.lastAnnotatedSelectedID != selectedID {
            context.coordinator.lastNearbyRouteIDs = routeIDs
            context.coordinator.lastAnnotatedSelectedID = selectedID

            let oldRouteAnnotations = mapView.annotations.filter { $0 is RoutePinAnnotation }
            mapView.removeAnnotations(oldRouteAnnotations)

            var annotations: [RoutePinAnnotation] = []
            for item in nearbyRoutes.prefix(25) where item.id != selectedID {
                annotations.append(RoutePinAnnotation(
                    routeID: item.id,
                    title: item.title,
                    coordinate: item.startCoordinate,
                    kind: .nearby(item.workoutType, isPlanned: item.isPlanned)
                ))
            }
            if let selectedRoute {
                if let start = selectedRoute.coordinates.first {
                    annotations.append(RoutePinAnnotation(
                        routeID: selectedRoute.id,
                        title: selectedRoute.title,
                        coordinate: start,
                        kind: .selectedStart
                    ))
                }
                if let end = selectedRoute.coordinates.last, selectedRoute.coordinates.count > 1 {
                    annotations.append(RoutePinAnnotation(
                        routeID: selectedRoute.id,
                        title: nil,
                        coordinate: end,
                        kind: .selectedEnd
                    ))
                }
            }
            mapView.addAnnotations(annotations)
        }

        if let cameraCommand, context.coordinator.lastCameraCommandID != cameraCommand.id {
            context.coordinator.lastCameraCommandID = cameraCommand.id
            switch cameraCommand.action {
            case .centerOnUser:
                if let userLocation = mapView.userLocation.location {
                    let region = MKCoordinateRegion(
                        center: userLocation.coordinate,
                        latitudinalMeters: 2500,
                        longitudinalMeters: 2500
                    )
                    mapView.setRegion(region, animated: true)
                } else {
                    mapView.setUserTrackingMode(.follow, animated: true)
                }
            case .fitCoordinates(let storedCoords):
                let coords = storedCoords.map(\.clCoordinate)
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
    final class Coordinator: NSObject, MKMapViewDelegate {
        var onRegionDidChange: (CLLocationCoordinate2D) -> Void
        var onSelectRouteID: (String) -> Void

        var lastMapStyle: ExploreMapStyle?
        var lastHeatmapSignature: Int?
        var lastHeatmapMode: ExploreHeatmapMode?
        var lastSelectedRouteID: String?
        var lastAnnotatedSelectedID: String?
        var lastNearbyRouteIDs: [String] = []
        var lastCameraCommandID: UUID?

        var areaHeatmapOverlay: AreaHeatmapTileOverlay?
        var heatmapOverlay: MovementHeatmapOverlay?
        fileprivate var selectedCasingPolyline: RouteCasingPolyline?
        fileprivate var selectedRoutePolyline: RouteHighlightPolyline?
        var selectedRouteColor: Color = .accentColor
        private var didInitialFocusOnData = false

        init(
            onRegionDidChange: @escaping (CLLocationCoordinate2D) -> Void,
            onSelectRouteID: @escaping (String) -> Void
        ) {
            self.onRegionDidChange = onRegionDidChange
            self.onSelectRouteID = onSelectRouteID
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tileOverlay = overlay as? AreaHeatmapTileOverlay {
                let renderer = MKTileOverlayRenderer(tileOverlay: tileOverlay)
                renderer.alpha = lastHeatmapMode == .combined ? 0.65 : 0.88
                return renderer
            }
            if let heatmap = overlay as? MovementHeatmapOverlay {
                return MovementHeatmapOverlayRenderer(overlay: heatmap)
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
            if !didInitialFocusOnData, let coord = userLocation.location?.coordinate {
                didInitialFocusOnData = true
                let region = MKCoordinateRegion(center: coord, latitudinalMeters: 4000, longitudinalMeters: 4000)
                mapView.setRegion(region, animated: false)
                onRegionDidChange(coord)
            }
        }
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
