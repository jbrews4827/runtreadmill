import CoreBluetooth
import Foundation
import Observation

struct DiscoveredHeartRateDevice: Identifiable, Hashable {
    let id: UUID
    let name: String
    let rssi: Int
}

enum HeartRateConnectionState: Equatable {
    case bluetoothUnavailable
    case bluetoothOff
    case unauthorized
    case idle
    case scanning
    case connecting
    case connected
    case reconnecting
}

@Observable
final class HeartRateBluetoothManager: NSObject {
    private static let heartRateServiceUUID = CBUUID(string: "180D")
    private static let heartRateMeasurementUUID = CBUUID(string: "2A37")
    private static let savedDeviceIDKey = "savedHeartRateDeviceID"
    private static let savedDeviceNameKey = "savedHeartRateDeviceName"

    var connectionState: HeartRateConnectionState = .idle
    var connectedDeviceName: String?
    var heartRate: Int?
    var lastHeartRateReceivedAt: Date?
    var discoveredDevices: [DiscoveredHeartRateDevice] = []
    var statusMessage: String = "심박계를 연결해 주세요."
    var isShowingConnectionMenu = false

    private var centralManager: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var savedDeviceID: UUID?
    private var savedDeviceName: String?
    private var shouldAutoReconnect = false
    private var reconnectWorkItem: DispatchWorkItem?
    private var reconnectTimeoutWorkItem: DispatchWorkItem?

    var hasActiveConnection: Bool {
        connectionState == .connected || connectionState == .connecting || connectionState == .reconnecting
    }

    func isReceivingHeartRate(at date: Date = Date()) -> Bool {
        guard let lastHeartRateReceivedAt else { return false }
        return date.timeIntervalSince(lastHeartRateReceivedAt) < 3
    }

    private func clearHeartRate() {
        heartRate = nil
        lastHeartRateReceivedAt = nil
    }

    override init() {
        super.init()
        loadSavedDevice()
        centralManager = CBCentralManager(delegate: self, queue: .main)
        if savedDeviceID != nil {
            connectionState = .reconnecting
            connectedDeviceName = savedDeviceName
            statusMessage = "저장된 심박계에 연결하는 중..."
            shouldAutoReconnect = true
        } else {
            isShowingConnectionMenu = true
        }
    }

