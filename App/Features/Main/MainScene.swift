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

struct MainScene: View {

    @Environment(OutRunCore.self) private var core
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    private var healthSyncService: HealthSyncService? { core.syncService(HealthSyncService.self) }

    var body: some View {
        @Bindable var root = router.root
        TabView(selection: $root.selection) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                Tab(tab.titleKey, systemImage: tab.systemImage, value: tab.eraseToAnyRoute()) {
                    RouterHost(node: router.root.branch(for: tab)) {
                        RouteContentView(route: tab, context: .init(presentation: .selection))
                    }
                }
            }
        }
        .onAppear {
            if router.root.selection == nil {
                router.route(MainTab.home)
            }
            if core.recorder?.status == .recording {
                router.route(MainTab.training)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await healthSyncService?.refreshAuthorizationStatus()
        }
    }
}
