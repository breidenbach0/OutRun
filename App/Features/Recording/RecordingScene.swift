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

import CoreLocation
import MapKit
import OutRunCore
import StoreKit
import SwiftData
import SwiftUI
import TFRouting

struct RecordingScene<TopCenterContent: View>: View {
    
    @Environment(\.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.requestReview) private var requestReview
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(OutRunCore.self) private var core
    @Environment(WorkoutRecorder.self) private var recorder
    @Environment(UserPreferences.self) private var userPreferences
    @Environment(Router.self) private var router
    @Environment(PlannedRouteStore.self) private var routeStore: PlannedRouteStore?
    @Environment(AudioCueService.self) private var audioCueService: AudioCueService?
    @Environment(BluetoothSensorManager.self) private var bluetoothManager: BluetoothSensorManager?

    @State private var keepUserCentered: Bool = true
    @State private var error: Error?
    @State private var showDiscardedNoDistanceAlert: Bool = false
    @State private var permissionNoticeIsPresented: Bool = false
    @State private var showFollowRoutePicker: Bool = false
    @State private var finishedWorkoutID: Workout.ID?

    private let isEmbeddedInTab: Bool
    private let topCenterContent: () -> TopCenterContent

    private let reviewRequestWorkoutThreshold = 3
    
    private let padding: Spacing = if #available(iOS 26.0, *) { .large } else { .regular }

    init(
        isEmbeddedInTab: Bool = false,
        @ViewBuilder topCenterContent: @escaping () -> TopCenterContent
    ) {
        self.isEmbeddedInTab = isEmbeddedInTab
        self.topCenterContent = topCenterContent
    }

    init(isEmbeddedInTab: Bool = false) where TopCenterContent == EmptyView {
        self.isEmbeddedInTab = isEmbeddedInTab
        self.topCenterContent = { EmptyView() }
    }
    
    private var errorIsPresented: Binding<Bool> {
        Binding {
            error != nil
        } set: { isPresented in
            guard !isPresented else { return }
            error = nil
        }
    }
    
    private var duration: WorkoutMetric.ValueRepresentation {
        switch recorder.duration {
        case .constant(let timeInterval): .duration(timeInterval)
        case .increasing(let startDate, let offset): .increasingDuration(startDate, offset)
        }
    }
    
    private var requiredPermissionsMissing: Bool {
        recorder.missingPermissions.contains { $0.isRequired }
    }

    private var workoutTypeBinding: Binding<WorkoutType> {
        .init(
            get: { recorder.workoutType },
            set: { type in
                Task {
                    do {
                        try await recorder.changeWorkoutType(to: type)
                    } catch {
                        self.error = error
                    }
                }
            }
        )
    }
    
    // MARK: Views
    
