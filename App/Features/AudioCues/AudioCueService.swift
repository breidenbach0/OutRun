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
import OutRunCore
import Perception

@Observable
@MainActor
final class AudioCueService {

    var isMuted: Bool = false

    @ObservationIgnored private let core: OutRunCore
    @ObservationIgnored private let player = AudioCuePlayer()
    @ObservationIgnored private var observationTask: Task<Void, Never>?
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    @ObservationIgnored private var lastAnnouncedSplitNumber: Int?

    init(core: OutRunCore) {
        self.core = core
        startObserving()
    }

    private func startObserving() {
        let splitStream = Perceptions { [core] in
            core.recorder?.lastCompletedSplit
        }
        observationTask = Task { [weak self] in
            for await split in splitStream where !Task.isCancelled {
                guard let self, let split else { continue }
                self.handleCompletedSplit(split)
            }
        }

        let statusStream = Perceptions { [core] in
            core.recorder?.status
        }
        statusTask = Task { [weak self] in
            for await status in statusStream where !Task.isCancelled {
                guard let self, let status else { continue }
                if !status.isCollectingData {
                    self.isMuted = false
                    self.lastAnnouncedSplitNumber = nil
                }
            }
        }
    }

    private func handleCompletedSplit(_ split: WorkoutSplit) {
        guard !isMuted else { return }
        let mode = core.userPreferences?.audioCuesMode ?? .off
        guard mode != .off else { return }
        guard lastAnnouncedSplitNumber != split.number else { return }
        lastAnnouncedSplitNumber = split.number
        let distanceUnit = core.userPreferences?.safeDistanceUnit() ?? UserPreferences.fallbackDistanceUnit(for: .current)
        player.playSplitCue(split: split, mode: mode, distanceUnit: distanceUnit)
    }
}
