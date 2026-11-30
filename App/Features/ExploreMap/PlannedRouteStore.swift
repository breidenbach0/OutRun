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

import Foundation
import OSLog
import OutRunCore

@Observable
@MainActor
final class PlannedRouteStore {

    private static let logger = Logger(category: "PlannedRouteStore")

    private(set) var routes: [PlannedRoute] = []
    var activeGuidedRoute: PlannedRoute?

    private let storageURL: URL

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = appSupport
                .appendingPathComponent("OutRun", isDirectory: true)
                .appendingPathComponent("planned_routes.json", isDirectory: false)
        }
        load()
    }

    func add(_ route: PlannedRoute) {
        routes.insert(route, at: 0)
        save()
    }

    func delete(id: UUID) {
        routes.removeAll { $0.id == id }
        if activeGuidedRoute?.id == id {
            activeGuidedRoute = nil
        }
        save()
    }

    func setGuidedRoute(_ item: NearbyRouteItem) {
        switch item.source {
        case .planned(let planned):
            activeGuidedRoute = planned
        case .workout(let workoutID):
            activeGuidedRoute = PlannedRoute(
                id: workoutID,
                name: item.title,
                workoutType: item.workoutType,
                waypoints: item.storedCoordinates.first.map { [$0] } ?? [],
                polylineCoordinates: item.storedCoordinates,
                distance: item.distance,
                createdAt: item.date
            )
        }
    }

    func clearGuidedRoute() {
        activeGuidedRoute = nil
    }

    func clearAll() {
        routes = []
        activeGuidedRoute = nil
        if FileManager.default.fileExists(atPath: storageURL.path) {
            do {
                try FileManager.default.removeItem(at: storageURL)
            } catch {
                Self.logger.error("Failed to remove planned routes file: \(error.localizedDescription)")
            }
        }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            routes = try decoder.decode([PlannedRoute].self, from: data)
        } catch {
            Self.logger.error("Failed to load planned routes: \(error.localizedDescription)")
        }
    }

    private func save() {
        do {
            let directory = storageURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(routes)
            try data.write(to: storageURL, options: [.atomic])
        } catch {
            Self.logger.error("Failed to save planned routes: \(error.localizedDescription)")
        }
    }
}
