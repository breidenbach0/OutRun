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
    let showHeatmap: Bool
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
        context.coordinator.onAddWaypoint = onAddWaypoint

        if context.coordinator.lastMapStyle != mapStyle {
            context.coordinator.lastMapStyle = mapStyle
            mapView.preferredConfiguration = mapStyle.mapConfiguration
        }

        if context.coordinator.lastShowHeatmap != showHeatmap {
            context.coordinator.lastShowHeatmap = showHeatmap
            if let existingArea = context.coordinator.areaHeatmapOverlay {
                mapView.removeOverlay(existingArea)
                context.coordinator.areaHeatmapOverlay = nil
            }
            if let existingHeatmap = context.coordinator.heatmapOverlay {
                mapView.removeOverlay(existingHeatmap)
                context.coordinator.heatmapOverlay = nil
            }
            if showHeatmap {
                let areaOverlay = AreaHeatmapTileOverlay()
                context.coordinator.areaHeatmapOverlay = areaOverlay
                mapView.addOverlay(areaOverlay, level: .aboveRoads)

                if !heatmapTracks.isEmpty {
                    let overlay = MovementHeatmapOverlay(coordinateTracks: heatmapTracks)
                    context.coordinator.heatmapOverlay = overlay
                    mapView.addOverlay(overlay, level: .aboveRoads)
                }
            }
        }

        let polylineSig = "\(polylineCoordinates.count)-\(polylineCoordinates.first?.latitude ?? 0)-\(polylineCoordinates.last?.longitude ?? 0)"
        if context.coordinator.lastPolylineSignature != polylineSig {
            context.coordinator.lastPolylineSignature = polylineSig
            if let oldCasing = context.coordinator.casingOverlay {
                mapView.removeOverlay(oldCasing)
                context.coordinator.casingOverlay = nil
            }
            if let oldPolyline = context.coordinator.routeOverlay {
                mapView.removeOverlay(oldPolyline)
                context.coordinator.routeOverlay = nil
            }
            if polylineCoordinates.count > 1 {
                let casing = unsafe BuilderRouteCasingPolyline(coordinates: polylineCoordinates, count: polylineCoordinates.count)
                let route = unsafe BuilderRoutePolyline(coordinates: polylineCoordinates, count: polylineCoordinates.count)
                context.coordinator.casingOverlay = casing
                context.coordinator.routeOverlay = route
                mapView.addOverlay(casing, level: .aboveLabels)
                mapView.addOverlay(route, level: .aboveLabels)
            }
        }

        let waypointsSig = waypoints.map { "\($0.latitude),\($0.longitude)" }.joined(separator: ";")
        if context.coordinator.lastWaypointsSignature != waypointsSig {
            context.coordinator.lastWaypointsSignature = waypointsSig
            let existing = mapView.annotations.filter { $0 is WaypointAnnotation }
            mapView.removeAnnotations(existing)

            let annotations = waypoints.enumerated().map { index, coord in
                WaypointAnnotation(index: index, total: waypoints.count, coordinate: coord)
            }
            mapView.addAnnotations(annotations)
        }
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        let initialCenter: CLLocationCoordinate2D?
        var onAddWaypoint: (CLLocationCoordinate2D) -> Void

        var didSetInitialRegion = false
        var lastMapStyle: ExploreMapStyle?
        var lastShowHeatmap: Bool?
        var lastPolylineSignature: String?
        var lastWaypointsSignature: String?

        var areaHeatmapOverlay: AreaHeatmapTileOverlay?
        var heatmapOverlay: MovementHeatmapOverlay?
        fileprivate var casingOverlay: BuilderRouteCasingPolyline?
        fileprivate var routeOverlay: BuilderRoutePolyline?

        init(initialCenter: CLLocationCoordinate2D?, onAddWaypoint: @escaping (CLLocationCoordinate2D) -> Void) {
            self.initialCenter = initialCenter
            self.onAddWaypoint = onAddWaypoint
        }

        @objc func handleMapTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let mapView = recognizer.view as? MKMapView else { return }
            let point = recognizer.location(in: mapView)
            let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
            onAddWaypoint(coordinate)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tileOverlay = overlay as? AreaHeatmapTileOverlay {
                let renderer = MKTileOverlayRenderer(tileOverlay: tileOverlay)
                renderer.alpha = 0.85
                return renderer
            }
            if let heatmap = overlay as? MovementHeatmapOverlay {
                return MovementHeatmapOverlayRenderer(overlay: heatmap)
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
                renderer.strokeColor = UIColor(Color.accentColor)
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
                view.markerTintColor = UIColor(Color.accentColor)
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
