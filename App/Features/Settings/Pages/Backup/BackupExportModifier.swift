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

private struct BackupExportModifier: ViewModifier {

    private struct SharePayload: Identifiable {
        let id = UUID()
        let directoryURL: URL
        let itemURLs: [URL]
    }

    @Environment(BackupService.self) private var backupService
    @Binding private var process: BackupProcess?
    @Binding private var isPresented: Bool
    @State private var sharePayload: SharePayload?
    private let workoutIds: Set<Workout.ID>?
    private let type: BackupType

    init(workoutIds: Set<Workout.ID>?, type: BackupType, process: Binding<BackupProcess?>, isPresented: Binding<Bool>) {
        self.workoutIds = workoutIds
        self.type = type
        _process = process
        _isPresented = isPresented
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, presented in
                guard presented else { return }
                isPresented = false
                startTemporaryExportAndShare()
            }
            .sheet(item: $sharePayload, onDismiss: cleanupShareDirectory) { payload in
                ShareSheet(items: payload.itemURLs) {
                    sharePayload = nil
                }
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
            }
    }

    private func startTemporaryExportAndShare() {
        Task {
            let exportDirectory = FileManager.default.temporaryDirectory
                .appending(component: "PaceTrackExport-\(UUID().uuidString)", directoryHint: .isDirectory)
            process = .export(progress: .zero)
            do {
                try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
                let (task, progressSequence) = backupService.backup(workoutIds, to: exportDirectory, using: type)
                for try await progress in progressSequence {
                    process = .export(progress: progress)
                }
                let resultURL = try await task.value
                let itemURLs: [URL]
                if resultURL.hasDirectoryPath {
                    itemURLs = try FileManager.default.contentsOfDirectory(
                        at: resultURL,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )
                } else {
                    itemURLs = [resultURL]
                }
                process = nil
                guard !itemURLs.isEmpty else {
                    try? FileManager.default.removeItem(at: exportDirectory)
                    process = .exportFailed(error: BackupServiceError.noDataToBackUp)
                    return
                }
                sharePayload = SharePayload(directoryURL: exportDirectory, itemURLs: itemURLs)
            } catch {
                try? FileManager.default.removeItem(at: exportDirectory)
                process = .exportFailed(error: error)
            }
        }
    }

    private func cleanupShareDirectory() {
        guard let payload = sharePayload else { return }
        sharePayload = nil
        try? FileManager.default.removeItem(at: payload.directoryURL)
    }
}

extension View {

    @ViewBuilder
    func backupExport(
        _ workoutIds: Set<Workout.ID>? = .none,
        of type: BackupType,
        process: Binding<BackupProcess?>,
        pickExportLocation: Binding<Bool>
    ) -> some View {
        modifier(BackupExportModifier(workoutIds: workoutIds, type: type, process: process, isPresented: pickExportLocation))
    }

    @ViewBuilder
    func backupExport(
        _ workoutIds: Set<Workout.ID>? = .none,
        of type: Binding<BackupType?>,
        process: Binding<BackupProcess?>
    ) -> some View {
        let pickExportLocation: Binding<Bool> = .init {
            type.wrappedValue != nil
        } set: { newValue in
            guard !newValue else { return }
            type.wrappedValue = nil
        }
        backupExport(workoutIds, of: type.wrappedValue ?? .model, process: process, pickExportLocation: pickExportLocation)
    }
}
