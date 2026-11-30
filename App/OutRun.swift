//
// OutRun
// Copyright (C) 2020 Tim Fraedrich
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

import AppIntents
import OSLog
import OutRunCore
import SwiftData
import SwiftUI
import TFRouting
import UIKit

@main
struct OutRun: App {

    static nonisolated let identifier = "de.tadris.OutRun"
    private static let logger = Logger(category: "AppLifecycle")

    @UIApplicationDelegateAdaptor(PaceTrackAppDelegate.self) private var appDelegate

    @State private var core: OutRunCore
    @State private var backupService: BackupService
    @State private var liveActivityService: WorkoutLiveActivityService
    @State private var audioCueService: AudioCueService
    @State private var bluetoothManager: BluetoothSensorManager
    @State private var actionCoordinator: WorkoutActionCoordinator
    @State private var routeStore: PlannedRouteStore
    @State private var mainRouter: Router
    @State private var showLegacyMigrationView: Bool

    private var shouldKeepScreenOn: Bool {
        core.recorder?.status.isCollectingData == true
            && core.userPreferences?.keepScreenOnDuringRecording == true
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if showLegacyMigrationView {
                    LegacyMigrationView {
                        showLegacyMigrationView = false
                    }
                } else {
                    ZStack {
                        Rectangle().fill(.background).ignoresSafeArea()
                        switch core.status {
                        case .initializing:
                            ProgressView().progressViewStyle(.circular)
                        case .needsSetup:
                            SetupScene()
                        case .initialized:
                            MainScene().environment(mainRouter)
                        case .failed(let error):
                            ErrorNotice(error)
                        }
                    }
                }
            }
            .environment(core)
            .environment(core.recorder)
            .environment(core.userPreferences)
            .environment(backupService)
            .environment(audioCueService)
            .environment(bluetoothManager)
            .environment(routeStore)
            .tint((core.userPreferences?.appTheme ?? .emerald).accentColor)
            .onChange(of: core.userPreferences?.appTheme, initial: true) { _, newTheme in
                AppIconManager.apply(theme: newTheme ?? .emerald)
            }
            .onChange(of: shouldKeepScreenOn, initial: true) { _, keepOn in
                UIApplication.shared.isIdleTimerDisabled = keepOn
            }
            .onOpenURL { url in
                actionCoordinator.handleURL(url)
            }
            .workoutCardStyle(.list)
            .lifecycleLogging()
        }
        .modelContainer(core.modelContainer)
    }

    init() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info?["CFBundleVersion"] as? String ?? "unknown"
        Self.logger.notice("Launching version \(version, privacy: .public) (\(build, privacy: .public)).")
        let config: OutRunCoreConfiguration = .init(
            isStoredInMemoryOnly: false,
            appGroupIdentifier: "group.me.timfraedrich.outrun",
            recordableDataTypes: [.location, .preciseAltitude]
        )
        let core = OutRunCore(config: config, syncServices: [HealthSyncService(), EndurainSyncService()])
        let router = Router(scope: MainRoutingScope())
        router.route(MainTab.home)
        let coordinator = WorkoutActionCoordinator(core: core, router: router)

        self.core = core
        self.backupService = .init(core: core)
        self.liveActivityService = .init(core: core)
        self.audioCueService = .init(core: core)
        self.bluetoothManager = .init(core: core)
        self.actionCoordinator = coordinator
        self.routeStore = .init()
        self.mainRouter = router
        self.showLegacyMigrationView = LegacyMigrationHelper.isLegacyMigrationAppropriate

        PaceTrackAppDelegate.sharedCoordinator = coordinator
        AppDependencyManager.shared.add(dependency: coordinator)

        if showLegacyMigrationView {
            Self.logger.notice("Presenting legacy migration.")
        }
    }
}

@MainActor
final class PaceTrackAppDelegate: NSObject, UIApplicationDelegate {

    static weak var sharedCoordinator: WorkoutActionCoordinator?

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let shortcutItem = options.shortcutItem {
            Task { @MainActor in
                Self.sharedCoordinator?.handleShortcutItem(shortcutItem)
            }
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = PaceTrackSceneDelegate.self
        return configuration
    }
}

@MainActor
final class PaceTrackSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        PaceTrackAppDelegate.sharedCoordinator?.handleShortcutItem(shortcutItem)
        completionHandler(true)
    }
}
