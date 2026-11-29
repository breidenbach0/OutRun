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

struct HeatmapFilterSheet: View {

    @Environment(\.dismiss) private var dismiss

    @Binding var settings: HeatmapFilterSettings
    @Binding var mapStyle: ExploreMapStyle
    let personalTrackCount: Int

    var body: some View {
        NavigationStack {
            Form {
                mapTypeSection
                heatmapSection
                trailsOverlaySection
            }
            .navigationTitle("map_layers_title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("close", systemImage: "xmark", action: dismiss.callAsFunction)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var mapTypeSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ExploreMapStyle.allCases) { style in
                        let isSelected = mapStyle == style
                        Button {
                            mapStyle = style
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: style.systemImage)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    .frame(width: 48, height: 48)
                                    .background(
                                        isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                                        in: .rect(cornerRadius: 12)
                                    )
                                Text(style.titleKey)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                                    .lineLimit(1)
                            }
                            .frame(width: 84)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("workout_map_style")
        }
    }

    @ViewBuilder
    private var heatmapSection: some View {
        Section {
            Picker("map_heatmap_source", selection: $settings.mode) {
                ForEach(ExploreHeatmapMode.allCases) { mode in
                    Label(mode.titleKey, systemImage: mode.systemImage).tag(mode)
                }
            }

            if settings.mode.showsPersonal {
                Picker("map_heatmap_activity_filter", selection: $settings.personalWorkoutType) {
                    Text("map_heatmap_all_activities").tag(WorkoutType?.none)
                    ForEach(WorkoutType.allCases, id: \.rawValue) { type in
                        Text(type.description).tag(WorkoutType?.some(type))
                    }
                }

                Picker("map_heatmap_time_range", selection: $settings.personalTimeRange) {
                    ForEach(HeatmapTimeRange.allCases) { range in
                        Text(range.titleKey).tag(range)
                    }
                }
            }

            if settings.mode.isEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    Text("map_heatmap_palette")
                        .font(.subheadline)
                    HStack(spacing: 8) {
                        ForEach(HeatmapPalette.allCases) { palette in
                            let isSelected = settings.palette == palette
                            Button {
                                settings.palette = palette
                            } label: {
                                HStack(spacing: 6) {
                                    LinearGradient(
                                        colors: palette.previewColors,
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                    .frame(width: 18, height: 12)
                                    .clipShape(.capsule)
                                    Text(palette.titleKey)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity)
                                .background(
                                    isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                                    in: .capsule
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("map_heatmap_opacity")
                        Spacer()
                        Text(verbatim: "\(Int((settings.opacity * 100).rounded()))%")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                    Slider(value: $settings.opacity, in: 0.25...1.0, step: 0.05)
                }
            }
        } header: {
            HStack {
                Text("map_heatmap_section")
                if settings.mode.showsPersonal {
                    Spacer()
                    Text(verbatim: "\(personalTrackCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("map_heatmap_area_footnote")
        }
    }

    @ViewBuilder
    private var trailsOverlaySection: some View {
        Section {
            Picker("map_trails_section", selection: $settings.trailsOverlay) {
                ForEach(WaymarkedTrailsLayer.allCases) { layer in
                    Text(layer.titleKey).tag(layer)
                }
            }
        } header: {
            Text("map_trails_section")
        }
    }
}
