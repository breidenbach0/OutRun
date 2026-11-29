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

struct GPSTracksListSheet: View {

    @Environment(\.dismiss) private var dismiss

    let tracks: [NearbyRouteItem]
    let focusedTrackID: String?
    let onSelectAll: () -> Void
    let onSelectTrack: (NearbyRouteItem) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if tracks.isEmpty {
                    ContentUnavailableView(
                        "map_heatmap_empty_notice",
                        systemImage: "figure.run",
                        description: Text("map_gps_tracks_empty_description")
                    )
                } else {
                    List {
                        Section {
                            Button {
                                onSelectAll()
                                dismiss()
                            } label: {
                                HStack {
                                    Label("map_gps_tracks_all", systemImage: "flame.fill")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if focusedTrackID == nil {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                        }

                        Section {
                            ForEach(tracks) { item in
                                Button {
                                    onSelectTrack(item)
                                    dismiss()
                                } label: {
                                    HStack(spacing: .small) {
                                        RouteThumbnailView(coordinates: item.coordinates, tint: item.workoutType.color)
                                            .frame(width: 44, height: 44)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            HStack(spacing: 6) {
                                                Text(item.workoutType.description)
                                                Text(verbatim: "·")
                                                Text(item.date, format: .dateTime.day().month(.abbreviated).year())
                                                Text(verbatim: "·")
                                                WorkoutMetricText(metricValue: .longDistanceMeasurement(.init(value: item.distance, unit: .meters)))
                                            }
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                            .lineLimit(1)
                                        }

                                        Spacer(minLength: 4)

                                        if focusedTrackID == item.id {
                                            Image(systemName: "checkmark")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.tint)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("map_gps_tracks_title")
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
}
