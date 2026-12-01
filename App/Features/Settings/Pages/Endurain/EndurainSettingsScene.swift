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

struct EndurainSettingsScene: View {

    @Environment(OutRunCore.self) private var core

    @State private var serverURL: String = ""
    @State private var authMethod: EndurainAuthMethod = .apiKey
    @State private var apiKey: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var syncMode: SyncMode = .disabled
    @State private var isTestingConnection: Bool = false
    @State private var isSyncingNow: Bool = false
    @State private var statusMessage: String?
    @State private var statusIsError: Bool = false
    @State private var didLoadInitialState: Bool = false

    private var endurainService: EndurainSyncService? {
        core.syncService(EndurainSyncService.self)
    }

    private var usesUnencryptedConnection: Bool {
        guard case .valid(let url) = EndurainSyncService.validateServerURL(serverURL) else { return false }
        return url.scheme?.lowercased() == "http"
    }

    var body: some View {
        if let service = endurainService {
            Form {
                Section {
                    TextField("https://endurain.example.com", text: $serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Picker("endurain_auth_method", selection: $authMethod) {
                        Text("endurain_auth_api_key").tag(EndurainAuthMethod.apiKey)
                        Text("endurain_auth_password").tag(EndurainAuthMethod.password)
                    }

                    if authMethod == .apiKey {
                        SecureField("endurain_api_key_placeholder", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        TextField("endurain_username_placeholder", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("endurain_password_placeholder", text: $password)
                    }
                } header: {
                    Text("endurain_server_section")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("endurain_server_footer")
                        if usesUnencryptedConnection {
                            Label("endurain_http_warning", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }

                Section {
                    Button {
                        testConnection(using: service)
                    } label: {
                        HStack {
                            Text("endurain_test_connection")
                            Spacer()
                            if isTestingConnection {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTestingConnection || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(statusIsError ? .red : .green)
                    }
                }

                Section {
                    Toggle(
                        "endurain_auto_sync",
                        isOn: Binding(
                            get: { syncMode != .disabled },
                            set: { enabled in
                                saveConfiguration(to: service)
                                // Only workouts recorded from now on are uploaded automatically; existing workouts are only
                                // uploaded when the user explicitly uses "Sync Now".
                                let nextMode: SyncMode = enabled ? .enabledFrom(date: .now) : .disabled
                                syncMode = nextMode
                                service.setOutwardSyncMode(nextMode)
                            }
                        )
                    )

                    Button {
                        syncNow(using: service)
                    } label: {
                        HStack {
                            Text("endurain_sync_now")
                            Spacer()
                            if isSyncingNow {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSyncingNow || !service.isConfigured)
                } header: {
                    Text("endurain_sync_section")
                } footer: {
                    Text("endurain_sync_footer")
                }

                if service.isConfigured {
                    Section {
                        Button("endurain_disconnect", role: .destructive) {
                            service.disconnect()
                            serverURL = ""
                            apiKey = ""
                            username = ""
                            password = ""
                            syncMode = .disabled
                            statusMessage = nil
                        }
                    }
                }
            }
            .safeAreaPadding(.top, .regular)
            .navigationTitle("Endurain")
            .onAppear {
                guard !didLoadInitialState else { return }
                didLoadInitialState = true
                serverURL = service.serverURL
                authMethod = service.authMethod
                username = service.username
                apiKey = EndurainKeychain.load(for: .apiKey) ?? ""
                password = EndurainKeychain.load(for: .password) ?? ""
                syncMode = service.cachedOutwardSyncMode
            }
        } else {
            Text("error")
        }
    }

    private func saveConfiguration(to service: EndurainSyncService) {
        service.configure(
            serverURL: serverURL,
            authMethod: authMethod,
            apiKey: apiKey,
            username: username,
            password: password
        )
    }

    private func testConnection(using service: EndurainSyncService) {
        saveConfiguration(to: service)
        isTestingConnection = true
        statusMessage = nil
        Task {
            defer { isTestingConnection = false }
            do {
                try await service.testConnection()
                statusIsError = false
                statusMessage = String(localized: "endurain_connection_success")
            } catch {
                statusIsError = true
                statusMessage = error.localizedDescription
            }
        }
    }

    private func syncNow(using service: EndurainSyncService) {
        saveConfiguration(to: service)
        isSyncingNow = true
        statusMessage = nil
        Task {
            defer { isSyncingNow = false }
            do {
                let workouts = try await core.fetchWorkouts()
                var synced = 0
                var failed = 0
                for workout in workouts where workout.endDate != nil {
                    do {
                        try await core.resync(
                            workoutWithIdentifier: workout.id,
                            withServiceWith: service.identifier,
                            replacingNewerVersion: false
                        )
                        synced += 1
                    } catch SyncError.alreadyUpToDate {
                        continue
                    } catch {
                        failed += 1
                    }
                }
                statusIsError = failed > 0 && synced == 0
                statusMessage = String(localized: "endurain_sync_result_\(synced)_uploaded_\(failed)_failed")
            } catch {
                statusIsError = true
                statusMessage = error.localizedDescription
            }
        }
    }
}
