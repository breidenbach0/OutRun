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
import GPXKit
import OutRunCore

struct ExportedRouteFile: Identifiable {
    let id = UUID()
    let url: URL
}

enum RouteTransferError: LocalizedError {
    case invalidFile
    case noCoordinates

    var errorDescription: String? {
        switch self {
        case .invalidFile: .init(localized: "map_route_transfer_invalid_file")
        case .noCoordinates: .init(localized: "map_route_transfer_no_coordinates")
        }
    }
}

enum RouteTransferService {

    private static let isoDateFormatStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    private static var temporaryExportDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("PaceTrackRouteExports", isDirectory: true)
    }

    /// Removes exported route files once they have been shared (or the share sheet was dismissed).
    static func removeTemporaryExports() {
        try? FileManager.default.removeItem(at: temporaryExportDirectory)
    }

    static func exportFile(for item: NearbyRouteItem, format: BackupType) throws -> ExportedRouteFile {
        let directory = temporaryExportDirectory
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let fileName = sanitizedFileName(item.title) + "." + format.fileExtension
        let destination = directory.appendingPathComponent(fileName, isDirectory: false)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }

        let data: Data
        switch format {
        case .gpx:
            let track = makeGPXTrack(from: item)
            let xml = GPXExporter(track: track, creatorName: "PaceTrack").xmlString
            guard let encoded = xml.data(using: .utf8) else {
                throw RouteTransferError.invalidFile
            }
            data = encoded
        case .model, .legacy:
            let route = makePlannedRoute(from: item)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            data = try encoder.encode(route)
        }

        try data.write(to: destination, options: [.atomic])
        return ExportedRouteFile(url: destination)
    }

    static func importRoutes(from urls: [URL]) throws -> [PlannedRoute] {
        var imported: [PlannedRoute] = []
        for url in urls {
            let needsStop = url.startAccessingSecurityScopedResource()
            defer {
                if needsStop {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            let data = try Data(contentsOf: url)
            let fallbackName = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension.lowercased()

            if ext == "gpx" {
                imported.append(try parseGPXRoute(data: data, fallbackName: fallbackName))
            } else if ext == "json" {
                imported.append(contentsOf: try parseJSONRoutes(data: data, fallbackName: fallbackName))
            } else if let gpx = try? parseGPXRoute(data: data, fallbackName: fallbackName) {
                imported.append(gpx)
            } else {
                imported.append(contentsOf: try parseJSONRoutes(data: data, fallbackName: fallbackName))
            }
        }
        return imported
    }

    // MARK: - Helpers

    private static func makePlannedRoute(from item: NearbyRouteItem) -> PlannedRoute {
        switch item.source {
        case .planned(let planned):
            return planned
        case .workout(let id):
            let waypoints = [item.storedCoordinates.first, item.storedCoordinates.last]
                .compactMap { $0 }
            return PlannedRoute(
                id: id,
                name: item.title,
                workoutType: item.workoutType,
                waypoints: waypoints,
                polylineCoordinates: item.storedCoordinates,
                distance: item.distance,
                createdAt: item.date
            )
        }
    }

    private static func makeGPXTrack(from item: NearbyRouteItem) -> GPXTrack {
        let baseDate = item.date
        let trackPoints = item.storedCoordinates.enumerated().map { index, coord in
            TrackPoint(
                coordinate: Coordinate(latitude: coord.latitude, longitude: coord.longitude, elevation: 0),
                date: baseDate.addingTimeInterval(TimeInterval(index))
            )
        }
        return GPXTrack(
            date: item.date,
            title: item.title.xmlEscaped,
            trackPoints: trackPoints,
            type: item.workoutType.gpxTypeIdentifier
        )
    }

    private static func parseGPXRoute(data: Data, fallbackName: String) throws -> PlannedRoute {
        guard let xmlString = String(data: data, encoding: .utf8),
              case .success(let track) = GPXFileParser(xmlString: xmlString).parse()
        else {
            throw RouteTransferError.invalidFile
        }

        let rawCoordinates: [PlannedRoute.Coordinate] = if !track.trackPoints.isEmpty {
            track.trackPoints.map { PlannedRoute.Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
        } else if let waypoints = track.waypoints, !waypoints.isEmpty {
            waypoints.map { PlannedRoute.Coordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        } else {
            []
        }

        guard rawCoordinates.count >= 2 else {
            throw RouteTransferError.noCoordinates
        }

        let trimmedTitle = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedTitle.isEmpty ? cleanFallbackName(fallbackName) : trimmedTitle
        let workoutType = WorkoutType(gpxTypeIdentifier: track.type)
        let distance = totalDistance(of: rawCoordinates)
        let endpoints = [rawCoordinates.first, rawCoordinates.last].compactMap { $0 }

        return PlannedRoute(
            id: UUID(),
            name: title,
            workoutType: workoutType,
            waypoints: endpoints,
            polylineCoordinates: rawCoordinates,
            distance: distance,
            createdAt: track.date ?? .now,
            notes: track.description
        )
    }

    private static func parseJSONRoutes(data: Data, fallbackName: String) throws -> [PlannedRoute] {
        for decoder in makeDecoders() {
            if let route = try? decoder.decode(PlannedRoute.self, from: data),
               route.coordinates.count >= 2 {
                return [withFreshID(route)]
            }
            if let routes = try? decoder.decode([PlannedRoute].self, from: data) {
                let valid = routes.filter { $0.coordinates.count >= 2 }.map(withFreshID)
                if !valid.isEmpty {
                    return valid
                }
            }
            if let workout = try? decoder.decode(RawWorkout.self, from: data) {
                let sortedCoords = workout.route
                    .sorted { $0.timestamp < $1.timestamp }
                    .map { PlannedRoute.Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
                guard sortedCoords.count >= 2 else {
                    throw RouteTransferError.noCoordinates
                }
                let trimmed = workout.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let title = trimmed.isEmpty ? cleanFallbackName(fallbackName) : trimmed
                let endpoints = [sortedCoords.first, sortedCoords.last].compactMap { $0 }
                return [
                    PlannedRoute(
                        id: UUID(),
                        name: title,
                        workoutType: workout.type,
                        waypoints: endpoints,
                        polylineCoordinates: sortedCoords,
                        distance: workout.distance > 0 ? workout.distance : totalDistance(of: sortedCoords),
                        createdAt: workout.startDate,
                        notes: workout.comment
                    )
                ]
            }
        }
        throw RouteTransferError.invalidFile
    }

    private static func withFreshID(_ route: PlannedRoute) -> PlannedRoute {
        PlannedRoute(
            id: UUID(),
            name: route.name,
            workoutType: route.workoutType,
            waypoints: route.waypoints.isEmpty
                ? [route.polylineCoordinates.first, route.polylineCoordinates.last].compactMap { $0 }
                : route.waypoints,
            polylineCoordinates: route.polylineCoordinates,
            distance: route.distance > 0 ? route.distance : totalDistance(of: route.polylineCoordinates),
            createdAt: route.createdAt,
            notes: route.notes
        )
    }

    private static func makeDecoders() -> [JSONDecoder] {
        let iso = JSONDecoder()
        iso.dateDecodingStrategy = .iso8601

        let fractional = JSONDecoder()
        fractional.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = try? Date(string, strategy: isoDateFormatStyle) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date format.")
            }
            return date
        }
        return [iso, fractional]
    }

    private static func totalDistance(of coordinates: [PlannedRoute.Coordinate]) -> Double {
        guard coordinates.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<coordinates.count {
            let prev = CLLocation(latitude: coordinates[index - 1].latitude, longitude: coordinates[index - 1].longitude)
            let curr = CLLocation(latitude: coordinates[index].latitude, longitude: coordinates[index].longitude)
            total += prev.distance(from: curr)
        }
        return total
    }

    private static func cleanFallbackName(_ name: String) -> String {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Imported Route" : cleaned
    }

    private static func sanitizedFileName(_ title: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = title
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "route" : cleaned
    }
}
