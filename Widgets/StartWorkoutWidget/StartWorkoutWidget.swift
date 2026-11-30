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

import OutRunCore
import SwiftUI
import WidgetKit

struct StartWorkoutEntry: TimelineEntry {
    let date: Date
}

struct StartWorkoutProvider: TimelineProvider {
    func placeholder(in context: Context) -> StartWorkoutEntry {
        StartWorkoutEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (StartWorkoutEntry) -> Void) {
        completion(StartWorkoutEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StartWorkoutEntry>) -> Void) {
        completion(Timeline(entries: [StartWorkoutEntry(date: .now)], policy: .never))
    }
}

struct StartWorkoutWidget: Widget {
    let kind: String = "com.agnoss.pacetrack.StartWorkoutWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StartWorkoutProvider()) { _ in
            StartWorkoutWidgetView()
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Start Workout")
        .description("Quickly start a running, cycling, hiking, or walking workout in PaceTrack.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

private struct StartWorkoutWidgetView: View {

    @Environment(\.widgetFamily) private var family

    private var sports: [(title: String, systemImage: String, slug: String)] {
        [
            (WorkoutType.running.description, "figure.run", "running"),
            (WorkoutType.cycling.description, "figure.outdoor.cycle", "cycling"),
            (WorkoutType.hiking.description, "figure.hiking", "hiking"),
            (WorkoutType.walking.description, "figure.walk", "walking"),
        ]
    }

    var body: some View {
        switch family {
        case .systemMedium:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(.oLogo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 16)
                        .foregroundStyle(Color.accentColor)
                    Text("widget_start_workout_title")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                }
                HStack(spacing: 8) {
                    ForEach(sports, id: \.slug) { sport in
                        if let url = URL(string: "pacetrack://start?type=\(sport.slug)") {
                            Link(destination: url) {
                                VStack(spacing: 6) {
                                    Image(systemName: sport.systemImage)
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                    Text(sport.title)
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.vertical, 8)
                                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "figure.run")
                    .font(.title3.weight(.semibold))
            }
            .widgetURL(URL(string: "pacetrack://start"))
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "figure.run")
                    .font(.title3.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("PaceTrack")
                        .font(.headline)
                    Text("widget_start_workout_title")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .widgetURL(URL(string: "pacetrack://start"))
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(.oLogo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 20)
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(Color.accentColor, in: .circle)
                }
                Spacer(minLength: 0)
                Text("widget_start_workout_title")
                    .font(.headline.weight(.bold))
                Text("widget_start_workout_subtitle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .widgetURL(URL(string: "pacetrack://start"))
        }
    }
}
