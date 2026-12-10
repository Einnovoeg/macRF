import Foundation
import CoreBluetooth
import IOBluetooth
// `IOReturn` and `kIOReturnSuccess` are IOKit types; IOBluetooth uses them in
// its signatures but does not guarantee they are re-exported.
#if canImport(IOKit)
import IOKit
#endif
import SDRKit

struct BLEDevice: Identifiable, Equatable {
    var id: UUID
    var name: String
    var rssi: Int
    var advertisement: BLEAdvertisement
    var lastSeen: Date
    var connectable: Bool
    var history: RSSIHistory
    var isConnected: Bool = false

    var identifier: String { id.uuidString }

    var effectiveTXPower: Int? {
        advertisement.txPower ?? advertisement.beacon?.measuredPower
    }

    var distance: Double? {
        guard advertisement.txPower != nil || advertisement.beacon?.measuredPower != nil else {
            return nil
        }
        let reference = effectiveTXPower ?? -59
        return BLEProximity.distance(rssi: history.median ?? rssi, txPower: reference)
    }

    var proximity: BLEProximity.Zone? {
        distance.map { BLEProximity.zone(distance: $0) }
    }
}

struct BLECharacteristicInfo: Identifiable, Equatable {
    var id: String
    var uuid: String
    var name: String?
    var isReadable: Bool
    var isWritable: Bool
    var isNotifiable: Bool
    var value: Data?
    var isNotifying: Bool

    var label: String {
        name ?? BluetoothNames.characteristicLabel(uuid)
    }
}

struct BLEServiceInfo: Identifiable, Equatable {
    var id: String { uuid }
    var uuid: String
    var name: String?
    var characteristics: [BLECharacteristicInfo]

    var label: String {
        name ?? BluetoothNames.serviceLabel(uuid)
    }
}

struct ClassicDeviceInfo: Identifiable, Equatable {
    var id: String { address }
    var name: String
    var address: String
    var rssi: Int?
    var isPaired: Bool
    var isConnected: Bool
}

/// Owns CoreBluetooth discovery/GATT and the IOBluetooth classic inquiry.
/// `activate()` is explicit so launching macRF does not trigger a
/// Bluetooth permission prompt until the Bluetooth section is opened.
@MainActor
final class BluetoothModel: NSObject, ObservableObject {
    @Published private(set) var managerState: CBManagerState = .unknown
    @Published private(set) var devices: [BLEDevice] = []
    @Published private(set) var isScanning = false
    @Published private(set) var selectedID: UUID?
    @Published private(set) var connectedID: UUID?
    @Published private(set) var services: [BLEServiceInfo] = []
    @Published private(set) var classicDevices: [ClassicDeviceInfo] = []
    @Published private(set) var classicScanning = false
    @Published private(set) var log: [String] = []
    @Published var lastError: String?
    @Published var filter: String = ""
    @Published var sortBySignal = true {
        didSet { if oldValue != sortBySignal { publish() } }
    }

    private var central: CBCentralManager?
    private var activated = false
    private var table: [UUID: BLEDevice] = [:]
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var characteristicRefs: [String: CBCharacteristic] = [:]
    private var scanWanted = false
    private var publishScheduled = false
    private var lastPrune = Date.distantPast
    private var inquiry: IOBluetoothDeviceInquiry?
    private var pendingClassicAddress: String?

    var stateLabel: String {
        switch managerState {
        case .poweredOn: return "Ready"
        case .poweredOff: return "Bluetooth off"
        case .unauthorized: return "Not authorised"
        case .unsupported: return "Unsupported"
        case .resetting: return "Resetting"
        case .unknown: return activated ? "Starting…" : "Not started"
        @unknown default: return "Unknown"
        }
    }

    var selectedDevice: BLEDevice? {
        devices.first { $0.id == selectedID }
    }

    var connectedDevice: BLEDevice? {
        devices.first { $0.id == connectedID }
    }

