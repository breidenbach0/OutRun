//
// OutRun
// Copyright (C) 2026 agnoss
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
import GPXKit
@testable import OutRun
@testable import OutRunCore
import Testing
import ZIPFoundation

@Suite("Regression Tests")
struct RegressionTests {

    // MARK: Heart rate chart

    @Test("Heart rate chart axis padding does not overflow for extreme values")
    func heartRateChartPaddingIsClamped() {
        #expect(HeartRateChart.paddedValueRange(min: 0, max: 0) == 0...19)
        #expect(HeartRateChart.paddedValueRange(min: 5, max: 9) == 0...19)
        #expect(HeartRateChart.paddedValueRange(min: 120, max: 165) == 110...179)
        #expect(HeartRateChart.paddedValueRange(min: 123, max: 239) == 110...249)
        #expect(HeartRateChart.paddedValueRange(min: 200, max: 240) == 190...255)
        #expect(HeartRateChart.paddedValueRange(min: 255, max: 255) == 240...255)
    }

    // MARK: Bluetooth heart rate parsing

    @MainActor
    @Test("Heart rate measurements are parsed in 8 and 16 bit format")
    func heartRateParsing() {
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x00, 72])) == 72)
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x01, 0x8C, 0x00])) == 140)
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x01, 0x2C, 0x01])) == 255)
        // contact supported and detected
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x06, 90])) == 90)
        // parsing must respect the start index of sliced data
        let sliced = Data([0xFF, 0x00, 61]).dropFirst()
        #expect(BluetoothSensorManager.parseHeartRate(from: sliced) == 61)
    }

    @MainActor
    @Test("Heart rate measurements without skin contact or with 0 bpm are rejected")
    func heartRateParsingRejectsInvalidReadings() {
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x00, 0])) == nil)
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x01, 0x00, 0x00])) == nil)
        // contact supported but not detected
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x04, 85])) == nil)
        // malformed packets
        #expect(BluetoothSensorManager.parseHeartRate(from: Data()) == nil)
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x00])) == nil)
        #expect(BluetoothSensorManager.parseHeartRate(from: Data([0x01, 0x50])) == nil)
    }

    // MARK: Backup restore

    private static func gpx(withTimestamps: Bool) -> Data {
        let time1 = withTimestamps ? "<time>2025-05-01T10:00:00Z</time>" : ""
        let time2 = withTimestamps ? "<time>2025-05-01T10:05:00Z</time>" : ""
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="RegressionTests" xmlns="http://www.topografix.com/GPX/1/1">
          <trk>
            <name>Route</name>
            <trkseg>
              <trkpt lat="53.5500" lon="9.9900"><ele>10</ele>\(time1)</trkpt>
              <trkpt lat="53.5600" lon="10.0000"><ele>12</ele>\(time2)</trkpt>
            </trkseg>
          </trk>
        </gpx>
        """.utf8)
    }

    @Test("GPX files with timestamps are restored as finished workouts")
    func gpxWithTimestampsIsRestored() throws {
        let workouts = try BackupService.decodeBackup(Self.gpx(withTimestamps: true), of: .gpx)
        #expect(workouts.count == 1)
        #expect(workouts.first?.endDate != nil)
    }

    @Test("GPX files without timestamps are not restored as unfinished workouts")
    func gpxWithoutTimestampsIsRejected() {
        #expect(throws: BackupServiceError.self) {
            try BackupService.decodeBackup(Self.gpx(withTimestamps: false), of: .gpx)
        }
    }

    // MARK: Endurain server URL

    @Test(
        "Endurain accepts https and plain http only on the local network",
        arguments: [
            ("https://endurain.example.com", true),
            ("https://203.0.113.7:8443", true),
            ("http://192.168.1.20:8080", true),
            ("http://10.0.0.5", true),
            ("http://172.20.1.1", true),
            ("http://100.101.102.103", true),
            ("http://127.0.0.1:8080", true),
            ("http://localhost:8080", true),
            ("http://nas.local", true),
            ("http://nas", true),
            ("http://[::1]:8080", true),
            ("http://[fd12:3456::1]", true),
            ("http://[fe80::1]", true),
            ("http://endurain.example.com", false),
            ("http://203.0.113.7:8080", false),
            ("http://172.32.0.1", false),
            ("http://[2001:db8::1]", false),
            ("http://134744072", false),
            ("http://0x08080808", false),
        ] as [(String, Bool)]
    )
    func endurainServerURLValidation(input: (String, Bool)) {
        let validation = EndurainSyncService.validateServerURL(input.0)
        if input.1 {
            guard case .valid(let url) = validation else {
                Issue.record("\(input.0) should be accepted, got \(validation)")
                return
            }
            #expect(url.path.hasSuffix("/api/v1"))
        } else {
            #expect(validation == .insecure, "\(input.0) should be rejected as insecure")
        }
    }

    @Test("Invalid Endurain server URLs are rejected and credentials in the URL are dropped")
    func endurainServerURLNormalization() throws {
        #expect(EndurainSyncService.validateServerURL("") == .invalid)
        #expect(EndurainSyncService.validateServerURL("ftp://endurain.example.com") == .invalid)
        #expect(EndurainSyncService.validateServerURL("endurain.example.com") == .invalid)
        let url = try #require(EndurainSyncService.normalizedAPIRoot(from: "https://user:secret@endurain.example.com/?a=1#b"))
        #expect(url.absoluteString == "https://endurain.example.com/api/v1")
    }

    @Test("Endurain requests only follow redirects that stay on the same server")
    func endurainRedirectPolicy() {
        let original = URL(string: "https://endurain.example.com/api/v1/users/me")
        #expect(EndurainSyncService.isAllowedRedirect(from: original, to: URL(string: "https://endurain.example.com/api/v1/me")))
        #expect(EndurainSyncService.isAllowedRedirect(from: original, to: URL(string: "https://ENDURAIN.example.com:443/x")))
        #expect(!EndurainSyncService.isAllowedRedirect(from: original, to: URL(string: "http://endurain.example.com/api/v1/me")))
        #expect(!EndurainSyncService.isAllowedRedirect(from: original, to: URL(string: "https://attacker.example.net/collect")))
        #expect(!EndurainSyncService.isAllowedRedirect(from: original, to: URL(string: "https://endurain.example.com:8443/x")))
        #expect(EndurainSyncService.isAllowedRedirect(
            from: URL(string: "http://192.168.1.20/api/v1/login"),
            to: URL(string: "https://192.168.1.20/api/v1/login")
        ))
        #expect(!EndurainSyncService.isAllowedRedirect(from: original, to: nil))
    }

    @Test("Only links to the configured Endurain server are opened")
    func endurainTrustedActivityURL() {
        let server = "https://endurain.example.com"
        #expect(EndurainSyncService.trustedActivityURL(from: "https://endurain.example.com/activity/42", serverURL: server) != nil)
        #expect(EndurainSyncService.trustedActivityURL(from: "https://phishing.example.net/activity/42", serverURL: server) == nil)
        #expect(EndurainSyncService.trustedActivityURL(from: "http://endurain.example.com/activity/42", serverURL: server) == nil)
        #expect(EndurainSyncService.trustedActivityURL(from: "tel:+491234567", serverURL: server) == nil)
        #expect(EndurainSyncService.trustedActivityURL(from: "pacetrack://start", serverURL: server) == nil)
        #expect(EndurainSyncService.trustedActivityURL(from: "https://endurain.example.com/activity/42", serverURL: "") == nil)
        #expect(EndurainSyncService.trustedActivityURL(from: nil, serverURL: server) == nil)
    }

    // MARK: GPX export

    @Test("Text written into GPX files is XML escaped")
    func xmlEscaping() {
        #expect("Run & Bike <5k> \"fast\" 'n' easy".xmlEscaped == "Run &amp; Bike &lt;5k&gt; &quot;fast&quot; &apos;n&apos; easy")
        #expect("Morning Run".xmlEscaped == "Morning Run")
    }

    @Test("Workouts with special characters in their name survive a GPX round trip")
    func gpxRoundTripWithSpecialCharacters() throws {
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        let route = (0..<3).map { index in
            RawWorkoutRouteDataSample(
                timestamp: start.addingTimeInterval(Double(index) * 10),
                latitude: 53.55 + Double(index) * 0.0005,
                longitude: 9.99,
                altitude: 10,
                horizontalAccuracy: 5,
                verticalAccuracy: 5,
                speed: 3
            )
        }
        let workout = RawWorkout(
            id: UUID(),
            type: .running,
            distance: 110,
            startDate: start,
            endDate: start.addingTimeInterval(20),
            energy: nil,
            repetitions: nil,
            isRace: false,
            name: "Run & Bike <5k>",
            comment: "</desc></trk><wpt lat=\"0\" lon=\"0\"/>",
            creationDate: start,
            lastEditDate: start,
            source: .native,
            route: route
        )
        let xml = GPXExporter(track: GPXTrack(from: workout), creatorName: "PaceTrack").xmlString
        // The exported document must be well-formed and the comment must stay text instead of closing the track.
        #expect(!xml.contains("<wpt"))
        let restored = try #require(try BackupService.decodeBackup(Data(xml.utf8), of: .gpx).first)
        #expect(restored.route.count == route.count)
        // GPXKit's parser trims every text chunk reported by `XMLParser`, which splits text at entity references, so
        // whitespace next to escaped characters is lost on import. Compare without whitespace.
        func withoutWhitespace(_ string: String?) -> String? { string?.filter { !$0.isWhitespace } }
        #expect(withoutWhitespace(restored.name) == withoutWhitespace(workout.name))
        #expect(withoutWhitespace(restored.comment) == withoutWhitespace(workout.comment))
    }

    // MARK: Zip extraction

    @Test("Zip entries larger than the allowed size are not extracted")
    func zipExtractionIsCapped() throws {
        let directory = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archiveURL = directory.appending(component: "backup.zip")
        let payload = Data(repeating: 0x41, count: 64 * 1024)
        do {
            let archive = try Archive(url: archiveURL, accessMode: .create)
            try archive.addEntry(
                with: "workout.json",
                type: .file,
                uncompressedSize: Int64(payload.count),
                compressionMethod: .deflate,
                provider: { position, size in payload.subdata(in: Int(position)..<Int(position) + size) }
            )
        }
        let archive = try Archive(url: archiveURL, accessMode: .read)
        let entry = try #require(archive["workout.json"])
        #expect(throws: ArchiveExtractionError.self) {
            try archive.extract(entry, maximumSize: 1024)
        }
        #expect(try archive.extract(entry, maximumSize: UInt64(payload.count)) == payload)
    }
}
