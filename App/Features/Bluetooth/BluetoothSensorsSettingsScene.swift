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

import CoreBluetooth
import OutRunCore
import SwiftUI

struct BluetoothSensorsSettingsScene: View {

    @Environment(BluetoothSensorManager.self) private var bluetoothManager

    var body: some View {
        List {
            Section {
                if bluetoothManager.authorizationState == .unauthorized {
                    Text("bluetooth_unauthorized_message")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if bluetoothManager.authorizationState == .poweredOff {
                    Text("bluetooth_powered_off_message")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Button {
                    if bluetoothManager.isScanning {
                        bluetoothManager.stopScanning()
                    } else {
                        bluetoothManager.startScanning()
                    }
                } label: {
                    HStack {
                        Label(
                            bluetoothManager.isScanning ? "bluetooth_stop_scan" : "bluetooth_scan_action",
                            systemImage: bluetoothManager.isScanning ? "stop.circle" : "antenna.radiowaves.left.and.right"
                        )
                        Spacer()
                        if bluetoothManager.isScanning {
                            ProgressView()
                        }
                    }
                }
            } footer: {
                Text("bluetooth_sensors_footer")
            }

            if let hr = bluetoothManager.currentHeartRate {
                Section("bluetooth_live_readings") {
                    LabeledContent("workout_metric_average_heart_rate") {
                        Text("\(hr) BPM").monospacedDigit()
                    }
                    if let cadence = bluetoothManager.currentCadence {
                        LabeledContent("bluetooth_cadence") {
                            Text("\(cadence) RPM").monospacedDigit()
                        }
                    }
                }
            } else if let cadence = bluetoothManager.currentCadence {
                Section("bluetooth_live_readings") {
                    LabeledContent("bluetooth_cadence") {
                        Text("\(cadence) RPM").monospacedDigit()
                    }
                }
            }

            if !bluetoothManager.savedSensors.isEmpty {
                Section("bluetooth_saved_sensors") {
                    ForEach(bluetoothManager.savedSensors) { sensor in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sensor.name)
                                    .font(.headline)
                                Text(bluetoothManager.isConnected(sensor.id) ? "bluetooth_status_connected" : "bluetooth_status_disconnected")
                                    .font(.caption)
                                    .foregroundStyle(bluetoothManager.isConnected(sensor.id) ? .green : .secondary)
                            }
                            Spacer()
                            if bluetoothManager.isConnected(sensor.id) {
                                Button("bluetooth_disconnect_action") {
                                    bluetoothManager.disconnect(sensorID: sensor.id)
                                }
                                .buttonStyle(.bordered)
                            } else {
                                Button("bluetooth_connect_action") {
                                    bluetoothManager.connect(sensorID: sensor.id, name: sensor.name)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("delete", role: .destructive) {
                                bluetoothManager.forgetSensor(sensorID: sensor.id)
                            }
                        }
                    }
                }
            }

            let unscannedNew = bluetoothManager.discoveredSensors.filter { discovered in
                !bluetoothManager.savedSensors.contains(where: { $0.id == discovered.id })
            }
            if !unscannedNew.isEmpty {
                Section("bluetooth_discovered_sensors") {
                    ForEach(unscannedNew) { sensor in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sensor.name)
                                    .font(.headline)
                                Text(sensor.supportsCadence ? "bluetooth_type_hr_cadence" : "bluetooth_type_hr")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("bluetooth_connect_action") {
                                bluetoothManager.connect(sensorID: sensor.id, name: sensor.name)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
        .safeAreaPadding(.top, .regular)
        .navigationTitle("bluetooth_sensors")
        .onDisappear {
            bluetoothManager.stopScanning()
        }
    }
}