    var visibleDevices: [BLEDevice] {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return devices }
        return devices.filter { device in
            if device.name.lowercased().contains(query) { return true }
            if device.identifier.lowercased().contains(query) { return true }
            if device.advertisement.localName?.lowercased().contains(query) == true { return true }
            if device.advertisement.companyName?.lowercased().contains(query) == true { return true }
            if device.advertisement.serviceUUIDs.contains(where: {
                BluetoothNames.serviceLabel($0).lowercased().contains(query)
                    || $0.lowercased().contains(query)
            }) { return true }
            if let beacon = device.advertisement.beacon {
                if beacon.summary.lowercased().contains(query) { return true }
                if beacon.proximityUUID?.lowercased().contains(query) == true { return true }
                if beacon.url?.lowercased().contains(query) == true { return true }
            }
            return false
        }
    }

    func activate() {
        guard !activated else { return }
        activated = true
        central = CBCentralManager(delegate: self,
                                   queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: true])
        appendLog("Bluetooth manager started")
    }

    // MARK: - Scanning

    func startScan() {
        activate()
        guard managerState == .poweredOn else {
            scanWanted = true
            if managerState == .unauthorized {
                lastError = "Bluetooth access is disabled for macRF in System Settings → Privacy & Security → Bluetooth."
            }
            return
        }
        guard let central, !isScanning else { return }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        isScanning = true
        scanWanted = false
        appendLog("Scanning for BLE advertisements")
    }

    func stopScan() {
        central?.stopScan()
        isScanning = false
        scanWanted = false
    }

    func toggleScan() {
        isScanning ? stopScan() : startScan()
    }

    func select(_ id: UUID) {
        selectedID = id
    }

    // MARK: - Connection and GATT

    func connect(_ id: UUID) {
        activate()
        guard managerState == .poweredOn else {
            lastError = "Bluetooth is not available."
            return
        }
        guard let peripheral = peripherals[id], let central else {
            lastError = "That peripheral is no longer visible. Scan again."
            return
        }
        stopScan()
        if peripheral.state == .connected {
            connectedPeripheral = peripheral
            connectedID = id
            if var device = table[id] {
                device.isConnected = true
                table[id] = device
                publish()
            }
            peripheral.delegate = self
            services = []
            peripheral.discoverServices(nil)
            appendLog("Already connected to \(peripheral.name ?? id.uuidString)")
            return
        }
        if let connectedPeripheral, connectedPeripheral.identifier != id {
            central.cancelPeripheralConnection(connectedPeripheral)
        }
        peripheral.delegate = self
        connectedPeripheral = peripheral
        connectedID = id
        services = []
        characteristicRefs = [:]
        central.connect(peripheral, options: nil)
        appendLog("Connecting to \(peripheral.name ?? id.uuidString)")
    }

    func disconnect() {
        guard let connectedPeripheral, let central else { return }
        central.cancelPeripheralConnection(connectedPeripheral)
    }

    func read(_ characteristicID: String) {
        guard let characteristic = characteristicRefs[characteristicID],
              let connectedPeripheral else { return }
        connectedPeripheral.readValue(for: characteristic)
    }

    func setNotify(_ characteristicID: String, enabled: Bool) {
        guard let characteristic = characteristicRefs[characteristicID],
              let connectedPeripheral else { return }
        connectedPeripheral.setNotifyValue(enabled, for: characteristic)
        appendLog("\(enabled ? "Enabled" : "Disabled") notifications for \(characteristic.uuid.uuidString)")
    }

    func readRSSI() {
        connectedPeripheral?.readRSSI()
    }

    // MARK: - Classic Bluetooth

    func startClassicInquiry() {
        guard inquiry == nil else { return }
        guard let inquiry = IOBluetoothDeviceInquiry(delegate: self) else {
            lastError = "The classic Bluetooth inquiry could not be created."
            return
        }
        inquiry.inquiryLength = 12
        inquiry.updateNewDeviceNames = true
        let result = inquiry.start()
        guard result == kIOReturnSuccess else {
            lastError = "The classic Bluetooth inquiry failed to start (\(result))."
            return
        }
        self.inquiry = inquiry
        classicScanning = true
        refreshPairedDevices()
        appendLog("Classic inquiry started for 12 s")
    }

    func stopClassicInquiry() {
        inquiry?.stop()
        inquiry = nil
        classicScanning = false
        appendLog("Classic inquiry stopped")
    }

    func refreshPairedDevices() {
        guard let raw = IOBluetoothDevice.pairedDevices() else { return }
        let paired = raw.compactMap { $0 as? IOBluetoothDevice }
        for device in paired {
            mergeClassic(device)
        }
        appendLog("Loaded \(paired.count) paired classic device(s)")
    }

    func connectClassic(_ address: String) {
        guard let device = IOBluetoothDevice(addressString: address) else {
            lastError = "No classic device at \(address)."
            return
        }
        if device.isConnected() {
            mergeClassic(device)
            appendLog("\(device.nameOrAddress ?? address) is already connected")
            return
        }
        pendingClassicAddress = address
        // IOBluetooth is main-thread-only. The target form is asynchronous, so
        // the UI keeps running while the baseband connection is created.
        let result = device.openConnection(self)
        if result == kIOReturnSuccess {
            appendLog("Opening classic connection to \(device.nameOrAddress ?? address)")
        } else {
            pendingClassicAddress = nil
            lastError = "Could not open \(address) (IOReturn \(result))."
        }
    }

    func disconnectClassic(_ address: String) {
        guard let device = IOBluetoothDevice(addressString: address) else { return }
        if pendingClassicAddress?.caseInsensitiveCompare(address) == .orderedSame {
            pendingClassicAddress = nil
        }
        _ = device.closeConnection()
        mergeClassic(device)
    }

    private func mergeClassic(_ device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        let connected = device.isConnected()
        var rssi: Int?
        if connected {
            // rssi() is relative to the controller's golden range, where 0
            // means "inside the range". rawRSSI() is the actual dBm value.
            let raw = Int(device.rawRSSI())
            if raw != 127 {
                rssi = raw
            }
        }
        let info = ClassicDeviceInfo(name: device.nameOrAddress ?? device.name ?? "Unknown device",
                                     address: address,
                                     rssi: rssi,
                                     isPaired: device.isPaired(),
                                     isConnected: connected)
        if let index = classicDevices.firstIndex(where: {
            $0.address.caseInsensitiveCompare(address) == .orderedSame
        }) {
            classicDevices[index] = info
        } else {
            classicDevices.append(info)
        }
        classicDevices.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Publishing

    private func schedulePublish() {
        if Date().timeIntervalSince(lastPrune) > 5 {
            prune()
        }
        guard !publishScheduled else { return }
        publishScheduled = true
        // Coalesce an advertisement flood into one UI update. A `Task` created
        // on the main actor stays on it, which a Dispatch closure does not
        // guarantee to the compiler.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self else { return }
            self.publishScheduled = false
            self.publish()
        }
    }

    private func publish() {
        var list = Array(table.values)
        if sortBySignal {
            list.sort {
                if $0.rssi == $1.rssi { return $0.lastSeen > $1.lastSeen }
                return $0.rssi > $1.rssi
            }
        } else {
            list.sort { $0.lastSeen > $1.lastSeen }
        }
        devices = list
        if selectedID == nil { selectedID = list.first?.id }
    }

    private func prune() {
        lastPrune = Date()
        let cutoff = Date().addingTimeInterval(-90)
        table = table.filter { id, device in
            device.lastSeen > cutoff || id == selectedID || id == connectedID
        }
        if let id = selectedID, table[id] == nil {
            selectedID = nil
        }
        publish()
    }

    private func appendLog(_ message: String) {
        let stamp = Self.timeFormatter.string(from: Date())
        log.insert("[\(stamp)] \(message)", at: 0)
        if log.count > 100 {
            log.removeLast(log.count - 100)
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private func updateDevice(_ peripheral: CBPeripheral, transform: (inout BLEDevice) -> Void) {
        guard var device = table[peripheral.identifier] else { return }
        transform(&device)
        table[peripheral.identifier] = device
        schedulePublish()
    }

    private func updateServiceValue(characteristic: CBCharacteristic) {
        var updated = services
        for serviceIndex in updated.indices {
            if let index = updated[serviceIndex].characteristics.firstIndex(where: {
                $0.uuid.caseInsensitiveCompare(characteristic.uuid.uuidString) == .orderedSame
            }) {
                updated[serviceIndex].characteristics[index].value = characteristic.value
            }
        }
        services = updated
    }
}

// MARK: - CoreBluetooth delegate

// These are pre-concurrency Objective-C delegate protocols. CoreBluetooth and
// IOBluetooth deliver their callbacks on the run loop the manager/inquiry was
// created on, which is the main actor here; @preconcurrency records that the
// conformance predates the protocol's isolation annotations.
extension BluetoothModel: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        managerState = central.state
        if central.state == .poweredOn {
            appendLog("Bluetooth is powered on")
            if scanWanted { startScan() }
        } else {
            isScanning = false
            if central.state == .unauthorized {
                lastError = "Bluetooth access is disabled for macRF in System Settings → Privacy & Security → Bluetooth."
            }
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let rawRSSI = RSSI.intValue
        let rssi = rawRSSI == 127 ? -100 : rawRSSI
        let advertisement = BLEAdvertisementFactory.advertisement(from: advertisementData, rssi: rssi)
        let name = advertisement.localName
            ?? peripheral.name
            ?? "Unnamed \(peripheral.identifier.uuidString.prefix(4))"

        if var device = table[peripheral.identifier] {
            device.name = name
            device.rssi = rssi
            device.advertisement = advertisement
            device.lastSeen = Date()
            device.connectable = advertisement.connectable ?? device.connectable
            device.isConnected = peripheral.state == .connected
            device.history.append(rssi)
            table[peripheral.identifier] = device
        } else {
            var history = RSSIHistory(capacity: 60)
            history.append(rssi)
            table[peripheral.identifier] = BLEDevice(id: peripheral.identifier,
                                                     name: name,
                                                     rssi: rssi,
                                                     advertisement: advertisement,
                                                     lastSeen: Date(),
                                                     connectable: advertisement.connectable ?? true,
                                                     history: history,
                                                     isConnected: peripheral.state == .connected)
        }
        peripherals[peripheral.identifier] = peripheral
        schedulePublish()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard connectedID == peripheral.identifier else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        connectedPeripheral = peripheral
        connectedID = peripheral.identifier
        services = []
        characteristicRefs = [:]
        updateDevice(peripheral) { device in
            device.isConnected = true
        }
        appendLog("Connected to \(peripheral.name ?? peripheral.identifier.uuidString)")
        peripheral.discoverServices(nil)
        schedulePublish()
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        guard connectedID == peripheral.identifier else { return }
        connectedPeripheral = nil
        connectedID = nil
        services = []
        characteristicRefs = [:]
        lastError = error?.localizedDescription
            ?? "Could not connect to \(peripheral.name ?? peripheral.identifier.uuidString)."
        appendLog("Connection failed: \(lastError ?? "unknown")")
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        updateDevice(peripheral) { device in
            device.isConnected = false
        }
        // A cancelled previous connection can report after a new one begins.
        guard connectedID == peripheral.identifier else {
            schedulePublish()
            return
        }
        connectedPeripheral = nil
        connectedID = nil
        services = []
        characteristicRefs = [:]
        if let error {
            appendLog("Disconnected: \(error.localizedDescription)")
        } else {
            appendLog("Disconnected from \(peripheral.name ?? peripheral.identifier.uuidString)")
        }
        schedulePublish()
    }
}