    func startScanning() {
        guard centralManager.state == .poweredOn else {
            updateStateForBluetooth()
            return
        }

        discoveredDevices = []
        discoveredPeripherals = [:]
        connectionState = hasActiveConnection && connectionState != .scanning ? connectionState : .scanning
        if connectionState == .scanning {
            statusMessage = "주변 심박계를 찾는 중..."
        }

        centralManager.scanForPeripherals(
            withServices: [Self.heartRateServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func stopScanning() {
        centralManager.stopScan()
        if connectionState == .scanning {
            connectionState = savedDeviceID == nil ? .idle : connectionState
        }
    }

    func connect(to device: DiscoveredHeartRateDevice) {
        guard let peripheral = discoveredPeripherals[device.id] else { return }
        connect(to: peripheral, displayName: device.name)
    }

    func disconnect() {
        shouldAutoReconnect = false
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        reconnectTimeoutWorkItem?.cancel()
        reconnectTimeoutWorkItem = nil
        stopScanning()

        if let peripheral = connectedPeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }

        connectedPeripheral = nil
        clearHeartRate()
        connectedDeviceName = nil
        connectionState = .idle
        statusMessage = "연결이 해제되었습니다."
        isShowingConnectionMenu = true
        startScanning()
    }

    func openConnectionMenu() {
        isShowingConnectionMenu = true
        startScanning()
    }

    private func loadSavedDevice() {
        if let idString = UserDefaults.standard.string(forKey: Self.savedDeviceIDKey) {
            savedDeviceID = UUID(uuidString: idString)
        }
        savedDeviceName = UserDefaults.standard.string(forKey: Self.savedDeviceNameKey)
    }

    private func saveDevice(id: UUID, name: String) {
        savedDeviceID = id
        savedDeviceName = name
        UserDefaults.standard.set(id.uuidString, forKey: Self.savedDeviceIDKey)
        UserDefaults.standard.set(name, forKey: Self.savedDeviceNameKey)
    }

    private func connect(to peripheral: CBPeripheral, displayName: String) {
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        reconnectTimeoutWorkItem?.cancel()
        reconnectTimeoutWorkItem = nil
        stopScanning()

        if let current = connectedPeripheral, current.identifier != peripheral.identifier {
            centralManager.cancelPeripheralConnection(current)
        }

        connectedPeripheral = peripheral
        peripheral.delegate = self
        connectedDeviceName = displayName
        clearHeartRate()
        shouldAutoReconnect = true
        connectionState = savedDeviceID == peripheral.identifier ? .reconnecting : .connecting
        statusMessage = "\(displayName)에 연결하는 중..."
        isShowingConnectionMenu = false
        centralManager.connect(peripheral, options: nil)
        scheduleReconnectTimeout()
    }

    private func attemptAutoReconnect() {
        guard shouldAutoReconnect, let savedDeviceID else {
            if savedDeviceID == nil {
                isShowingConnectionMenu = true
                startScanning()
            }
            return
        }

        connectionState = .reconnecting
        connectedDeviceName = savedDeviceName
        statusMessage = "저장된 심박계에 연결하는 중..."

        let retrieved = centralManager.retrievePeripherals(withIdentifiers: [savedDeviceID])
        if let peripheral = retrieved.first {
            connect(to: peripheral, displayName: savedDeviceName ?? peripheral.name ?? "심박계")
            return
        }

        startScanning()
        connectionState = .reconnecting
        statusMessage = "저장된 심박계를 찾는 중..."
        scheduleReconnectTimeout()
    }

    private func scheduleReconnectTimeout() {
        reconnectTimeoutWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.connectionState == .reconnecting || self.connectionState == .connecting,
                  self.connectedPeripheral?.state != .connected else { return }
            self.connectionState = .idle
            self.statusMessage = "심박계를 찾지 못했습니다. 목록에서 선택해 주세요."
            self.isShowingConnectionMenu = true
            self.startScanning()
        }
        reconnectTimeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: workItem)
    }

    private func scheduleReconnect() {
        guard shouldAutoReconnect, savedDeviceID != nil else { return }
        reconnectWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.attemptAutoReconnect()
        }
        reconnectWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: workItem)
    }

    private func updateStateForBluetooth() {
        switch centralManager.state {
        case .poweredOn:
            if shouldAutoReconnect, savedDeviceID != nil, connectedPeripheral?.state != .connected {
                attemptAutoReconnect()
            } else if !hasActiveConnection {
                isShowingConnectionMenu = true
                startScanning()
            }
        case .poweredOff:
            connectionState = .bluetoothOff
            statusMessage = "블루투스가 꺼져 있습니다."
            clearHeartRate()
        case .unauthorized:
            connectionState = .unauthorized
            statusMessage = "블루투스 권한이 필요합니다."
            clearHeartRate()
        case .unsupported:
            connectionState = .bluetoothUnavailable
            statusMessage = "이 기기는 블루투스를 지원하지 않습니다."
            clearHeartRate()
        case .resetting, .unknown:
            connectionState = .idle
            statusMessage = "블루투스 상태를 확인하는 중..."
        @unknown default:
            connectionState = .idle
            statusMessage = "블루투스 상태를 확인할 수 없습니다."
        }
    }

    private func parseHeartRate(from data: Data) -> Int? {
        guard data.count >= 2 else { return nil }
        let flags = data[0]
        let isUInt16 = (flags & 0x01) != 0
        if isUInt16 {
            guard data.count >= 3 else { return nil }
            let value = UInt16(data[1]) | (UInt16(data[2]) << 8)
            return Int(value)
        }
        return Int(data[1])
    }

    private func displayName(for peripheral: CBPeripheral, advertisementData: [String: Any]?) -> String {
        if let advertisedName = advertisementData?[CBAdvertisementDataLocalNameKey] as? String, !advertisedName.isEmpty {
            return advertisedName
        }
        if let name = peripheral.name, !name.isEmpty {
            return name
        }
        return "심박계"
    }
}

