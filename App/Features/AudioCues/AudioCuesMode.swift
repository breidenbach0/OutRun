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
import SwiftUI

enum AudioCuesMode: Int, Codable, CaseIterable, Identifiable, Sendable {
    case off = 0
    case chimeOnly = 1
    case voiceAndChime = 2

    var id: Int { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .off: "recording_settings_audio_cues_off"
        case .chimeOnly: "recording_settings_audio_cues_chime"
        case .voiceAndChime: "recording_settings_audio_cues_voice"
        }
    }
}