// MARK: - CBPeripheral delegate

extension BluetoothModel: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            lastError = "Service discovery failed: \(error.localizedDescription)"
            return
        }
        let discovered = peripheral.services ?? []
        services = discovered.map { service in
            BLEServiceInfo(uuid: service.uuid.uuidString,
                           name: BluetoothNames.service(service.uuid.uuidString),
                           characteristics: [])
        }
        appendLog("Discovered \(discovered.count) service(s)")
        for service in discovered {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let error {
            lastError = "Characteristic discovery failed: \(error.localizedDescription)"
            return
        }
        guard let characteristics = service.characteristics,
              let index = services.firstIndex(where: {
                  $0.uuid.caseInsensitiveCompare(service.uuid.uuidString) == .orderedSame
              }) else { return }

        var updated = services
        updated[index].characteristics = characteristics.map { characteristic in
            let key = "\(service.uuid.uuidString)/\(characteristic.uuid.uuidString)"
            characteristicRefs[key] = characteristic
            return BLECharacteristicInfo(id: key,
                                         uuid: characteristic.uuid.uuidString,
                                         name: BluetoothNames.characteristic(characteristic.uuid.uuidString),
                                         isReadable: characteristic.properties.contains(.read),
                                         isWritable: characteristic.properties.contains(.write)
                                            || characteristic.properties.contains(.writeWithoutResponse),
                                         isNotifiable: characteristic.properties.contains(.notify)
                                            || characteristic.properties.contains(.indicate),
                                         value: characteristic.value,
                                         isNotifying: characteristic.isNotifying)
        }
        services = updated
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            lastError = "Read failed: \(error.localizedDescription)"
            return
        }
        updateServiceValue(characteristic: characteristic)
        if let value = characteristic.value {
            let decoded = BLEGATT.decodeValue(uuid: characteristic.uuid.uuidString, data: value)
            appendLog("\(characteristic.uuid.uuidString) = \(decoded ?? BLEHex.string(value))")
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            lastError = "Notification change failed: \(error.localizedDescription)"
            return
        }
        var updated = services
        for serviceIndex in updated.indices {
            if let index = updated[serviceIndex].characteristics.firstIndex(where: {
                $0.uuid.caseInsensitiveCompare(characteristic.uuid.uuidString) == .orderedSame
            }) {
                updated[serviceIndex].characteristics[index].isNotifying = characteristic.isNotifying
            }
        }
        services = updated
        appendLog("\(characteristic.uuid.uuidString) notifications \(characteristic.isNotifying ? "on" : "off")")
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didReadRSSI RSSI: NSNumber,
                    error: Error?) {
        let raw = RSSI.intValue
        let value = raw == 127 ? -100 : raw
        updateDevice(peripheral) { device in
            device.rssi = value
            device.history.append(value)
            device.lastSeen = Date()
        }
    }

    func peripheralDidUpdateName(_ peripheral: CBPeripheral) {
        updateDevice(peripheral) { device in
            if let name = peripheral.name, !name.isEmpty { device.name = name }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        services = []
        characteristicRefs = [:]
        peripheral.discoverServices(nil)
        appendLog("Services changed; rediscovering")
    }
}

