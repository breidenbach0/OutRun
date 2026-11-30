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

import SwiftUI
import TFRouting

enum SettingsPageRoute: RouteProtocol {
    
    case appleHealth
    case backup
    case bluetoothSensors
    case cache
    case endurain
    case profile
    case recording
    case theme
    case units
    
    func content(in context: RouteContext) -> some View {
        switch self {
        case .appleHealth: HealthSettingsScene()
        case .backup: BackupSettingsScene()
        case .bluetoothSensors: BluetoothSensorsSettingsScene()
        case .cache: CacheSettingsScene()
        case .endurain: EndurainSettingsScene()
        case .profile: ProfileScene()
        case .recording: RecordingSettingsScene()
        case .theme: ThemeSettingsScene()
        case .units: UnitSettingsScene()
        }
    }
}
