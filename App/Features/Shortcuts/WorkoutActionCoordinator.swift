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
import OSLog
import OutRunCore
import Perception
import TFRouting
import UIKit

@Observable
@MainActor
final class WorkoutActionCoordinator {

    enum PendingAction: Equatable {
        case start(WorkoutType?)
        case pause
        case resume
        case end
    }

    private let logger = Logger(category: "WorkoutActionCoordinator")
    @ObservationIgnored private let core: OutRunCore
    @ObservationIgnored private let router: Router
    @ObservationIgnored private var initObservationTask: Task<Void, Never>?
    private var pendingAction: PendingAction?

    init(core: OutRunCore, router: Router) {
        self.core = core
        self.router = router
        observeInitialization()
    }

    /// Handles `pacetrack://` URLs. Any app or website can open these URLs, so only starting a workout (used by the start
    /// widget) is supported. Pausing, resuming and ending a recording are only available through the app's own UI and its
    /// App Intents, which other apps and web pages cannot trigger.
    func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "pacetrack" else { return }
        let action = (url.host() ?? "").lowercased()
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let typeParam = components?.queryItems?.first(where: { $0.name == "type" })?.value
        let workoutType = parseWorkoutType(from: typeParam)

        switch action {
        case "start":
            triggerOrQueue(.start(workoutType))
        default:
            logger.notice("Ignored unsupported URL action \"\(action)\".")
        }
    }

    func handleShortcutItem(_ item: UIApplicationShortcutItem) {
        switch item.type {
        case "com.agnoss.pacetrack.start.running":
            triggerOrQueue(.start(.running))
        case "com.agnoss.pacetrack.start.cycling":
            triggerOrQueue(.start(.cycling))
        case "com.agnoss.pacetrack.start.hiking":
            triggerOrQueue(.start(.hiking))
        case "com.agnoss.pacetrack.start.walking":
            triggerOrQueue(.start(.walking))
        default:
            break
        }
    }

    func startWorkout(type: WorkoutType?) async throws {
        guard let recorder = core.recorder else { throw OutRunCoreError.notInitialized }
        router.route(MainTab.training)
        if let type, recorder.status == .idle {
            try await recorder.changeWorkoutType(to: type)
        }
        if recorder.status == .idle {
            try await recorder.startRecording()
        } else if case .paused(manual: true) = recorder.status {
            try await recorder.resumeRecording()
        }
    }

    func pauseWorkout() async throws {
        guard let recorder = core.recorder else { throw OutRunCoreError.notInitialized }
        router.route(MainTab.training)
        try await recorder.pauseRecording()
    }

    func resumeWorkout() async throws {
        guard let recorder = core.recorder else { throw OutRunCoreError.notInitialized }
        router.route(MainTab.training)
        try await recorder.resumeRecording()
    }

    func endWorkout() async throws {
        guard let recorder = core.recorder else { throw OutRunCoreError.notInitialized }
        _ = try await recorder.endRecording()
        router.route(MainTab.training)
    }

    private func triggerOrQueue(_ action: PendingAction) {
        guard core.status == .initialized else {
            pendingAction = action
            return
        }
        Task {
            await perform(action)
        }
    }

    private func perform(_ action: PendingAction) async {
        do {
            switch action {
            case .start(let type):
                try await startWorkout(type: type)
            case .pause:
                try await pauseWorkout()
            case .resume:
                try await resumeWorkout()
            case .end:
                try await endWorkout()
            }
        } catch {
            logger.error("Failed to execute action: \(error.localizedDescription)")
        }
    }

    private func observeInitialization() {
        let statusStream = Perceptions { [core] in core.status }
        initObservationTask = Task { [weak self] in
            for await status in statusStream where !Task.isCancelled {
                guard let self else { continue }
                if status == .initialized, let pending = self.pendingAction {
                    self.pendingAction = nil
                    await self.perform(pending)
                }
            }
        }
    }

    private func parseWorkoutType(from value: String?) -> WorkoutType? {
        guard let value else { return nil }
        switch value.lowercased() {
        case "running", "run": return .running
        case "walking", "walk": return .walking
        case "hiking", "hike": return .hiking
        case "cycling", "bike": return .cycling
        case "skating", "skate": return .skating
        default: return nil
        }
    }
}
