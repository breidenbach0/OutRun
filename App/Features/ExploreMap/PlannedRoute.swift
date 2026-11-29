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
import Foundation
import OutRunCore

struct PlannedRoute: Identifiable, Codable, Hashable, Sendable {

    struct Coordinate: Codable, Hashable, Sendable {
        var latitude: Double
        var longitude: Double

        var clCoordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }

        init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }

        init(_ coordinate: CLLocationCoordinate2D) {
            self.latitude = coordinate.latitude
            self.longitude = coordinate.longitude
        }
    }

    let id: UUID
    var name: String
    var workoutType: WorkoutType
    var waypoints: [Coordinate]
    var polylineCoordinates: [Coordinate]
    var distance: Double
    var createdAt: Date
    var notes: String?

    var startCoordinate: CLLocationCoordinate2D? {
        (polylineCoordinates.first ?? waypoints.first)?.clCoordinate
    }

    var coordinates: [CLLocationCoordinate2D] {
        let source = polylineCoordinates.isEmpty ? waypoints : polylineCoordinates
        return source.map(\.clCoordinate)
    }

    init(
        id: UUID = UUID(),
        name: String,
        workoutType: WorkoutType,
        waypoints: [Coordinate],
        polylineCoordinates: [Coordinate],
        distance: Double,
        createdAt: Date = .now,
        notes: String? = nil
    ) {
        self.id = id
        self.name = name
        self.workoutType = workoutType
        self.waypoints = waypoints
        self.polylineCoordinates = polylineCoordinates
        self.distance = distance
        self.createdAt = createdAt
        self.notes = notes
    }
}

struct NearbyRouteItem: Identifiable, Hashable, Sendable {

    enum Source: Hashable, Sendable {
        case planned(PlannedRoute)
        case workout(Workout.ID)
    }

    let id: String
    let source: Source
    let title: String
    let workoutType: WorkoutType
    let distance: Double
    var distanceFromReference: CLLocationDistance?
    let storedCoordinates: [PlannedRoute.Coordinate]
    let date: Date

    var coordinates: [CLLocationCoordinate2D] {
        storedCoordinates.map(\.clCoordinate)
    }

    var startCoordinate: CLLocationCoordinate2D {
        storedCoordinates.first?.clCoordinate ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
    }

    var isPlanned: Bool {
        if case .planned = source { return true }
        return false
    }

    init(
        id: String,
        source: Source,
        title: String,
        workoutType: WorkoutType,
        distance: Double,
        distanceFromReference: CLLocationDistance? = nil,
        coordinates: [PlannedRoute.Coordinate],
        date: Date
    ) {
        self.id = id
        self.source = source
        self.title = title
        self.workoutType = workoutType
        self.distance = distance
        self.distanceFromReference = distanceFromReference
        self.storedCoordinates = coordinates
        self.date = date
    }

    func withDistance(from reference: CLLocationCoordinate2D?) -> NearbyRouteItem {
        guard let reference, let first = storedCoordinates.first else { return self }
        let refLocation = CLLocation(latitude: reference.latitude, longitude: reference.longitude)
        let startLocation = CLLocation(latitude: first.latitude, longitude: first.longitude)
        var copy = self
        copy.distanceFromReference = refLocation.distance(from: startLocation)
        return copy
    }

    static func == (lhs: NearbyRouteItem, rhs: NearbyRouteItem) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.workoutType == rhs.workoutType
            && lhs.distance == rhs.distance
            && lhs.distanceFromReference == rhs.distanceFromReference
            && lhs.date == rhs.date
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
        hasher.combine(workoutType)
        hasher.combine(distance)
        hasher.combine(distanceFromReference)
        hasher.combine(date)
    }
}