extension HeartRateBluetoothManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            self.updateStateForBluetooth()
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        Task { @MainActor in
            let name = self.displayName(for: peripheral, advertisementData: advertisementData)
            self.discoveredPeripherals[peripheral.identifier] = peripheral

            let device = DiscoveredHeartRateDevice(
                id: peripheral.identifier,
                name: name,
                rssi: RSSI.intValue
            )

            if let index = self.discoveredDevices.firstIndex(where: { $0.id == device.id }) {
                self.discoveredDevices[index] = device
            } else {
                self.discoveredDevices.append(device)
            }

            self.discoveredDevices.sort { $0.rssi > $1.rssi }

            if self.shouldAutoReconnect, peripheral.identifier == self.savedDeviceID {
                self.connect(to: peripheral, displayName: self.savedDeviceName ?? name)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.connectedPeripheral = peripheral
            peripheral.delegate = self
            self.reconnectTimeoutWorkItem?.cancel()
            self.reconnectTimeoutWorkItem = nil
            self.connectionState = .connected
            self.connectedDeviceName = self.connectedDeviceName ?? peripheral.name ?? "심박계"
            self.statusMessage = "연결됨"
            self.isShowingConnectionMenu = false
            self.saveDevice(id: peripheral.identifier, name: self.connectedDeviceName ?? "심박계")
            peripheral.discoverServices([Self.heartRateServiceUUID])
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            self.clearHeartRate()
            if self.shouldAutoReconnect, peripheral.identifier == self.savedDeviceID {
                self.connectionState = .reconnecting
                self.statusMessage = "연결에 실패했습니다. 다시 시도합니다."
                self.scheduleReconnect()
            } else {
                self.connectionState = .idle
                self.statusMessage = "연결에 실패했습니다. 다시 선택해 주세요."
                self.isShowingConnectionMenu = true
                self.startScanning()
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            self.clearHeartRate()
            self.connectedPeripheral = nil

            if self.shouldAutoReconnect, peripheral.identifier == self.savedDeviceID {
                self.connectionState = .reconnecting
                self.statusMessage = "연결이 끊어졌습니다. 다시 연결하는 중..."
                self.scheduleReconnect()
            } else {
                self.connectionState = .idle
                self.connectedDeviceName = nil
                self.statusMessage = "연결이 해제되었습니다."
                self.isShowingConnectionMenu = true
                self.startScanning()
            }
        }
    }
}

extension HeartRateBluetoothManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard error == nil, let services = peripheral.services else {
                self.statusMessage = "심박 서비스를 찾지 못했습니다."
                return
            }

            for service in services where service.uuid == Self.heartRateServiceUUID {
                peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        Task { @MainActor in
            guard error == nil, let characteristics = service.characteristics else {
                self.statusMessage = "심박 특성을 찾지 못했습니다."
                return
            }

            for characteristic in characteristics where characteristic.uuid == Self.heartRateMeasurementUUID {
                peripheral.setNotifyValue(true, for: characteristic)
                if characteristic.properties.contains(.read) {
                    peripheral.readValue(for: characteristic)
                }
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        Task { @MainActor in
            guard error == nil,
                  characteristic.uuid == Self.heartRateMeasurementUUID,
                  let data = characteristic.value,
                  let bpm = self.parseHeartRate(from: data) else {
                return
            }
            self.heartRate = bpm
            self.lastHeartRateReceivedAt = Date()
            self.statusMessage = "연결됨"
        }
    }
}
