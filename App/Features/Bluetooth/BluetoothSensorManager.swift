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
import Foundation
import OSLog
import OutRunCore
import Perception

@Observable
@MainActor
final class BluetoothSensorManager: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {

    struct SavedSensor: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        var name: String
    }

    struct DiscoveredSensor: Identifiable, Equatable {
        let id: UUID
        let name: String
        let rssi: Int
        let supportsHeartRate: Bool
        let supportsCadence: Bool
    }

    nonisolated private static var heartRateServiceUUID: CBUUID { CBUUID(string: "180D") }
    nonisolated private static var heartRateMeasurementUUID: CBUUID { CBUUID(string: "2A37") }
    nonisolated private static var cscServiceUUID: CBUUID { CBUUID(string: "1816") }
    nonisolated private static var cscMeasurementUUID: CBUUID { CBUUID(string: "2A5B") }
    nonisolated private static var rscServiceUUID: CBUUID { CBUUID(string: "1814") }
    nonisolated private static var rscMeasurementUUID: CBUUID { CBUUID(string: "2A53") }

    private static let savedSensorsDefaultsKey = "com.agnoss.pacetrack.bluetooth.savedSensors"

    private let logger = Logger(category: "BluetoothSensorManager")
    @ObservationIgnored private let core: OutRunCore
    @ObservationIgnored private var centralManager: CBCentralManager?
    /// Strong references to peripherals the app connects to. CoreBluetooth does not retain peripherals itself and cancels
    /// connections to peripherals that get deallocated ("API MISUSE: Cancelling connection for unused peripheral").
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    /// Whether a scan was requested before Bluetooth was powered on, so it can be started once it is.
    @ObservationIgnored private var wantsToScan = false
    @ObservationIgnored private var statusObservationTask: Task<Void, Never>?
    @ObservationIgnored private var lastCrankState: [UUID: (revs: UInt16, time: UInt16)] = [:]
    @ObservationIgnored private var lastRecordedHeartRateDate: Date = .distantPast

    private(set) var authorizationState: CBManagerState = .unknown
    private(set) var isScanning: Bool = false
    private(set) var discoveredSensors: [DiscoveredSensor] = []
    private(set) var connectedSensorIDs: Set<UUID> = []
    private(set) var savedSensors: [SavedSensor] = []
    private(set) var currentHeartRate: UInt8?
    private(set) var currentCadence: Int?

    init(core: OutRunCore) {
        self.core = core
        super.init()
        loadSavedSensors()
        if !savedSensors.isEmpty {
            ensureCentralInitialized()
        }
        observeRecorderStatus()
    }

    func startScanning() {
        ensureCentralInitialized()
        wantsToScan = true
        guard centralManager?.state == .poweredOn else { return }
        discoveredSensors.removeAll()
        centralManager?.scanForPeripherals(
            withServices: [Self.heartRateServiceUUID, Self.cscServiceUUID, Self.rscServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        isScanning = true
    }

    func stopScanning() {
        wantsToScan = false
        centralManager?.stopScan()
        isScanning = false
    }

    func connect(sensorID: UUID, name: String? = nil) {
        ensureCentralInitialized()
        rememberSensor(id: sensorID, name: name)
        guard let centralManager, centralManager.state == .poweredOn else { return }
        if let peripheral = peripherals[sensorID] ?? centralManager.retrievePeripherals(withIdentifiers: [sensorID]).first {
            connect(peripheral, using: centralManager)
        }
    }

    func disconnect(sensorID: UUID) {
        if let peripheral = peripherals.removeValue(forKey: sensorID)
            ?? centralManager?.retrievePeripherals(withIdentifiers: [sensorID]).first {
            centralManager?.cancelPeripheralConnection(peripheral)
        }
        connectedSensorIDs.remove(sensorID)
    }

    func forgetSensor(sensorID: UUID) {
        savedSensors.removeAll { $0.id == sensorID }
        persistSavedSensors()
        disconnect(sensorID: sensorID)
    }

    func isConnected(_ sensorID: UUID) -> Bool {
        connectedSensorIDs.contains(sensorID)
    }

    func sensorName(for id: UUID) -> String {
        savedSensors.first(where: { $0.id == id })?.name
            ?? discoveredSensors.first(where: { $0.id == id })?.name
            ?? String(localized: "bluetooth_unknown_sensor")
    }

    // MARK: Private Setup & Persistence

    private func ensureCentralInitialized() {
        guard centralManager == nil else { return }
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    private func observeRecorderStatus() {
        let statusStream = Perceptions { [core] in
            core.recorder?.status
        }
        statusObservationTask = Task { [weak self] in
            for await status in statusStream where !Task.isCancelled {
                guard let self, let status else { continue }
                if status.isCollectingData, !self.savedSensors.isEmpty {
                    self.reconnectSavedSensors()
                }
            }
        }
    }

    private func reconnectSavedSensors() {
        ensureCentralInitialized()
        guard let centralManager, centralManager.state == .poweredOn else { return }
        let ids = savedSensors.map(\.id)
        let retrieved = centralManager.retrievePeripherals(withIdentifiers: ids)
        for peripheral in retrieved {
            if peripheral.state != .connected && peripheral.state != .connecting {
                connect(peripheral, using: centralManager)
            } else {
                peripherals[peripheral.identifier] = peripheral
            }
        }
    }

    /// Connects to the peripheral and keeps a strong reference to it for the lifetime of the connection. A pending connection
    /// attempt does not time out, so it also completes once a sensor that is out of range or switched off comes back.
    private func connect(_ peripheral: CBPeripheral, using centralManager: CBCentralManager) {
        peripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        centralManager.connect(peripheral, options: nil)
    }

    private func rememberSensor(id: UUID, name: String?) {
        let resolvedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = (resolvedName?.isEmpty == false ? resolvedName : nil) ?? String(localized: "bluetooth_unknown_sensor")
        if let idx = savedSensors.firstIndex(where: { $0.id == id }) {
            if savedSensors[idx].name != displayName, displayName != String(localized: "bluetooth_unknown_sensor") {
                savedSensors[idx].name = displayName
                persistSavedSensors()
            }
        } else {
            savedSensors.append(SavedSensor(id: id, name: displayName))
            persistSavedSensors()
        }
    }

    private func loadSavedSensors() {
        guard let data = UserDefaults.standard.data(forKey: Self.savedSensorsDefaultsKey),
              let decoded = try? JSONDecoder().decode([SavedSensor].self, from: data)
        else { return }
        savedSensors = decoded
    }

    private func persistSavedSensors() {
        guard let encoded = try? JSONEncoder().encode(savedSensors) else { return }
        UserDefaults.standard.set(encoded, forKey: Self.savedSensorsDefaultsKey)
    }

    // MARK: CBCentralManagerDelegate

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.authorizationState = state
            if state == .poweredOn {
                if !self.savedSensors.isEmpty {
                    self.reconnectSavedSensors()
                }
                if self.wantsToScan, !self.isScanning {
                    self.startScanning()
                }
            } else {
                self.isScanning = false
                // Peripheral objects are invalidated when Bluetooth turns off or resets; they are retrieved again on power on.
                self.peripherals.removeAll()
                self.connectedSensorIDs.removeAll()
                self.currentHeartRate = nil
                self.currentCadence = nil
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let peripheralID = peripheral.identifier
        let supportsHR = services.contains(Self.heartRateServiceUUID)
        let supportsCadence = services.contains(Self.cscServiceUUID) || services.contains(Self.rscServiceUUID)
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let rssiValue = RSSI.intValue

        Task { @MainActor [weak self] in
            guard let self else { return }
            let name = advertisedName ?? String(localized: "bluetooth_unknown_sensor")
            let entry = DiscoveredSensor(
                id: peripheralID,
                name: name,
                rssi: rssiValue,
                supportsHeartRate: supportsHR || !supportsCadence,
                supportsCadence: supportsCadence
            )
            if let idx = self.discoveredSensors.firstIndex(where: { $0.id == entry.id }) {
                self.discoveredSensors[idx] = entry
            } else {
                self.discoveredSensors.append(entry)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier
        let name = peripheral.name
        peripheral.delegate = self
        peripheral.discoverServices([Self.heartRateServiceUUID, Self.cscServiceUUID, Self.rscServiceUUID])
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.connectedSensorIDs.insert(id)
            self.rememberSensor(id: id, name: name)
            self.logger.info("Connected to Bluetooth sensor: \(name ?? id.uuidString)")
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier
        // `error` is nil when the disconnect was requested via `cancelPeripheralConnection`, and set when the link was lost
        // (sensor out of range, battery, etc.).
        let wasUnexpected = error != nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.connectedSensorIDs.remove(id)
            self.lastCrankState.removeValue(forKey: id)
            if self.connectedSensorIDs.isEmpty {
                self.currentHeartRate = nil
                self.currentCadence = nil
            }
            if wasUnexpected {
                self.reconnectAfterUnexpectedDisconnect(sensorID: id)
            }
        }
    }

    /// Queues a new connection attempt for a saved sensor that dropped out, so it reconnects as soon as it is back in range.
    private func reconnectAfterUnexpectedDisconnect(sensorID: UUID) {
        guard savedSensors.contains(where: { $0.id == sensorID }),
              let centralManager, centralManager.state == .poweredOn,
              let peripheral = peripherals[sensorID]
        else { return }
        logger.info("Bluetooth sensor \(sensorID.uuidString) disconnected unexpectedly, reconnecting.")
        connect(peripheral, using: centralManager)
    }

    // MARK: CBPeripheralDelegate

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        for service in services {
            switch service.uuid {
            case Self.heartRateServiceUUID:
                peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
            case Self.cscServiceUUID:
                peripheral.discoverCharacteristics([Self.cscMeasurementUUID], for: service)
            case Self.rscServiceUUID:
                peripheral.discoverCharacteristics([Self.rscMeasurementUUID], for: service)
            default:
                break
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard error == nil, let characteristics = service.characteristics else { return }
        for characteristic in characteristics where
            characteristic.uuid == Self.heartRateMeasurementUUID ||
            characteristic.uuid == Self.cscMeasurementUUID ||
            characteristic.uuid == Self.rscMeasurementUUID {
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let data = characteristic.value else { return }
        let peripheralID = peripheral.identifier
        let characteristicUUIDString = characteristic.uuid.uuidString
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch characteristicUUIDString {
            case Self.heartRateMeasurementUUID.uuidString:
                if let bpm = Self.parseHeartRate(from: data) {
                    self.currentHeartRate = bpm
                    self.persistHeartRateSampleIfRecording(bpm)
                } else {
                    // No skin contact or an invalid reading: stop showing a stale value instead of recording a bogus one.
                    self.currentHeartRate = nil
                }
            case Self.cscMeasurementUUID.uuidString:
                if let rpm = self.parseCSCCadence(from: data, peripheralID: peripheralID) {
                    self.currentCadence = rpm
                }
            case Self.rscMeasurementUUID.uuidString:
                if let spm = Self.parseRSCCadence(from: data) {
                    self.currentCadence = spm
                }
            default:
                break
            }
        }
    }

    private func persistHeartRateSampleIfRecording(_ bpm: UInt8) {
        guard core.recorder?.status == .recording else { return }
        let now = Date.now
        guard now.timeIntervalSince(lastRecordedHeartRateDate) >= 1.0 else { return }
        lastRecordedHeartRateDate = now
        let recorder = core.recorder
        Task {
            await recorder?.recordHeartRateSample(bpm, at: now)
        }
    }

    // MARK: BLE GATT Parsing

    /// Parses a Heart Rate Measurement (0x2A37) value.
    /// - returns: The heart rate in bpm, or `nil` if the packet is malformed, the sensor reports that it supports contact
    ///   detection but has no skin contact, or the reported value is 0 (which straps commonly send without contact).
    static func parseHeartRate(from data: Data) -> UInt8? {
        guard data.count >= 2 else { return nil }
        let flags = data[data.startIndex]
        let is16Bit = (flags & 0x01) != 0
        let contactDetected = (flags & 0x02) != 0
        let contactSupported = (flags & 0x04) != 0
        guard !contactSupported || contactDetected else { return nil }
        let bpm: UInt8
        if is16Bit {
            guard data.count >= 3 else { return nil }
            let raw = UInt16(data[data.startIndex + 1]) | (UInt16(data[data.startIndex + 2]) << 8)
            bpm = UInt8(min(raw, UInt16(UInt8.max)))
        } else {
            bpm = data[data.startIndex + 1]
        }
        return bpm > 0 ? bpm : nil
    }

    private func parseCSCCadence(from data: Data, peripheralID: UUID) -> Int? {
        guard !data.isEmpty else { return nil }
        let flags = data[data.startIndex]
        let hasWheel = (flags & 0x01) != 0
        let hasCrank = (flags & 0x02) != 0
        guard hasCrank else { return nil }
        let crankOffset = 1 + (hasWheel ? 6 : 0)
        guard data.count >= crankOffset + 4 else { return nil }
        let base = data.startIndex + crankOffset
        let cumulativeCranks = UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
        let lastEventTime = UInt16(data[base + 2]) | (UInt16(data[base + 3]) << 8)

        defer { lastCrankState[peripheralID] = (cumulativeCranks, lastEventTime) }
        guard let prev = lastCrankState[peripheralID] else { return nil }
        let deltaRevs = cumulativeCranks &- prev.revs
        let deltaTimeTicks = lastEventTime &- prev.time
        guard deltaTimeTicks > 0 else { return deltaRevs == 0 ? 0 : nil }
        let seconds = Double(deltaTimeTicks) / 1024.0
        let rpm = (Double(deltaRevs) / seconds) * 60.0
        return max(0, min(250, Int(rpm.rounded())))
    }

    static func parseRSCCadence(from data: Data) -> Int? {
        guard data.count >= 4 else { return nil }
        return Int(data[data.startIndex + 3])
    }
}
