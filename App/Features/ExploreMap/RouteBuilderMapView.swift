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
import SwiftUI

struct RouteBuilderMapView: UIViewRepresentable {

    let initialCenter: CLLocationCoordinate2D?
    let waypoints: [CLLocationCoordinate2D]
    let polylineCoordinates: [CLLocationCoordinate2D]
    let heatmapTracks: [[CLLocationCoordinate2D]]
    let heatmapMode: ExploreHeatmapMode
    let palette: HeatmapPalette
    let trailsLayer: WaymarkedTrailsLayer
    let mapStyle: ExploreMapStyle
    let onAddWaypoint: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(initialCenter: initialCenter, onAddWaypoint: onAddWaypoint)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsScale = true
        mapView.preferredConfiguration = mapStyle.mapConfiguration

        if let initialCenter {
            let region = MKCoordinateRegion(center: initialCenter, latitudinalMeters: 2500, longitudinalMeters: 2500)
            mapView.setRegion(region, animated: false)
            context.coordinator.didSetInitialRegion = true
        } else {
            mapView.userTrackingMode = .follow
        }

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        mapView.addGestureRecognizer(tap)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onAddWaypoint = onAddWaypoint
        coordinator.activePalette = palette

        let styleChanged = coordinator.lastMapStyle != mapStyle
        let heatmapChanged = coordinator.lastHeatmapMode != heatmapMode
        let trailsChanged = coordinator.lastTrailsLayer != trailsLayer

        if styleChanged {
            coordinator.lastMapStyle = mapStyle
            mapView.preferredConfiguration = mapStyle.mapConfiguration
        }

        if styleChanged || heatmapChanged || trailsChanged {
            coordinator.lastHeatmapMode = heatmapMode
            coordinator.lastTrailsLayer = trailsLayer
            coordinator.rebuildOverlays(
                on: mapView,
                mapStyle: mapStyle,
                heatmapMode: heatmapMode,
                trailsLayer: trailsLayer,
                heatmapTracks: heatmapTracks,
                polylineCoordinates: polylineCoordinates
            )
            coordinator.lastPolylineSignature = polylineSignature
        }

        if coordinator.lastPolylineSignature != polylineSignature {
            coordinator.lastPolylineSignature = polylineSignature
            coordinator.updateRoutePolyline(on: mapView, polylineCoordinates: polylineCoordinates)
        }