    var body: some View {
        @Bindable var recorder = recorder
        Group {
            if isEmbeddedInTab {
                RecordingMapView(
                    keepUserCentered: $keepUserCentered,
                    route: recorder.route,
                    guidedRoute: routeStore?.activeGuidedRoute?.coordinates ?? [],
                    mapStyle: userPreferences.mapStyle,
                    accentColor: userPreferences.appTheme.uiAccentColor
                )
                .ignoresSafeArea()
                .toolbar(.hidden, for: .navigationBar)
            } else {
                RecordingMapView(
                    keepUserCentered: $keepUserCentered,
                    route: recorder.route,
                    guidedRoute: routeStore?.activeGuidedRoute?.coordinates ?? [],
                    mapStyle: userPreferences.mapStyle,
                    accentColor: userPreferences.appTheme.uiAccentColor
                )
                .toolbar(content: toolbarContent)
                .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: .small) {
                if isEmbeddedInTab {
                    embeddedTopBar
                }
                guidedRouteBanner
                finishedWorkoutCard()
            }
        }
        .modifier(RecordingBottomCardModifier(isEmbeddedInTab: isEmbeddedInTab, cardContent: informationCard))
        .overlay {
            if !isEmbeddedInTab, permissionNoticeIsPresented {
                RecordingPermissionNotice(dismiss: dismissPermissionNotice)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: Binding(
            get: { isEmbeddedInTab && permissionNoticeIsPresented },
            set: { permissionNoticeIsPresented = $0 }
        )) {
            NavigationStack {
                RecordingPermissionNotice(dismiss: dismissPermissionNotice)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDragIndicator(.visible)
        }
        .onChange(of: requiredPermissionsMissing, initial: true) { _, isMissing in
            guard isMissing else { return }
            permissionNoticeIsPresented = true
        }
        .interactiveDismissDisabled(recorder.status.isCollectingData)
        .presentationDragIndicator(recorder.status.isCollectingData ? .hidden : .visible)
        .sheet(isPresented: $showFollowRoutePicker) {
            FollowRoutePickerSheet()
        }
        .alert(error?.localizedDescription ?? .init(localized: "error"), isPresented: errorIsPresented) {
            Button("ok") {}
        }
        .alert("recording_discarded_no_distance_title", isPresented: $showDiscardedNoDistanceAlert) {
            Button("ok") {}
        } message: {
            Text("recording_discarded_no_distance_message")
        }
    }

    @ViewBuilder
    private var embeddedTopBar: some View {
        HStack(spacing: .small) {
            if recorder.status.isCollectingData {
                Menu {
                    Button("recording_end", systemImage: "stop.fill") {
                        errorHandledAsyncAction {
                            try await endRecording()
                        }
                    }
                    Button("discard", systemImage: "trash", role: .destructive) {
                        errorHandledAsyncAction {
                            _ = try await recorder.discardRecording()
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                }
                .compatibleRegularGlassEffect(in: .circle)
                .accessibilityLabel("options")
            } else {
                Color.clear
                    .frame(width: 40, height: 40)
            }

            Spacer(minLength: 0)

            topCenterContent()
                .padding(3)
                .compatibleRegularGlassEffect(in: .capsule)

            Spacer(minLength: 0)

            HStack(spacing: .small) {
                if userPreferences.audioCuesMode != .off, let audioCueService {
                    Button {
                        audioCueService.isMuted.toggle()
                    } label: {
                        Image(systemName: audioCueService.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(audioCueService.isMuted ? .secondary : userPreferences.appTheme.accentColor)
                            .frame(width: 40, height: 40)
                    }
                    .compatibleRegularGlassEffect(in: .circle)
                    .accessibilityLabel(audioCueService.isMuted ? "recording_audio_cues_unmute" : "recording_audio_cues_mute")
                }

                if !keepUserCentered {
                    Button {
                        withAnimation {
                            keepUserCentered = true
                        }
                    } label: {
                        Image(systemName: "location.fill.viewfinder")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 40, height: 40)
                    }
                    .compatibleRegularGlassEffect(in: .circle)
                    .accessibilityLabel("center")
                } else if userPreferences.audioCuesMode == .off || audioCueService == nil {
                    Color.clear
                        .frame(width: 40, height: 40)
                }
            }
        }
        .padding(.horizontal, .regular)
        .padding(.top, .small)
    }

    @ViewBuilder
    private var guidedRouteBanner: some View {
        if let guidedRoute = routeStore?.activeGuidedRoute {
            HStack(spacing: .small) {
                Image(systemName: "point.bottomleft.forward.to.point.topright.scurvepath.fill")
                    .foregroundStyle(.tint)
                Text("training_following_route_\(guidedRoute.name)")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("close", systemImage: "xmark.circle.fill") {
                    routeStore?.clearGuidedRoute()
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, .regular)
            .padding(.vertical, .small)
            .compatibleRegularGlassEffect(in: .capsule)
            .padding(.horizontal, .regular)
            .padding(.top, .small)
        }
    }

    @ViewBuilder
    private func finishedWorkoutCard() -> some View {
        ZStack {
            if finishedWorkoutID != nil {
                SavedWorkoutNotice(
                    open: openFinishedWorkout,
                    delete: deleteFinishedWorkout,
                    dismiss: dismissFinishedWorkoutNotice
                )
                .padding(.regular)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: finishedWorkoutID)
        .task(id: finishedWorkoutID) {
            guard finishedWorkoutID != nil else { return }
            do {
                try await Task.sleep(for: .seconds(10))
                dismissFinishedWorkoutNotice()
            } catch {}
        }

    }

    @ViewBuilder
    private func informationCard() -> some View {
        let isCompactVertical = verticalSizeClass == .compact
        let verticalPadding: Spacing = if #available(iOS 26, *), !isCompactVertical { .large } else { .regular }
        let recordingButtonPadding: Spacing? = if #available(iOS 26, *), !isCompactVertical { .small } else { .none }
        VStack(spacing: isCompactVertical ? .small : .regular) {
            HStack(spacing: .regular) {
                Menu {
                    Picker("recording_workout_type", selection: workoutTypeBinding) {
                        ForEach(WorkoutType.allCases, id: \.rawValue) { type in
                            Text(type.description).tag(type)
                        }
                    }
                } label: {
                    HStack(spacing: .extraSmall) {
                        Text(recorder.workoutType.description).font(.title)
                        Image(systemName: "chevron.down").font(.headline)
                    }
                }
                .layoutPriority(1)
                .buttonStyle(.plain)
                Spacer()
                Button {
                    showFollowRoutePicker = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "point.bottomleft.forward.to.point.topright.scurvepath.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(userPreferences.appTheme.accentColor)
                        if let guidedRoute = routeStore?.activeGuidedRoute {
                            Text(guidedRoute.name)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                        } else {
                            Text("training_follow_route")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .compatibleRegularGlassEffect(in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .lineLimit(1)
            .bold()
            
            LazyVGrid(columns: [.init(), .init()], alignment: .leading, spacing: .regular) {
                WorkoutMetricLabeledContent(
                    verbatim: WorkoutMetric.distance.description,
                    metricValue: .longDistanceMeasurement(recorder.distance)
                )
                WorkoutMetricLabeledContent(
                    verbatim: WorkoutMetric.activeDuration.description,
                    metricValue: duration
                )
                if userPreferences.liveSpeedDisplayMode.showsSpeed(for: recorder.workoutType) {
                    WorkoutMetricLabeledContent(
                        verbatim: .init(localized: "speed"),
                        metricValue: .speedMeasurement(recorder.speed)
                    )
                } else {
                    WorkoutMetricLabeledContent(
                        verbatim: WorkoutMetric.pace.description,
                        metricValue: .paceMeasurement(recorder.speed)
                    )
                }
                WorkoutMetricLabeledContent(
                    verbatim: WorkoutMetric.energy.description,
                    metricValue: .energyMeasurement(recorder.energy)
                )
            }
            .monospacedDigit()
            .labeledContentStyle(.metric)

            if let bluetoothManager,
               bluetoothManager.currentHeartRate != nil || bluetoothManager.currentCadence != nil {
                HStack(spacing: .regular) {
                    if let heartRate = bluetoothManager.currentHeartRate {
                        Label("\(heartRate) BPM", systemImage: "heart.fill")
                            .foregroundStyle(.red)
                    }
                    if let cadence = bluetoothManager.currentCadence {
                        Label("\(cadence) RPM", systemImage: "metronome.fill")
                            .foregroundStyle(userPreferences.appTheme.accentColor)
                    }
                    Spacer(minLength: 0)
                }
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            }

            RecordingButtons(
                isRecording: recorder.status.isCollectingData,
                isPaused: recorder.status == .paused(manual: true),
                startAction: startAction,
                endAction: endAction,
                pauseAction: pauseAction,
                resumeAction: resumeAction
            )
            .padding(recordingButtonPadding?.rawValue ?? .zero)
        }
        .padding(.horizontal, .large)
        .padding(.vertical, verticalPadding)
        .modifier(RecordingCardBackgroundModifier(isEmbeddedInTab: isEmbeddedInTab))
        .frame(maxWidth: horizontalSizeClass == .regular || verticalSizeClass == .compact ? 520 : .infinity)
        .padding(.horizontal, isEmbeddedInTab ? Spacing.small.rawValue : 0)
        .padding(.bottom, isEmbeddedInTab ? Spacing.small.rawValue : 0)
    }
    
    @ToolbarContentBuilder
    private func toolbarContent() -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if userPreferences.audioCuesMode != .off, let audioCueService {
                Button {
                    audioCueService.isMuted.toggle()
                } label: {
                    Label(
                        audioCueService.isMuted ? "recording_audio_cues_unmute" : "recording_audio_cues_mute",
                        systemImage: audioCueService.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                    )
                    .labelStyle(.iconOnly)
                }
                .tint(audioCueService.isMuted ? .secondary : userPreferences.appTheme.accentColor)
            }
            if !keepUserCentered {
                if isEmbeddedInTab {
                    keepUserCenteredButton
                        .labelStyle(.iconOnly)
                } else {
                    keepUserCenteredButton
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        if isEmbeddedInTab {
            if recorder.status.isCollectingData {
                ToolbarItem(placement: .cancellationAction) {
                    Menu {
                        Button("recording_end", systemImage: "stop.fill") {
                            errorHandledAsyncAction {
                                try await endRecording()
                            }
                        }
                        Button("discard", systemImage: "trash", role: .destructive) {
                            errorHandledAsyncAction {
                                _ = try await recorder.discardRecording()
                            }
                        }
                    } label: {
                        Label("options", systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly)
                    }
                }
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                if recorder.status.isCollectingData {
                    Menu {
                        Button("recording_minimize", systemImage: "arrow.down.right.and.arrow.up.left", action: dismiss.callAsFunction)
                        Button("recording_end", systemImage: "stop.fill") {
                            errorHandledAsyncAction {
                                try await endRecording()
                                dismiss()
                            }
                        }
                        Button("discard", systemImage: "trash", role: .destructive) {
                            errorHandledAsyncAction {
                                _ = try await recorder.discardRecording()
                                dismiss()
                            }
                        }
                    } label: {
                        closeButton
                    }
                } else {
                    closeButton
                }
            }
        }
    }
    
    @ViewBuilder private var keepUserCenteredButton: some View {
        let button = Button {
            withAnimation {
                keepUserCentered = true
            }
        } label: {
            Label("center", systemImage: "location.fill.viewfinder")
                .font(.headline)
        }
        if #available(iOS 26.0, *) {
            button.tint(.primary)
        } else {
            button
                .buttonStyle(.bordered)
                .symbolRenderingMode(.hierarchical)
        }
    }
    
    @ViewBuilder private var closeButton: some View {
        let button = Button("close", systemImage: "xmark", action: dismiss.callAsFunction)
            .labelStyle(.iconOnly)
        if #available(iOS 26.0, *) {
            button.tint(.primary)
        } else {
            button
        }
    }
    
    // MARK: Actions
    
    private func errorHandledAsyncAction(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                self.error = error
            }
        }
    }
    
    private func dismissPermissionNotice() {
        withAnimation {
            permissionNoticeIsPresented = false
        }
    }

    private func startAction() {
        errorHandledAsyncAction { try await recorder.startRecording() }
    }
    
    private func endAction() {
        errorHandledAsyncAction(endRecording)
    }
    
    private func endRecording() async throws {
        guard let workoutID = try await recorder.endRecording()?.id else {
            showDiscardedNoDistanceAlert = true
            return
        }
        if userPreferences.openWorkoutAfterRecording {
            router.open([WorkoutDetailRoute(id: workoutID)])
        } else {
            finishedWorkoutID = workoutID
        }
        guard let count = try? modelContext.nativeWorkoutCount() else { return }
        guard count > reviewRequestWorkoutThreshold else { return }
        requestReview()
    }
    
    private func pauseAction() {
        errorHandledAsyncAction { try await recorder.pauseRecording() }
    }
    
    private func resumeAction() {
        errorHandledAsyncAction { try await recorder.resumeRecording() }
    }

    private func openFinishedWorkout() {
        guard let finishedWorkoutID else { return }
        dismissFinishedWorkoutNotice()
        router.open([WorkoutDetailRoute(id: finishedWorkoutID)])
    }

    private func deleteFinishedWorkout() {
        guard let finishedWorkoutID else { return }
        dismissFinishedWorkoutNotice()
        errorHandledAsyncAction {
            try await core.delete(workoutWithIdentifier: finishedWorkoutID)
        }
    }

    private func dismissFinishedWorkoutNotice() {
        finishedWorkoutID = nil
        // SHOW RATING HERE?
    }
}

private struct RecordingBottomCardModifier<CardContent: View>: ViewModifier {
    let isEmbeddedInTab: Bool
    @ViewBuilder let cardContent: () -> CardContent

    func body(content: Content) -> some View {
        if isEmbeddedInTab {
            content
                .overlay(alignment: .bottom) {
                    cardContent()
                }
        } else {
            content
                .safeAreaInset(edge: .bottom, content: cardContent)
                .ignoresBottomSafeAreaOnIOS26OrLater()
        }
    }
}

private struct RecordingCardBackgroundModifier: ViewModifier {
    let isEmbeddedInTab: Bool

    func body(content: Content) -> some View {
        if isEmbeddedInTab {
            content
                .compatibleRegularGlassEffect(in: .rect(cornerRadius: .large))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        } else {
            content.background { MapOverlayBackground() }
        }
    }
}
