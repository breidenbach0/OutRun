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
import SwiftData
import SwiftUI
import TFRouting

struct HomeScene: View {

    @Environment(OutRunCore.self) private var core
    @Environment(WorkoutRecorder.self) private var recorder
    @Environment(UserPreferences.self) private var userPreferences
    @Environment(Router.self) private var router
    @Environment(RouterNode.self) private var node
    @Environment(\.self) private var environment
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query private var finishedWorkouts: [Workout]
    @State private var largeTitleVisible: Bool?
    @State private var selectedWorkoutTypeFilter: WorkoutType?

    private var userName: String { core.user?.name ?? .init(localized: "user_name_fallback") }
    private var healthSyncService: HealthSyncService? { core.syncService(HealthSyncService.self) }

    private var availableWorkoutTypes: Set<WorkoutType> {
        Set(finishedWorkouts.map(\.type))
    }

    private var filteredWorkouts: [Workout] {
        guard let selectedWorkoutTypeFilter else { return finishedWorkouts }
        return finishedWorkouts.filter { $0.type == selectedWorkoutTypeFilter }
    }

    private var displayedWorkouts: ArraySlice<Workout> {
        filteredWorkouts.prefix(13)
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                container {
                    listGreetingView
                    if displayedWorkouts.isEmpty {
                        emptyWorkoutsView.frame(maxHeight: .infinity)
                    } else {
                        workoutCards
                        if filteredWorkouts.count > 3 {
                            calendarLink
                        }
                    }
                }
                .frame(maxWidth: horizontalSizeClass == .regular ? 900 : .infinity)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, .regular)
                .frame(height: displayedWorkouts.isEmpty ? proxy.frame(in: .local).height : .none)
            }
        }
        .backgroundStyle(Color(.secondarySystemGroupedBackground))
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            if recorder.status.isCollectingData {
                WorkoutInProgressButton(
                    workoutType: recorder.workoutType,
                    distance: recorder.distance,
                    duration: recorder.duration,
                    action: showTrainingTab
                )
                .padding(.horizontal, .regular)
                .padding(.bottom, .small)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(content: toolbarContent)
        .onChange(of: availableWorkoutTypes) { _, newAvailable in
            if let selected = selectedWorkoutTypeFilter, !newAvailable.contains(selected) {
                selectedWorkoutTypeFilter = nil
            }
        }
    }

    @ViewBuilder private var greetingView: some View {
        GreetingText(name: userName).bold()
    }

    @ViewBuilder private var listGreetingView: some View {
        greetingView
            .font(.largeTitle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(largeTitleVisible ?? true ? 1 : 0)
            .animation(.spring(duration: 0.1), value: largeTitleVisible)
            .onScrollVisibilityChange { isVisible in
                guard largeTitleVisible != nil || isVisible else { return }
                largeTitleVisible = isVisible
            }
    }

    @ViewBuilder private var emptyWorkoutsView: some View {
        Image(userPreferences.appTheme.emptyStateIllustrationName(for: core.user?.sex))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .padding(.extraLarge)
            .animation(.easeInOut(duration: 0.25), value: userPreferences.appTheme)
            .animation(.easeInOut(duration: 0.25), value: core.user?.sex)
    }

    @ViewBuilder private var workoutCards: some View {
        if let firstWorkout = displayedWorkouts.first {
            WorkoutCard(workout: firstWorkout)
                .workoutCardStyle(AnyWorkoutCardStyle(.latest))
                .onTapGesture { showWorkoutDetailScene(for: firstWorkout.id) }
        }
        let remaining = Array(displayedWorkouts.dropFirst())
        if !remaining.isEmpty {
            if horizontalSizeClass == .regular {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: Spacing.regular.rawValue),
                        GridItem(.flexible(), spacing: Spacing.regular.rawValue),
                    ],
                    spacing: Spacing.regular.rawValue
                ) {
                    ForEach(remaining) { workout in
                        WorkoutCard(workout: workout)
                            .workoutCardStyle(AnyWorkoutCardStyle(.list))
                            .onTapGesture { showWorkoutDetailScene(for: workout.id) }
                    }
                }
            } else {
                ForEach(remaining) { workout in
                    WorkoutCard(workout: workout)
                        .workoutCardStyle(AnyWorkoutCardStyle(.list))
                        .onTapGesture { showWorkoutDetailScene(for: workout.id) }
                }
            }
        }
    }

    @ViewBuilder private var calendarLink: some View {
        Button(action: showCalendarTab) {
            HStack(spacing: .small) {
                Image(systemName: "calendar")
                    .font(.title3)
                    .foregroundStyle(.tint)
                Text("browse_in_calendar")
                    .fontWeight(.medium)
                Spacer()
                Image(systemName: "chevron.forward")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
                    .fontWeight(.semibold)
            }
            .padding(.regular)
            .background()
            .clipShape(.rect(cornerRadius: .regular))
        }
        .buttonStyle(.plain)
    }

    @ToolbarContentBuilder
    private func toolbarContent() -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button {
                    selectedWorkoutTypeFilter = nil
                } label: {
                    if selectedWorkoutTypeFilter == nil && !availableWorkoutTypes.isEmpty {
                        Label("map_filter_all", systemImage: "checkmark")
                    } else {
                        Text("map_filter_all")
                    }
                }
                .disabled(availableWorkoutTypes.isEmpty)

                Divider()

                ForEach(WorkoutType.allCases, id: \.rawValue) { type in
                    let hasWorkouts = availableWorkoutTypes.contains(type)
                    Button {
                        selectedWorkoutTypeFilter = selectedWorkoutTypeFilter == type ? nil : type
                    } label: {
                        if selectedWorkoutTypeFilter == type {
                            Label(type.description, systemImage: "checkmark")
                        } else {
                            Text(type.description)
                        }
                    }
                    .disabled(!hasWorkouts)
                }
            } label: {
                Label(
                    "filter",
                    systemImage: selectedWorkoutTypeFilter == nil
                        ? "line.3.horizontal.decrease.circle"
                        : "line.3.horizontal.decrease.circle.fill"
                )
                .foregroundStyle(userPreferences.appTheme.accentColor)
            }
            .tint(userPreferences.appTheme.accentColor)
        }
        ToolbarItem(placement: .topBarTrailing) {
            if healthSyncService?.userShouldBePromptedForAuth == true {
                let button = Button(action: showSettingsScene) {
                    Label("settings", systemImage: "gear.badge")
                        .symbolRenderingMode(.palette)
                }
                if #available(iOS 26.0, *) {
                    button.foregroundStyle(.red, Color.primary.resolve(in: environment))
                } else {
                    button.foregroundStyle(.red, .accent.resolve(in: environment))
                }
            } else {
                Button("settings", systemImage: "gear", action: showSettingsScene)
            }
        }
        ToolbarItem(placement: .principal) {
            greetingView
                .opacity(largeTitleVisible ?? true ? 0 : 1)
                .offset(y: largeTitleVisible ?? true ? Spacing.small.rawValue : 0)
                .animation(.spring(duration: 0.1), value: largeTitleVisible)
        }
    }

    @ViewBuilder
    private func container(@ViewBuilder _ content: () -> some View) -> some View {
        if displayedWorkouts.isEmpty {
            VStack(spacing: .regular, content: content)
        } else {
            LazyVStack(spacing: .regular, content: content)
        }
    }

    init() {
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate<Workout> { $0.endDate != nil },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        descriptor.propertiesToFetch = [\.rawType, \.startDate, \.endDate, \.distance, \.energy]
        descriptor.relationshipKeyPathsForPrefetching = [\.pauses]
        self._finishedWorkouts = Query(descriptor)
    }

    private func showTrainingTab() {
        router.route(MainTab.training)
    }

    private func showSettingsScene() {
        node.route(SettingsRoute())
    }

    private func showCalendarTab() {
        router.route(MainTab.calendar)
    }

    private func showWorkoutDetailScene(for workoutID: Workout.ID) {
        node.route(WorkoutDetailRoute(id: workoutID))
    }
}
