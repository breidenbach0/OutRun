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

struct RecordingMapView: UIViewRepresentable {

    @Binding var keepUserCentered: Bool
    let route: [CLLocationCoordinate2D]
    let guidedRoute: [CLLocationCoordinate2D]
    let mapStyle: ExploreMapStyle
    var accentColor: UIColor = HeatmapPalette.emerald.uiAccentColor

    func makeCoordinator() -> Coordinator {
        Coordinator(keepUserCentered: $keepUserCentered, accentColor: accentColor)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsScale = true
        mapView.preferredConfiguration = mapStyle.mapConfiguration
        mapView.userTrackingMode = keepUserCentered ? .follow : .none
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.keepUserCentered = $keepUserCentered
        let colorChanged = coordinator.accentColor != accentColor
        coordinator.accentColor = accentColor

        let styleChanged = coordinator.lastMapStyle != mapStyle
        if styleChanged || colorChanged {
            coordinator.lastMapStyle = mapStyle
            mapView.preferredConfiguration = mapStyle.mapConfiguration
            coordinator.rebuildOverlays(on: mapView, mapStyle: mapStyle, guidedRoute: guidedRoute, route: route)
            coordinator.lastGuidedSignature = coordinateSignature(guidedRoute)
            coordinator.lastRouteSignature = coordinateSignature(route)
        } else {
            let guidedSig = coordinateSignature(guidedRoute)
            if coordinator.lastGuidedSignature != guidedSig {
                coordinator.lastGuidedSignature = guidedSig
                coordinator.updateGuidedPolyline(on: mapView, coordinates: guidedRoute)
            }

            let routeSig = coordinateSignature(route)
            if coordinator.lastRouteSignature != routeSig {
                coordinator.lastRouteSignature = routeSig
                coordinator.updateLiveRoutePolyline(on: mapView, coordinates: route)
            }
        }

        if keepUserCentered, mapView.userTrackingMode != .follow {
            coordinator.requestAuthorizationIfNeeded()
            coordinator.isProgrammaticTrackingChange = true
            mapView.setUserTrackingMode(.follow, animated: true)
            coordinator.isProgrammaticTrackingChange = false
        }
    }

    private func coordinateSignature(_ coordinates: [CLLocationCoordinate2D]) -> String {
        guard let first = coordinates.first, let last = coordinates.last else { return "0" }
        return "\(coordinates.count)-\(first.latitude),\(first.longitude)-\(last.latitude),\(last.longitude)"
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var keepUserCentered: Binding<Bool>
        var accentColor: UIColor
        var lastMapStyle: ExploreMapStyle?
        var lastGuidedSignature: String?
        var lastRouteSignature: String?
        var isProgrammaticTrackingChange = false
        private let locationManager = CLLocationManager()

        func requestAuthorizationIfNeeded() {
            if locationManager.authorizationStatus == .notDetermined {
                locationManager.requestWhenInUseAuthorization()
            }
        }

        var baseTileOverlay: CustomURLTileOverlay?
        fileprivate var guidedPolyline: GuidedRoutePolyline?
        fileprivate var liveRoutePolyline: LiveRecordingPolyline?

        init(keepUserCentered: Binding<Bool>, accentColor: UIColor) {
            self.keepUserCentered = keepUserCentered
            self.accentColor = accentColor
        }

        func rebuildOverlays(
            on mapView: MKMapView,
            mapStyle: ExploreMapStyle,
            guidedRoute: [CLLocationCoordinate2D],
            route: [CLLocationCoordinate2D]
        ) {
            mapView.removeOverlays(mapView.overlays)
            baseTileOverlay = nil
            guidedPolyline = nil
            liveRoutePolyline = nil

            if let base = mapStyle.makeBaseTileOverlay() {
                baseTileOverlay = base
                mapView.addOverlay(base, level: .aboveLabels)
            }
            updateGuidedPolyline(on: mapView, coordinates: guidedRoute)
            updateLiveRoutePolyline(on: mapView, coordinates: route)
        }

        func updateGuidedPolyline(on mapView: MKMapView, coordinates: [CLLocationCoordinate2D]) {
            if let existing = guidedPolyline {
                mapView.removeOverlay(existing)
                guidedPolyline = nil
            }
            let display = (lastMapStyle?.usesCustomBaseTiles == true)
                ? coordinates
                : CoordinateConverter.displayCoordinates(for: coordinates)
            if display.count > 1 {
                let polyline = unsafe GuidedRoutePolyline(coordinates: display, count: display.count)
                guidedPolyline = polyline
                mapView.addOverlay(polyline, level: .aboveLabels)
            }
        }

        func updateLiveRoutePolyline(on mapView: MKMapView, coordinates: [CLLocationCoordinate2D]) {
            if let existing = liveRoutePolyline {
                mapView.removeOverlay(existing)
                liveRoutePolyline = nil
            }
            let display = (lastMapStyle?.usesCustomBaseTiles == true)
                ? coordinates
                : CoordinateConverter.displayCoordinates(for: coordinates)
            if display.count > 1 {
                let polyline = unsafe LiveRecordingPolyline(coordinates: display, count: display.count)
                liveRoutePolyline = polyline
                mapView.addOverlay(polyline, level: .aboveLabels)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tileOverlay = overlay as? CustomURLTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tileOverlay)
            }
            if let guided = overlay as? GuidedRoutePolyline {
                let renderer = MKPolylineRenderer(polyline: guided)
                renderer.strokeColor = UIColor.systemBlue.withAlphaComponent(0.65)
                renderer.lineWidth = 5
                renderer.lineCap = .round
                renderer.lineJoin = .round
                renderer.lineDashPattern = [8, 6]
                return renderer
            }
            if let live = overlay as? LiveRecordingPolyline {
                let renderer = MKPolylineRenderer(polyline: live)
                renderer.strokeColor = accentColor
                renderer.lineWidth = 6
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            guard !isProgrammaticTrackingChange else { return }
            if mode == .none, keepUserCentered.wrappedValue {
                Task { @MainActor in
                    keepUserCentered.wrappedValue = false
                }
            }
        }
    }
}

private final class GuidedRoutePolyline: MKPolyline {}
private final class LiveRecordingPolyline: MKPolyline {}