// MARK: - Classic connection callback

extension BluetoothModel: @preconcurrency IOBluetoothDeviceAsyncCallbacks {
    func remoteNameRequestComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}

    func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}

    func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        guard let device else { return }
        let address = device.addressString ?? pendingClassicAddress
        guard let address,
              let pending = pendingClassicAddress,
              address.caseInsensitiveCompare(pending) == .orderedSame else { return }
        pendingClassicAddress = nil
        if status == kIOReturnSuccess {
            mergeClassic(device)
            appendLog("Classic connection opened to \(device.nameOrAddress ?? address)")
        } else {
            lastError = "Could not open \(address) (IOReturn \(status))."
            appendLog("Classic connection failed: IOReturn \(status)")
        }
    }
}

// MARK: - Classic inquiry delegate

extension BluetoothModel: @preconcurrency IOBluetoothDeviceInquiryDelegate {
    func deviceInquiryStarted(_ sender: IOBluetoothDeviceInquiry) {
        classicScanning = true
    }

    func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry, device: IOBluetoothDevice) {
        mergeClassic(device)
    }

    func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry, error: IOReturn, aborted: Bool) {
        classicScanning = false
        inquiry = nil
        if aborted {
            appendLog("Classic inquiry stopped")
        } else if error != kIOReturnSuccess {
            appendLog("Classic inquiry finished with IOReturn \(error)")
        } else {
            appendLog("Classic inquiry complete")
        }
    }
}

