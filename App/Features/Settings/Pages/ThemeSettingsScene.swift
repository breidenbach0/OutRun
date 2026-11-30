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

import OutRunCore
import SwiftUI

struct ThemeSettingsScene: View {

    @Environment(UserPreferences.self) private var userPreferences

    var body: some View {
        @Bindable var userPreferences = userPreferences
        Form {
            Section {
                ForEach(HeatmapPalette.allCases) { theme in
                    let isSelected = userPreferences.appTheme == theme
                    Button {
                        userPreferences.appTheme = theme
                        AppIconManager.apply(theme: theme)
                    } label: {
                        HStack(spacing: .regular) {
                            LinearGradient(
                                colors: theme.previewColors,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 44, height: 22)
                            .clipShape(.capsule)
                            .overlay(
                                Capsule()
                                    .stroke(.primary.opacity(0.12), lineWidth: 0.75)
                            )

                            Circle()
                                .fill(theme.accentColor)
                                .frame(width: 12, height: 12)

                            Text(theme.titleKey)
                                .foregroundStyle(.primary)

                            Spacer()

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(theme.accentColor)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("theme_settings_section")
            } footer: {
                Text("theme_settings_footer")
            }
        }
        .safeAreaPadding(.top, .regular)
        .navigationTitle("theme_settings")
    }
}
