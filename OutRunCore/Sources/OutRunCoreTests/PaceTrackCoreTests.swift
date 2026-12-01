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

import CoreLocation
import Foundation
@testable import OutRunCore
import Testing

@Suite("PaceTrack Fixes & Split Tests")
struct PaceTrackCoreTests {

    @Test("sanitizePauses drops inverted pauses, clamps to workout range, and merges overlaps (#120)")
    func sanitizePauses() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let end = start.addingTimeInterval(600)

        let inverted = RawWorkoutPause(startDate: start.addingTimeInterval(200), endDate: start.addingTimeInterval(100), userInitiated: true)
        let beforeWorkout = RawWorkoutPause(startDate: start.addingTimeInterval(-120), endDate: start.addingTimeInterval(-10), userInitiated: false)
        let overlappingStart = RawWorkoutPause(startDate: start.addingTimeInterval(-30), endDate: start.addingTimeInterval(60), userInitiated: false)
        let nestedOverlap = RawWorkoutPause(startDate: start.addingTimeInterval(50), endDate: start.addingTimeInterval(120), userInitiated: true)
        let trailing = RawWorkoutPause(startDate: start.addingTimeInterval(550), endDate: end.addingTimeInterval(90), userInitiated: false)

        let sanitized = Calculation.sanitizePauses(
            [inverted, beforeWorkout, overlappingStart, nestedOverlap, trailing],
            workoutStart: start,
            workoutEnd: end
        )