// MARK: - CoreBluetooth advertisement conversion

private enum BLEAdvertisementFactory {
    static func advertisement(from info: [String: Any], rssi: Int) -> BLEAdvertisement {
        var raw = Data()

        if let name = info[CBAdvertisementDataLocalNameKey] as? String, !name.isEmpty {
            append(type: 0x09, value: Data(name.utf8), to: &raw)
        }
        if let tx = info[CBAdvertisementDataTxPowerLevelKey] as? NSNumber {
            append(type: 0x0A,
                   value: Data([UInt8(bitPattern: Int8(truncatingIfNeeded: tx.intValue))]),
                   to: &raw)
        }
        if let uuids = info[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            for uuid in uuids {
                appendUUID(uuid, complete: true, to: &raw)
            }
        }
        if let uuids = info[CBAdvertisementDataSolicitedServiceUUIDsKey] as? [CBUUID] {
            for uuid in uuids {
                guard let bytes = advertisingBytes(for: uuid) else { continue }
                let type: UInt8 = bytes.count == 2 ? 0x14 : 0x15
                append(type: type, value: bytes, to: &raw)
            }
        }
        if let manufacturers = info[CBAdvertisementDataManufacturerDataKey] as? Data {
            append(type: 0xFF, value: manufacturers, to: &raw)
        }
        if let serviceData = info[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] {
            for (uuid, data) in serviceData {
                appendServiceData(uuid: uuid, data: data, to: &raw)
            }
        } else if let serviceData = info[CBAdvertisementDataServiceDataKey] as? [CBUUID: NSData] {
            for (uuid, data) in serviceData {
                appendServiceData(uuid: uuid, data: data as Data, to: &raw)
            }
        } else if let serviceData = info[CBAdvertisementDataServiceDataKey] as? [CBUUID: Any] {
            for (uuid, value) in serviceData {
                if let data = value as? Data {
                    appendServiceData(uuid: uuid, data: data, to: &raw)
                } else if let data = value as? NSData {
                    appendServiceData(uuid: uuid, data: data as Data, to: &raw)
                }
            }
        }

        var connectable: Bool?
        if let number = info[CBAdvertisementDataIsConnectable] as? NSNumber {
            connectable = number.boolValue
        } else if let value = info[CBAdvertisementDataIsConnectable] as? Bool {
            connectable = value
        }

        return BLEAdvertisementParser.parse(raw, rssi: rssi, connectable: connectable)
    }

