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
import TFRouting

struct TrainingScene: View {

    @Environment(OutRunCore.self) private var core
    @Environment(WorkoutRecorder.self) private var recorder
    @Environment(UserPreferences.self) private var userPreferences
    @Environment(Router.self) private var router

    @State private var mode: TrainingMode = .record
    @State private var manualFormID = UUID()
    @State private var savedManualWorkoutID: Workout.ID?
    @State private var error: Error?

    var body: some View {
        Group {
            switch mode {
            case .record:
                RecordingScene(isEmbeddedInTab: true) {
                    modePicker
                }
                .toolbar(.hidden, for: .navigationBar)
            case .manual:
                WorkoutEditScene(workout: nil, addCloseButton: false) { workoutID in
                    manualFormID = UUID()
                    if userPreferences.openWorkoutAfterRecording {
                        router.open([WorkoutDetailRoute(id: workoutID)])
                    } else {
                        savedManualWorkoutID = workoutID
                    }
                }
                .id(manualFormID)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        modePicker
                    }
                }
                .overlay(alignment: .top) {
                    savedManualWorkoutCard
                }
            }
        }
        .onChange(of: recorder.status.isCollectingData, initial: true) { _, isRecording in
            if isRecording, mode != .record {
                mode = .record
            }
        }
        .errorAlert($error)
    }

    @ViewBuilder
    private var modePicker: some View {
        Picker("training_mode", selection: $mode) {
            ForEach(TrainingMode.allCases, id: \.self) { option in
                Text(option.titleKey).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .disabled(recorder.status.isCollectingData)
    }

    @ViewBuilder
    private var savedManualWorkoutCard: some View {
        ZStack {
            if savedManualWorkoutID != nil {
                SavedWorkoutNotice(
                    open: openSavedManualWorkout,
                    delete: deleteSavedManualWorkout,
                    dismiss: dismissSavedManualNotice
                )
                .padding(.regular)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: savedManualWorkoutID)
        .task(id: savedManualWorkoutID) {
            guard savedManualWorkoutID != nil else { return }
            do {
                try await Task.sleep(for: .seconds(10))
                dismissSavedManualNotice()
            } catch {}
        }
    }

    private func openSavedManualWorkout() {
        guard let savedManualWorkoutID else { return }
        dismissSavedManualNotice()
        router.open([WorkoutDetailRoute(id: savedManualWorkoutID)])
    }

    private func deleteSavedManualWorkout() {
        guard let savedManualWorkoutID else { return }
        dismissSavedManualNotice()
        Task {
            do {
                try await core.delete(workoutWithIdentifier: savedManualWorkoutID)
            } catch {
                self.error = error
            }
        }
    }

    private func dismissSavedManualNotice() {
        savedManualWorkoutID = nil
    }

    private enum TrainingMode: String, CaseIterable {
        case record
        case manual

        var titleKey: LocalizedStringKey {
            switch self {
            case .record: "training_mode_record"
            case .manual: "training_mode_manual"
            }
        }
    }
}
