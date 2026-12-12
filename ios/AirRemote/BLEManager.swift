import Foundation
import CoreBluetooth
import Combine

enum BLEConnectionState: Equatable {
    case unknown
    case poweredOff
    case unauthorized
    case scanning
    case connecting(String)
    case connected(String)
    case disconnected

    var label: String {
        switch self {
        case .unknown: return "Initializing Bluetooth..."
        case .poweredOff: return "Bluetooth Off"
        case .unauthorized: return "Bluetooth Permission Denied"
        case .scanning: return "Scanning for AirRemote-S3..."
        case .connecting(let name): return "Connecting to \(name)..."
        case .connected(let name): return "Connected: \(name)"
        case .disconnected: return "Disconnected"
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

final class BLEManager: NSObject, ObservableObject {
    @Published private(set) var state: BLEConnectionState = .unknown
    @Published private(set) var rssi: Int?
    @Published private(set) var packetsSent: Int = 0
    @Published private(set) var lastStatusText: String = ""
    @Published private(set) var activeModifiers: HIDModifier = []

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var commandChar: CBCharacteristic?
    private var statusChar: CBCharacteristic?
    private var rssiTimer: Timer?
    private var shouldAutoReconnect = true

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func startScanning() {
        guard central.state == .poweredOn else { return }
        shouldAutoReconnect = true

        // Check if iOS already knows a connected peripheral with our service
        let alreadyConnected = central.retrieveConnectedPeripherals(withServices: [AirRemoteBLE.serviceUUID])
        if let existing = alreadyConnected.first {
            connect(to: existing)
            return
        }

        state = .scanning
        central.scanForPeripherals(
            withServices: [AirRemoteBLE.serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func reconnect() {
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        cleanupConnection()
        startScanning()
    }

    func disconnect() {
        shouldAutoReconnect = false
        sendReliable(HIDPacket.releaseAll())
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        cleanupConnection()
        state = .disconnected
    }

    // MARK: - High-level HID Commands

    func sendMouseMove(dx: Int, dy: Int, wheel: Int = 0, pan: Int = 0) {
        let clampedX = Int8(clamping: dx)
        let clampedY = Int8(clamping: dy)
        let clampedW = Int8(clamping: wheel)
        let clampedP = Int8(clamping: pan)
        guard clampedX != 0 || clampedY != 0 || clampedW != 0 || clampedP != 0 else { return }
        sendUnreliable(HIDPacket.mouseMove(dx: clampedX, dy: clampedY, wheel: clampedW, pan: clampedP))
    }

    func sendMouseButton(_ button: MouseButtonMask, action: MouseAction) {
        sendReliable(HIDPacket.mouseButton(button, action: action))
    }

    func sendKey(modifiers: HIDModifier = [], code: HIDKeyCode, action: KeyAction = .tap) {
        let combined = modifiers.union(activeModifiers)
        sendReliable(HIDPacket.key(modifiers: combined, code: code, action: action))
        if action == .tap && !activeModifiers.isEmpty {
            let modSnapshot = activeModifiers
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self, self.activeModifiers == modSnapshot else { return }
                self.sendReliable(HIDPacket.holdModifiers(modSnapshot))
            }
        }
    }

    func setModifier(_ flag: HIDModifier, active: Bool) {
        var next = activeModifiers
        if active {
            next.insert(flag)
        } else {
            next.remove(flag)
        }
        guard next != activeModifiers else { return }
        activeModifiers = next
        sendReliable(HIDPacket.holdModifiers(next))
    }

    func clearModifiers() {
        guard !activeModifiers.isEmpty else { return }
        activeModifiers = []
        sendReliable(HIDPacket.holdModifiers([]))
    }

    /// Holds temporary modifiers (e.g. ⌃ or ⌘ during 2-finger pinch zoom) while preserving latched top-rail modifiers.
    func holdTemporaryModifiers(_ temp: HIDModifier) {
        let combined = activeModifiers.union(temp)
        sendReliable(HIDPacket.holdModifiers(combined))
    }

    func sendConsumer(_ usage: ConsumerUsage) {
        sendReliable(HIDPacket.consumer(usage))
    }

    func sendText(_ text: String) {
        for chunk in HIDPacket.textChunks(text) {
            sendReliable(chunk)
        }
    }

    func sendReleaseAll() {
        activeModifiers = []
        sendReliable(HIDPacket.releaseAll())
    }

    func sendTablet(buttons: UInt8, x: UInt16, y: UInt16, mustSend: Bool = false) {
        let pkt = HIDPacket.tablet(buttons: buttons, x: x, y: y)
        // Always use .withoutResponse so every tablet packet stays in strict FIFO order
        // (mixing .withResponse and .withoutResponse causes CoreBluetooth reordering).
        sendOrderedWithoutResponse(pkt, mustSend: mustSend)
    }

    private func sendOrderedWithoutResponse(_ data: Data, mustSend: Bool, retriesLeft: Int = 6) {
        guard let peripheral, let commandChar, peripheral.state == .connected else { return }
        if peripheral.canSendWriteWithoutResponse {
            peripheral.writeValue(data, for: commandChar, type: .withoutResponse)
            packetsSent += 1
        } else if mustSend && retriesLeft > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak self] in
                self?.sendOrderedWithoutResponse(data, mustSend: true, retriesLeft: retriesLeft - 1)
            }
        }
    }

    // MARK: - Raw BLE Writes

    private func sendUnreliable(_ data: Data) {
        guard let peripheral, let commandChar, peripheral.state == .connected else { return }
        // Avoid queueing stale motion packets if BLE TX buffer is saturated
        guard peripheral.canSendWriteWithoutResponse else { return }
        peripheral.writeValue(data, for: commandChar, type: .withoutResponse)
        packetsSent += 1
    }

    private func sendReliable(_ data: Data) {
        guard let peripheral, let commandChar, peripheral.state == .connected else { return }
        let writeType: CBCharacteristicWriteType = commandChar.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(data, for: commandChar, type: writeType)
        packetsSent += 1
    }

    // MARK: - Helpers

    private func connect(to discovered: CBPeripheral) {
        central.stopScan()
        peripheral = discovered
        discovered.delegate = self
        state = .connecting(discovered.name ?? AirRemoteBLE.deviceName)
        central.connect(discovered, options: nil)
    }

    private func cleanupConnection() {
        rssiTimer?.invalidate()
        rssiTimer = nil
        peripheral = nil
        commandChar = nil
        statusChar = nil
        rssi = nil
        activeModifiers = []
    }

    private func startRSSIPolling() {
        rssiTimer?.invalidate()
        rssiTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.peripheral?.readRSSI()
        }
    }
}

extension BLEManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            startScanning()
        case .poweredOff:
            cleanupConnection()
            state = .poweredOff
        case .unauthorized:
            cleanupConnection()
            state = .unauthorized
        default:
            state = .unknown
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        self.rssi = RSSI.intValue
        connect(to: peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([AirRemoteBLE.serviceUUID])
        peripheral.readRSSI()
        startRSSIPolling()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        cleanupConnection()
        if shouldAutoReconnect {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.startScanning()
            }
        } else {
            state = .disconnected
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        cleanupConnection()
        if shouldAutoReconnect {
            state = .scanning
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.startScanning()
            }
        } else {
            state = .disconnected
        }
    }
}

extension BLEManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        for service in services where service.uuid == AirRemoteBLE.serviceUUID {
            peripheral.discoverCharacteristics(
                [AirRemoteBLE.commandCharUUID, AirRemoteBLE.statusCharUUID],
                for: service
            )
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let chars = service.characteristics else { return }
        for char in chars {
            if char.uuid == AirRemoteBLE.commandCharUUID {
                commandChar = char
            } else if char.uuid == AirRemoteBLE.statusCharUUID {
                statusChar = char
                if char.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: char)
                }
                if char.properties.contains(.read) {
                    peripheral.readValue(for: char)
                }
            }
        }

        if commandChar != nil {
            state = .connected(peripheral.name ?? AirRemoteBLE.deviceName)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == AirRemoteBLE.statusCharUUID, let data = characteristic.value else { return }
        if let text = String(data: data, encoding: .utf8) {
            lastStatusText = text
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        if error == nil {
            self.rssi = RSSI.intValue
        }
    }
}
