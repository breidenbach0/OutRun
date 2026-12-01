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

import AppIntents
import Foundation
import OutRunCore

enum WorkoutTypeAppEnum: String, AppEnum {
    case running
    case walking
    case hiking
    case cycling
    case skating

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Workout Type")

    static let caseDisplayRepresentations: [WorkoutTypeAppEnum: DisplayRepresentation] = [
        .running: DisplayRepresentation(title: "Running", image: .init(systemName: "figure.run")),
        .walking: DisplayRepresentation(title: "Walking", image: .init(systemName: "figure.walk")),
        .hiking: DisplayRepresentation(title: "Hiking", image: .init(systemName: "figure.hiking")),
        .cycling: DisplayRepresentation(title: "Cycling", image: .init(systemName: "figure.outdoor.cycle")),
        .skating: DisplayRepresentation(title: "Skating", image: .init(systemName: "figure.skating")),
    ]

    var workoutType: WorkoutType {
        switch self {
        case .running: .running
        case .walking: .walking
        case .hiking: .hiking
        case .cycling: .cycling
        case .skating: .skating
        }
    }
}

struct StartWorkoutIntent: AppIntent {

    static let title: LocalizedStringResource = "Start Workout"
    static let description = IntentDescription("Opens PaceTrack and begins recording a workout.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Workout Type")
    var workoutType: WorkoutTypeAppEnum?

    @Dependency
    var coordinator: WorkoutActionCoordinator

    @MainActor
    func perform() async throws -> some IntentResult {
        try await coordinator.startWorkout(type: workoutType?.workoutType)
        return .result()
    }
}

struct PauseWorkoutIntent: AppIntent {

    static let title: LocalizedStringResource = "Pause Workout"
    static let description = IntentDescription("Pauses the active workout recording in PaceTrack.")

    @Dependency
    var coordinator: WorkoutActionCoordinator

    @MainActor
    func perform() async throws -> some IntentResult {
        try await coordinator.pauseWorkout()
        return .result()
    }
}

struct ResumeWorkoutIntent: AppIntent {

    static let title: LocalizedStringResource = "Resume Workout"
    static let description = IntentDescription("Resumes a paused workout recording in PaceTrack.")

    @Dependency
    var coordinator: WorkoutActionCoordinator

    @MainActor
    func perform() async throws -> some IntentResult {
        try await coordinator.resumeWorkout()
        return .result()
    }
}

struct EndWorkoutIntent: AppIntent {

    static let title: LocalizedStringResource = "End Workout"
    static let description = IntentDescription("Ends and saves the active workout recording in PaceTrack.")
    /// Ending cannot be undone (and discards workouts without distance), so it is not possible from a locked device.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency
    var coordinator: WorkoutActionCoordinator

    @MainActor
    func perform() async throws -> some IntentResult {
        try await coordinator.endWorkout()
        return .result()
    }
}

struct PaceTrackShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartWorkoutIntent(),
            phrases: [
                "Start a workout in \(.applicationName)",
                "Start \(\.$workoutType) in \(.applicationName)",
                "Track a workout with \(.applicationName)"
            ],
            shortTitle: "Start Workout",
            systemImageName: "figure.run"
        )
        AppShortcut(
            intent: PauseWorkoutIntent(),
            phrases: [
                "Pause my workout in \(.applicationName)"
            ],
            shortTitle: "Pause Workout",
            systemImageName: "pause.fill"
        )
        AppShortcut(
            intent: ResumeWorkoutIntent(),
            phrases: [
                "Resume my workout in \(.applicationName)"
            ],
            shortTitle: "Resume Workout",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: EndWorkoutIntent(),
            phrases: [
                "End my workout in \(.applicationName)",
                "Finish my workout in \(.applicationName)"
            ],
            shortTitle: "End Workout",
            systemImageName: "stop.fill"
        )
    }
}