        #expect(sanitized.count == 2)
        #expect(sanitized[0].startDate == start)
        #expect(sanitized[0].endDate == start.addingTimeInterval(120))
        #expect(sanitized[0].userInitiated == true)
        #expect(sanitized[1].startDate == start.addingTimeInterval(550))
        #expect(sanitized[1].endDate == end)
    }

    @Test("calculateMergedPauseIntervals safely ignores inverted pauses without crashing (#120)")
    func mergedPauseIntervalsIgnoresInverted() {
        let start = Date(timeIntervalSinceReferenceDate: 2_000)
        let inverted = RawWorkoutPause(startDate: start.addingTimeInterval(50), endDate: start.addingTimeInterval(10), userInitiated: true)
        let valid = RawWorkoutPause(startDate: start.addingTimeInterval(100), endDate: start.addingTimeInterval(150), userInitiated: false)

        let intervals = Calculation.calculateMergedPauseIntervals(from: [inverted, valid])
        #expect(intervals.count == 1)
        #expect(intervals[0].start == valid.startDate)
        #expect(intervals[0].end == valid.endDate)
    }

    @Test("filterRouteSamples keeps [startDate, endDate) only (#120)")
    func filterRouteSamplesRange() {
        let start = Date(timeIntervalSinceReferenceDate: 3_000)
        let end = start.addingTimeInterval(300)

        let samples: [RawWorkoutRouteDataSample] = [
            RawWorkoutRouteDataSample(timestamp: start.addingTimeInterval(-1), latitude: 1, longitude: 1, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 3),
            RawWorkoutRouteDataSample(timestamp: start, latitude: 2, longitude: 2, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 3),
            RawWorkoutRouteDataSample(timestamp: start.addingTimeInterval(150), latitude: 3, longitude: 3, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 3),
            RawWorkoutRouteDataSample(timestamp: end, latitude: 4, longitude: 4, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 3),
            RawWorkoutRouteDataSample(timestamp: end.addingTimeInterval(20), latitude: 5, longitude: 5, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 3),
        ]

        let filtered = Calculation.filterRouteSamples(samples, startDate: start, endDate: end)
        #expect(filtered.count == 2)
        #expect(filtered.map(\.latitude) == [2, 3])
    }

    @Test("CoordinateConverter applies GCJ-02 offset in mainland China only (#10)")
    func coordinateConverterRegions() {
        let beijing = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)
        let hamburg = CLLocationCoordinate2D(latitude: 53.683, longitude: 9.991)
        let hongKong = CLLocationCoordinate2D(latitude: 22.3193, longitude: 114.1694)

        let convertedBeijing = CoordinateConverter.displayCoordinate(for: beijing)
        #expect(abs(convertedBeijing.latitude - beijing.latitude) > 0.0005)
        #expect(abs(convertedBeijing.longitude - beijing.longitude) > 0.0005)

        let convertedHamburg = CoordinateConverter.displayCoordinate(for: hamburg)
        #expect(convertedHamburg.latitude == hamburg.latitude)
        #expect(convertedHamburg.longitude == hamburg.longitude)

        let convertedHK = CoordinateConverter.displayCoordinate(for: hongKong)
        #expect(convertedHK.latitude == hongKong.latitude)
        #expect(convertedHK.longitude == hongKong.longitude)
    }

    @Test(
        "GCJ-02 conversion covers mainland Chinese cities",
        arguments: [
            ("Beijing", 39.9042, 116.4074), ("Shanghai", 31.2304, 121.4737), ("Shenzhen", 22.5431, 114.0579),
            ("Guangzhou", 23.1291, 113.2644), ("Zhuhai", 22.2710, 113.5767), ("Xiamen", 24.4798, 118.0894),
            ("Fuzhou", 26.0745, 119.2965), ("Haikou", 20.0440, 110.1999), ("Sanya", 18.2528, 109.5119),
            ("Harbin", 45.8038, 126.5350), ("Heihe", 50.2450, 127.4880), ("Hunchun", 42.8620, 130.3660),
            ("Dandong", 40.1290, 124.3940), ("Dalian", 38.9140, 121.6147), ("Qingdao", 36.0671, 120.3826),
            ("Kunming", 25.0389, 102.7183), ("Jinghong", 22.0094, 100.7977), ("Ruili", 24.0128, 97.8510),
            ("Lhasa", 29.6520, 91.1721), ("Shigatse", 29.2670, 88.8810), ("Kashgar", 39.4704, 75.9898),
            ("Tashkurgan", 37.7750, 75.2290), ("Urumqi", 43.8256, 87.6168), ("Yining", 43.9168, 81.3242),
            ("Manzhouli", 49.5978, 117.3786), ("Hailar", 49.2116, 119.7658), ("Erenhot", 43.6530, 111.9770),
            ("Nanning", 22.8170, 108.3665), ("Pingxiang", 22.0970, 106.7560), ("Chengdu", 30.5728, 104.0668),
        ] as [(String, Double, Double)]
    )
    func coordinateConverterConvertsMainlandChina(city: (String, Double, Double)) {
        let coordinate = CLLocationCoordinate2D(latitude: city.1, longitude: city.2)
        #expect(CoordinateConverter.needsGCJ02Conversion(coordinate), "\(city.0) should be converted")
    }

    @Test(
        "GCJ-02 conversion leaves neighbouring regions untouched",
        arguments: [
            ("Seoul", 37.5665, 126.9780), ("Busan", 35.1796, 129.0756), ("Incheon", 37.4563, 126.7052),
            ("Pyongyang", 39.0392, 125.7625), ("Osaka", 34.6937, 135.5023), ("Fukuoka", 33.5904, 130.4017),
            ("Naha", 26.2124, 127.6809), ("Taipei", 25.0330, 121.5654), ("Kaohsiung", 22.6273, 120.3014),
            ("Penghu", 23.5711, 119.5793), ("Kinmen", 24.4370, 118.3200), ("Matsu", 26.1600, 119.9500),
            ("Hong Kong", 22.3193, 114.1694), ("Tuen Mun", 22.3910, 113.9770), ("Macau", 22.1987, 113.5439),
            ("Hanoi", 21.0285, 105.8542), ("Haiphong", 20.8449, 106.6881), ("Lang Son", 21.8537, 106.7615),
            ("Mong Cai", 21.5240, 107.9660), ("Vientiane", 17.9757, 102.6331), ("Luang Prabang", 19.8856, 102.1347),
            ("Myitkyina", 25.3833, 97.4000), ("Mandalay", 21.9588, 96.0891), ("Bangkok", 13.7563, 100.5018),
            ("Kathmandu", 27.7172, 85.3240), ("Pokhara", 28.2096, 83.9856), ("Thimphu", 27.4728, 89.6390),
            ("Gangtok", 27.3389, 88.6065), ("Delhi", 28.6139, 77.2090), ("Dehradun", 30.3165, 78.0322),
            ("Shimla", 31.1048, 77.1734), ("Leh", 34.1526, 77.5771), ("Lahore", 31.5204, 74.3587),
            ("Gilgit", 35.9208, 74.3080), ("Bishkek", 42.8746, 74.5698), ("Osh", 40.5283, 72.7985),
            ("Almaty", 43.2220, 76.8512), ("Ulaanbaatar", 47.8864, 106.9057), ("Choibalsan", 48.0713, 114.5300),
            ("Vladivostok", 43.1155, 131.8855), ("Khabarovsk", 48.4802, 135.0719), ("Blagoveshchensk", 50.2907, 127.5272),
            ("Manila", 14.5995, 120.9842), ("Singapore", 1.3521, 103.8198), ("Hamburg", 53.5511, 9.9937),
        ] as [(String, Double, Double)]
    )
    func coordinateConverterSkipsNeighbouringRegions(city: (String, Double, Double)) {
        let coordinate = CLLocationCoordinate2D(latitude: city.1, longitude: city.2)
        #expect(!CoordinateConverter.needsGCJ02Conversion(coordinate), "\(city.0) should not be converted")
    }

    @Test("External heart rates are converted without trapping on out-of-range values")
    func heartRateConversionFromExternalValues() {
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: 72) == 72)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: 71.6) == 72)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: 255.4) == 255)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: 255.5) == nil)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: 300) == nil)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: 0) == nil)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: -5) == nil)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: .nan) == nil)
        #expect(RawWorkoutHeartRateDataSample.heartRate(fromBeatsPerMinute: .infinity) == nil)
    }

    @BackgroundActor
    @Test("lastCompletedSplit fires at each 1 km boundary and resets on end (#17)")
    func completedSplitDetection() throws {
        let start = Date(timeIntervalSinceReferenceDate: 5_000)
        let prefs = UserPreferences(preferences: [:])
        prefs.distanceUnit = .kilometers
        let user = RawUser(name: "SplitTest", preferences: prefs.preferences, creationDate: start)
        let state = WorkoutRecorderState(user: user, latestWorkoutType: .running)
        try state.signalSuccessfulInitialization()

        let workout = RawWorkout(
            id: .init(),
            type: .running,
            distance: 0,
            startDate: start,
            endDate: nil,
            energy: nil,
            repetitions: nil,
            isRace: false,
            name: nil,
            comment: nil,
            creationDate: start,
            lastEditDate: start,
            source: .native
        )
        try state.startOrContinue(workout, on: start)
        #expect(state.lastCompletedSplit == nil)

        // Feed points moving north by ~111 m per step (0.001 deg latitude)
        for index in 0..<11 {
            let loc = CLLocation(
                coordinate: .init(latitude: Double(index) * 0.001, longitude: 0),
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5,
                course: -1,
                speed: 3.5,
                timestamp: start.addingTimeInterval(Double(index * 30))
            )
            _ = try state.processLocation(loc, with: nil)
        }

        #expect(state.distance >= 1000)
        #expect(state.lastCompletedSplit?.number == 1)

        _ = try state.end(on: start.addingTimeInterval(320))
        #expect(state.lastCompletedSplit == nil)
    }

    @BackgroundActor
    @Test("post-gap tunnel recovery accepts moderate accuracy after prolonged GPS loss (#110)")
    func tunnelRecoveryAccuracy() throws {
        let start = Date(timeIntervalSinceReferenceDate: 7_000)
        let prefs = UserPreferences(preferences: [:])
        prefs.requiredGPSAccuracy = 20
        let user = RawUser(name: "TunnelTest", preferences: prefs.preferences, creationDate: start)
        let state = WorkoutRecorderState(user: user, latestWorkoutType: .cycling)
        try state.signalSuccessfulInitialization()

        let workout = RawWorkout(
            id: .init(),
            type: .cycling,
            distance: 0,
            startDate: start,
            endDate: nil,
            energy: nil,
            repetitions: nil,
            isRace: false,
            name: nil,
            comment: nil,
            creationDate: start,
            lastEditDate: start,
            source: .native
        )
        try state.startOrContinue(workout, on: start)

        let p1 = CLLocation(
            coordinate: .init(latitude: 0, longitude: 0),
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            course: -1,
            speed: 6,
            timestamp: start.addingTimeInterval(1)
        )
        let p2 = CLLocation(
            coordinate: .init(latitude: 0.0005, longitude: 0),
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            course: -1,
            speed: 6,
            timestamp: start.addingTimeInterval(10)
        )
        _ = try state.processLocation(p1, with: nil)
        _ = try state.processLocation(p2, with: nil)
        let distanceBeforeTunnel = state.distance
        #expect(distanceBeforeTunnel > 50)

        // 25s gap exiting tunnel with 35m accuracy (> requiredGPSAccuracy 20m, < recovery cap)
        let recovery = CLLocation(
            coordinate: .init(latitude: 0.0020, longitude: 0),
            altitude: 0,
            horizontalAccuracy: 35,
            verticalAccuracy: 5,
            course: -1,
            speed: 6,
            timestamp: start.addingTimeInterval(35)
        )
        let result = try state.processLocation(recovery, with: nil)
        #expect(result.sample != nil)
        #expect(state.distance > distanceBeforeTunnel + 100)
    }
}