    private static func advertisingBytes(for uuid: CBUUID) -> Data? {
        let bytes = [UInt8](uuid.data)
        guard bytes.count == 2 || bytes.count == 4 || bytes.count == 16 else { return nil }
        return Data(bytes.reversed())
    }

    private static func appendUUID(_ uuid: CBUUID, complete: Bool, to raw: inout Data) {
        guard let bytes = advertisingBytes(for: uuid) else { return }
        let type: UInt8
        switch bytes.count {
        case 2: type = complete ? 0x03 : 0x02
        case 4: type = complete ? 0x05 : 0x04
        default: type = complete ? 0x07 : 0x06
        }
        append(type: type, value: bytes, to: &raw)
    }

    private static func appendServiceData(uuid: CBUUID, data: Data, to raw: inout Data) {
        guard let bytes = advertisingBytes(for: uuid) else { return }
        let type: UInt8
        switch bytes.count {
        case 2: type = 0x16
        case 4: type = 0x1F
        default: type = 0x20
        }
        var value = bytes
        value.append(data)
        append(type: type, value: value, to: &raw)
    }

    private static func append(type: UInt8, value: Data, to raw: inout Data) {
        guard value.count + 1 <= 255 else { return }
        raw.append(UInt8(value.count + 1))
        raw.append(type)
        raw.append(value)
    }
}
