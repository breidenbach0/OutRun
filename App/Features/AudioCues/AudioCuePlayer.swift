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

import AVFoundation
import Foundation
import OSLog
import OutRunCore

@MainActor
final class AudioCuePlayer: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {

    private let logger = Logger(category: "AudioCuePlayer")
    private var audioPlayer: AVAudioPlayer?
    private let synthesizer = AVSpeechSynthesizer()
    private var pendingAnnouncement: String?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func playSplitCue(
        split: WorkoutSplit,
        mode: AudioCuesMode,
        distanceUnit: UnitLength
    ) {
        guard mode != .off else { return }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
            )
            try session.setActive(true)
        } catch {
            logger.error("Failed to activate audio session for cue: \(error.localizedDescription)")
            return
        }

        pendingAnnouncement = mode == .voiceAndChime
            ? formattedAnnouncement(for: split, distanceUnit: distanceUnit)
            : nil

        do {
            let player = try AVAudioPlayer(data: SignalTone.chimeWAVData)
            player.delegate = self
            player.prepareToPlay()
            audioPlayer = player
            if !player.play() {
                finishChimeAndSpeakIfNeeded()
            }
        } catch {
            logger.error("Failed to play split chime: \(error.localizedDescription)")
            finishChimeAndSpeakIfNeeded()
        }
    }

    private func formattedAnnouncement(for split: WorkoutSplit, distanceUnit: UnitLength) -> String {
        let unitLabel = distanceUnit == .miles
            ? String(localized: "audio_cue_unit_miles")
            : String(localized: "audio_cue_unit_kilometers")

        let minutes = Int(split.splitDuration) / 60
        let seconds = Int(split.splitDuration) % 60
        let durationSpeech = minutes > 0
            ? String(localized: "audio_cue_split_minutes_\(minutes)_seconds_\(seconds)")
            : String(localized: "audio_cue_split_seconds_\(seconds)")

        return String(localized: "audio_cue_split_announcement_\(split.number)_unit_\(unitLabel)_duration_\(durationSpeech)")
    }

    private func finishChimeAndSpeakIfNeeded() {
        audioPlayer = nil
        if let announcement = pendingAnnouncement {
            pendingAnnouncement = nil
            let utterance = AVSpeechUtterance(string: announcement)
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            synthesizer.speak(utterance)
        } else {
            deactivateAudioSession()
        }
    }

    private func deactivateAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            logger.debug("Audio session deactivation skipped: \(error.localizedDescription)")
        }
    }

    // MARK: AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.finishChimeAndSpeakIfNeeded()
        }
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.deactivateAudioSession()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.deactivateAudioSession()
        }
    }
}