        let waypointsSig = waypoints.map { "\($0.latitude),\($0.longitude)" }.joined(separator: ";")
        if coordinator.lastWaypointsSignature != waypointsSig {
            coordinator.lastWaypointsSignature = waypointsSig
            let existing = mapView.annotations.filter { $0 is WaypointAnnotation }
            mapView.removeAnnotations(existing)

            let annotations = waypoints.enumerated().map { index, coord in
                WaypointAnnotation(index: index, total: waypoints.count, coordinate: coord)
            }
            mapView.addAnnotations(annotations)
        }
    }

    private var polylineSignature: String {
        "\(polylineCoordinates.count)-\(polylineCoordinates.first?.latitude ?? 0)-\(polylineCoordinates.last?.longitude ?? 0)"
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        let initialCenter: CLLocationCoordinate2D?
        var onAddWaypoint: (CLLocationCoordinate2D) -> Void

        var didSetInitialRegion = false
        var lastMapStyle: ExploreMapStyle?
        var lastHeatmapMode: ExploreHeatmapMode?
        var lastTrailsLayer: WaymarkedTrailsLayer?
        var lastPolylineSignature: String?
        var lastWaypointsSignature: String?
        var activePalette: HeatmapPalette = .emerald

        var baseTileOverlay: CustomURLTileOverlay?
        var areaHeatmapOverlay: AreaHeatmapOverlay?
        var trailsTileOverlay: CustomURLTileOverlay?
        var heatmapOverlay: MovementHeatmapOverlay?
        fileprivate var casingOverlay: BuilderRouteCasingPolyline?
        fileprivate var routeOverlay: BuilderRoutePolyline?

        init(initialCenter: CLLocationCoordinate2D?, onAddWaypoint: @escaping (CLLocationCoordinate2D) -> Void) {
            self.initialCenter = initialCenter
            self.onAddWaypoint = onAddWaypoint
        }

        func rebuildOverlays(
            on mapView: MKMapView,
            mapStyle: ExploreMapStyle,
            heatmapMode: ExploreHeatmapMode,
            trailsLayer: WaymarkedTrailsLayer,
            heatmapTracks: [[CLLocationCoordinate2D]],
            polylineCoordinates: [CLLocationCoordinate2D]
        ) {
            mapView.removeOverlays(mapView.overlays)
            baseTileOverlay = nil
            areaHeatmapOverlay = nil
            trailsTileOverlay = nil
            heatmapOverlay = nil
            casingOverlay = nil
            routeOverlay = nil

            let overlayLevel: MKOverlayLevel = mapStyle.usesCustomBaseTiles ? .aboveLabels : .aboveRoads

            if let base = mapStyle.makeBaseTileOverlay() {
                baseTileOverlay = base
                mapView.addOverlay(base, level: .aboveLabels)
            }

            if heatmapMode.showsArea {
                let area = AreaHeatmapOverlay()
                areaHeatmapOverlay = area
                mapView.addOverlay(area, level: overlayLevel)
            }

            if let template = trailsLayer.urlTemplate {
                let trails = CustomURLTileOverlay(
                    urlTemplate: template,
                    canReplaceMapContent: false,
                    minimumZ: 8,
                    maximumZ: 16
                )
                trailsTileOverlay = trails
                mapView.addOverlay(trails, level: overlayLevel)
            }

            if heatmapMode.showsPersonal, !heatmapTracks.isEmpty {
                let overlay = MovementHeatmapOverlay(coordinateTracks: heatmapTracks)
                heatmapOverlay = overlay
                mapView.addOverlay(overlay, level: overlayLevel)
            }

            updateRoutePolyline(on: mapView, polylineCoordinates: polylineCoordinates)
        }

        func updateRoutePolyline(on mapView: MKMapView, polylineCoordinates: [CLLocationCoordinate2D]) {
            if let oldCasing = casingOverlay {
                mapView.removeOverlay(oldCasing)
                casingOverlay = nil
            }
            if let oldPolyline = routeOverlay {
                mapView.removeOverlay(oldPolyline)
                routeOverlay = nil
            }
            if polylineCoordinates.count > 1 {
                let casing = unsafe BuilderRouteCasingPolyline(coordinates: polylineCoordinates, count: polylineCoordinates.count)
                let route = unsafe BuilderRoutePolyline(coordinates: polylineCoordinates, count: polylineCoordinates.count)
                casingOverlay = casing
                routeOverlay = route
                mapView.addOverlay(casing, level: .aboveLabels)
                mapView.addOverlay(route, level: .aboveLabels)
            }
        }

        @objc func handleMapTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let mapView = recognizer.view as? MKMapView else { return }
            let point = recognizer.location(in: mapView)
            let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
            onAddWaypoint(coordinate)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let area = overlay as? AreaHeatmapOverlay {
                return AreaHeatmapOverlayRenderer(overlay: area, palette: activePalette, alpha: 0.8)
            }
            if let tileOverlay = overlay as? CustomURLTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tileOverlay)
            }
            if let heatmap = overlay as? MovementHeatmapOverlay {
                return MovementHeatmapOverlayRenderer(overlay: heatmap, palette: activePalette, alpha: 0.85)
            }
            if let casing = overlay as? BuilderRouteCasingPolyline {
                let renderer = MKPolylineRenderer(polyline: casing)
                renderer.strokeColor = UIColor.black.withAlphaComponent(0.45)
                renderer.lineWidth = 9
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            if let route = overlay as? BuilderRoutePolyline {
                let renderer = MKPolylineRenderer(polyline: route)
                renderer.strokeColor = activePalette.uiAccentColor
                renderer.lineWidth = 5.5
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let waypoint = annotation as? WaypointAnnotation else { return nil }
            let identifier = "WaypointPin"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: waypoint, reuseIdentifier: identifier)
            view.annotation = waypoint
            view.canShowCallout = false
            view.displayPriority = .required
            if waypoint.index == 0 {
                view.markerTintColor = .systemGreen
                view.glyphImage = UIImage(systemName: "play.fill")
                view.glyphText = nil
            } else if waypoint.index == waypoint.total - 1 {
                view.markerTintColor = .systemRed
                view.glyphImage = UIImage(systemName: "flag.checkered")
                view.glyphText = nil
            } else {
                view.markerTintColor = activePalette.uiAccentColor
                view.glyphImage = nil
                view.glyphText = "\(waypoint.index + 1)"
            }
            return view
        }

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            if !didSetInitialRegion, let coord = userLocation.location?.coordinate {
                didSetInitialRegion = true
                let region = MKCoordinateRegion(center: coord, latitudinalMeters: 2500, longitudinalMeters: 2500)
                mapView.setRegion(region, animated: false)
            }
        }
    }
}

private final class BuilderRouteCasingPolyline: MKPolyline {}
private final class BuilderRoutePolyline: MKPolyline {}

private final class WaypointAnnotation: NSObject, MKAnnotation {
    let index: Int
    let total: Int
    let coordinate: CLLocationCoordinate2D

    init(index: Int, total: Int, coordinate: CLLocationCoordinate2D) {
        self.index = index
        self.total = total
        self.coordinate = coordinate
        super.init()
    }
}
