import Foundation

/// The advertising flags byte (AD type 0x01).
public struct BLEFlags: OptionSet, Sendable, Equatable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let limitedDiscoverable = BLEFlags(rawValue: 0x01)
    public static let generalDiscoverable = BLEFlags(rawValue: 0x02)
    public static let brEdrNotSupported = BLEFlags(rawValue: 0x04)
    public static let simultaneousController = BLEFlags(rawValue: 0x08)
    public static let simultaneousHost = BLEFlags(rawValue: 0x10)

    public var labels: [String] {
        var out: [String] = []
        if contains(.limitedDiscoverable) { out.append("Limited discoverable") }
        if contains(.generalDiscoverable) { out.append("General discoverable") }
        if contains(.brEdrNotSupported) { out.append("LE only") }
        if contains(.simultaneousController) { out.append("Simultaneous LE + BR/EDR (controller)") }
        if contains(.simultaneousHost) { out.append("Simultaneous LE + BR/EDR (host)") }
        if out.isEmpty { out.append("No flags set") }
        return out
    }
}

/// Assigned AD types from the Bluetooth Supplement to the Core Specification.
public enum BLEAdvertisingDataType: UInt8, CaseIterable, Sendable {
    case flags = 0x01
    case incompleteServiceUUIDs16 = 0x02
    case completeServiceUUIDs16 = 0x03
    case incompleteServiceUUIDs32 = 0x04
    case completeServiceUUIDs32 = 0x05
    case incompleteServiceUUIDs128 = 0x06
    case completeServiceUUIDs128 = 0x07
    case shortenedLocalName = 0x08
    case completeLocalName = 0x09
    case txPowerLevel = 0x0A
    case classOfDevice = 0x0D
    case simplePairingHash = 0x0E
    case simplePairingRandomizer = 0x0F
    case securityManagerTKValue = 0x10
    case securityManagerOutOfBandFlags = 0x11
    case slaveConnectionIntervalRange = 0x12
    case serviceSolicitationUUIDs16 = 0x14
    case serviceSolicitationUUIDs128 = 0x15
    case serviceData16 = 0x16
    case publicTargetAddress = 0x17
    case randomTargetAddress = 0x18
    case appearance = 0x19
    case advertisingInterval = 0x1A
    case leBluetoothDeviceAddress = 0x1B
    case leRole = 0x1C
    case simplePairingHash256 = 0x1D
    case serviceSolicitationUUIDs32 = 0x1E
    case serviceData32 = 0x1F
    case serviceData128 = 0x20
    case leSecureConnectionsConfirmation = 0x21
    case leSecureConnectionsRandom = 0x22
    case uri = 0x23
    case indoorPositioning = 0x24
    case transportDiscoveryData = 0x25
    case leSupportedFeatures = 0x26
    case channelMapUpdateIndication = 0x27
    case bigInfo = 0x28
    case broadcastCode = 0x29
    case resolvableSetIdentifier = 0x2A
    case advertisingIntervalLong = 0x2B
    case broadcastName = 0x2C
    case encryptedAdvertisingData = 0x2D
    case manufacturerSpecific = 0xFF

    public var name: String {
        switch self {
        case .flags: return "Flags"
        case .incompleteServiceUUIDs16: return "Incomplete 16-bit service UUIDs"
        case .completeServiceUUIDs16: return "Complete 16-bit service UUIDs"
        case .incompleteServiceUUIDs32: return "Incomplete 32-bit service UUIDs"
        case .completeServiceUUIDs32: return "Complete 32-bit service UUIDs"
        case .incompleteServiceUUIDs128: return "Incomplete 128-bit service UUIDs"
        case .completeServiceUUIDs128: return "Complete 128-bit service UUIDs"
        case .shortenedLocalName: return "Shortened local name"
        case .completeLocalName: return "Complete local name"
        case .txPowerLevel: return "TX power level"
        case .classOfDevice: return "Class of device"
        case .simplePairingHash: return "Simple pairing hash"
        case .simplePairingRandomizer: return "Simple pairing randomizer"
        case .securityManagerTKValue: return "Security manager TK value"
        case .securityManagerOutOfBandFlags: return "Security manager OOB flags"
        case .slaveConnectionIntervalRange: return "Connection interval range"
        case .serviceSolicitationUUIDs16: return "16-bit service solicitation"
        case .serviceSolicitationUUIDs128: return "128-bit service solicitation"
        case .serviceData16: return "16-bit service data"
        case .publicTargetAddress: return "Public target address"
        case .randomTargetAddress: return "Random target address"
        case .appearance: return "Appearance"
        case .advertisingInterval: return "Advertising interval"
        case .leBluetoothDeviceAddress: return "LE Bluetooth device address"
        case .leRole: return "LE role"
        case .simplePairingHash256: return "Simple pairing hash 256"
        case .serviceSolicitationUUIDs32: return "32-bit service solicitation"
        case .serviceData32: return "32-bit service data"
        case .serviceData128: return "128-bit service data"
        case .leSecureConnectionsConfirmation: return "LE secure connections confirmation"
        case .leSecureConnectionsRandom: return "LE secure connections random"
        case .uri: return "URI"
        case .indoorPositioning: return "Indoor positioning"
        case .transportDiscoveryData: return "Transport discovery data"
        case .leSupportedFeatures: return "LE supported features"
        case .channelMapUpdateIndication: return "Channel map update indication"
        case .bigInfo: return "BIG info"
        case .broadcastCode: return "Broadcast code"
        case .resolvableSetIdentifier: return "Resolvable set identifier"
        case .advertisingIntervalLong: return "Advertising interval (long)"
        case .broadcastName: return "Broadcast name"
        case .encryptedAdvertisingData: return "Encrypted advertising data"
        case .manufacturerSpecific: return "Manufacturer specific"
        }
    }

    public static func name(for raw: UInt8) -> String {
        BLEAdvertisingDataType(rawValue: raw)?.name ?? String(format: "Unknown type 0x%02X", raw)
    }
}

/// One length/type/value record inside an advertising payload.
public struct BLEADRecord: Sendable, Equatable {
    public var type: UInt8
    public var value: Data

    public init(type: UInt8, value: Data) {
        self.type = type
        self.value = value
    }

    public var name: String {
        BLEAdvertisingDataType.name(for: type)
    }

    public var hex: String {
        BLEHex.string(value)
    }
}

public struct BLEManufacturerRecord: Sendable, Equatable {
    public var companyID: UInt16
    public var companyName: String?
    public var payload: Data

    public init(companyID: UInt16, companyName: String? = nil, payload: Data) {
        self.companyID = companyID
        self.companyName = companyName
        self.payload = payload
    }

    public var companyLabel: String {
        companyName ?? String(format: "Company 0x%04X", companyID)
    }
}

public enum BLEBeaconKind: String, Sendable, CaseIterable {
    case iBeacon
    case altBeacon
    case eddystoneUID
    case eddystoneURL
    case eddystoneTLM
    case eddystoneEID
    case exposureNotification

    public var title: String {
        switch self {
        case .iBeacon: return "iBeacon"
        case .altBeacon: return "AltBeacon"
        case .eddystoneUID: return "Eddystone-UID"
        case .eddystoneURL: return "Eddystone-URL"
        case .eddystoneTLM: return "Eddystone-TLM"
        case .eddystoneEID: return "Eddystone-EID"
        case .exposureNotification: return "Exposure Notification"
        }
    }
}

/// A decoded beacon frame. Fields that do not apply to a frame type are nil.
public struct BLEBeacon: Sendable, Equatable {
    public var kind: BLEBeaconKind
    public var proximityUUID: String?
    public var major: UInt16?
    public var minor: UInt16?
    public var measuredPower: Int?
    public var url: String?
    public var namespace: String?
    public var instance: String?
    public var batteryMillivolts: Int?
    public var temperatureCelsius: Double?
    public var advertisementCount: UInt32?
    public var secondsSinceBoot: UInt32?
    public var identifier: String?
    public var raw: Data

    public init(kind: BLEBeaconKind,
                proximityUUID: String? = nil,
                major: UInt16? = nil,
                minor: UInt16? = nil,
                measuredPower: Int? = nil,
                url: String? = nil,
                namespace: String? = nil,
                instance: String? = nil,
                batteryMillivolts: Int? = nil,
                temperatureCelsius: Double? = nil,
                advertisementCount: UInt32? = nil,
                secondsSinceBoot: UInt32? = nil,
                identifier: String? = nil,
                raw: Data = Data()) {
        self.kind = kind
        self.proximityUUID = proximityUUID
        self.major = major
        self.minor = minor
        self.measuredPower = measuredPower
        self.url = url
        self.namespace = namespace
        self.instance = instance
        self.batteryMillivolts = batteryMillivolts
        self.temperatureCelsius = temperatureCelsius
        self.advertisementCount = advertisementCount
        self.secondsSinceBoot = secondsSinceBoot
        self.identifier = identifier
        self.raw = raw
    }

    public var summary: String {
        var parts: [String] = [kind.title]
        if let major, let minor { parts.append("major \(major) · minor \(minor)") }
        if let url { parts.append(url) }
        if let batteryMillivolts { parts.append("\(batteryMillivolts) mV") }
        if let temperatureCelsius { parts.append(String(format: "%.2f °C", temperatureCelsius)) }
        if let identifier { parts.append(identifier) }
        return parts.joined(separator: " · ")
    }
}

/// A complete, decoded Bluetooth LE advertising payload.
public struct BLEAdvertisement: Sendable, Equatable {
    public var rawData: Data
    public var records: [BLEADRecord]
    public var localName: String?
    public var flags: BLEFlags?
    public var txPower: Int?
    public var appearance: UInt16?
    public var classOfDevice: UInt32?
    public var serviceUUIDs: [String]
    public var solicitedServiceUUIDs: [String]
    public var serviceData: [String: Data]
    public var manufacturers: [BLEManufacturerRecord]
    public var beacon: BLEBeacon?
    public var rssi: Int?
    public var connectable: Bool?
    public var address: String?

    public init(rawData: Data = Data(),
                records: [BLEADRecord] = [],
                localName: String? = nil,
                flags: BLEFlags? = nil,
                txPower: Int? = nil,
                appearance: UInt16? = nil,
                classOfDevice: UInt32? = nil,
                serviceUUIDs: [String] = [],
                solicitedServiceUUIDs: [String] = [],
                serviceData: [String: Data] = [:],
                manufacturers: [BLEManufacturerRecord] = [],
                beacon: BLEBeacon? = nil,
                rssi: Int? = nil,
                connectable: Bool? = nil,
                address: String? = nil) {
        self.rawData = rawData
        self.records = records
        self.localName = localName
        self.flags = flags
        self.txPower = txPower
        self.appearance = appearance
        self.classOfDevice = classOfDevice
        self.serviceUUIDs = serviceUUIDs
        self.solicitedServiceUUIDs = solicitedServiceUUIDs
        self.serviceData = serviceData
        self.manufacturers = manufacturers
        self.beacon = beacon
        self.rssi = rssi
        self.connectable = connectable
        self.address = address
    }

    public var companyID: UInt16? { manufacturers.first?.companyID }
    public var companyName: String? { manufacturers.first?.companyName }
    public var manufacturerPayload: Data? { manufacturers.first?.payload }

    public var displayName: String? {
        guard let localName, !localName.isEmpty else { return nil }
        return localName
    }

    public var appearanceName: String? {
        appearance.flatMap { BluetoothNames.appearance($0) }
    }

    public var isBeacon: Bool { beacon != nil }
}

public enum BLEAdvertisementParser {
    /// Parses the AD structures in `data`. Malformed or truncated structures are
    /// preserved in `records` up to the point where they stop being readable;
    /// parsing never traps.
    public static func parse(_ data: Data,
                             rssi: Int? = nil,
                             connectable: Bool? = nil,
                             address: String? = nil) -> BLEAdvertisement {
        let bytes = [UInt8](data)
        var advertisement = BLEAdvertisement(rawData: data, rssi: rssi,
                                             connectable: connectable,
                                             address: address)
        var index = 0

        while index < bytes.count {
            let length = Int(bytes[index])
            guard length > 0 else { break }
            guard index + 1 + length <= bytes.count else {
                // Keep the truncated remainder so the UI can show what arrived.
                let type = index + 1 < bytes.count ? bytes[index + 1] : 0
                let start = min(index + 2, bytes.count)
                advertisement.records.append(BLEADRecord(type: type,
                                                         value: Data(bytes[start...])))
                break
            }
            let type = bytes[index + 1]
            let value = Array(bytes[(index + 2)..<(index + 1 + length)])
            advertisement.records.append(BLEADRecord(type: type, value: Data(value)))
            apply(type: type, value: value, to: &advertisement)
            index += 1 + length
        }

        advertisement.beacon = parseBeacon(advertisement)
        return advertisement
    }

    private static func apply(type: UInt8, value: [UInt8], to advertisement: inout BLEAdvertisement) {
        switch BLEAdvertisingDataType(rawValue: type) {
        case .flags:
            if let first = value.first { advertisement.flags = BLEFlags(rawValue: first) }
        case .shortenedLocalName, .completeLocalName:
            let name = String(decoding: value, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0 "))
            if !name.isEmpty {
                advertisement.localName = name
            }
        case .txPowerLevel:
            if let first = value.first { advertisement.txPower = Int(Int8(bitPattern: first)) }
        case .appearance:
            if value.count >= 2 {
                advertisement.appearance = UInt16(value[0]) | (UInt16(value[1]) << 8)
            }
        case .classOfDevice:
            if value.count >= 3 {
                advertisement.classOfDevice = UInt32(value[0])
                    | (UInt32(value[1]) << 8)
                    | (UInt32(value[2]) << 16)
            }
        case .incompleteServiceUUIDs16, .completeServiceUUIDs16:
            for offset in stride(from: 0, to: value.count - 1, by: 2) {
                advertisement.serviceUUIDs.append(
                    String(format: "%04X", UInt16(value[offset]) | (UInt16(value[offset + 1]) << 8)))
            }
        case .incompleteServiceUUIDs32, .completeServiceUUIDs32:
            for offset in stride(from: 0, to: value.count - 3, by: 4) {
                let raw = UInt32(value[offset])
                    | (UInt32(value[offset + 1]) << 8)
                    | (UInt32(value[offset + 2]) << 16)
                    | (UInt32(value[offset + 3]) << 24)
                advertisement.serviceUUIDs.append(String(format: "%08X", raw))
            }
        case .incompleteServiceUUIDs128, .completeServiceUUIDs128:
            for offset in stride(from: 0, to: value.count - 15, by: 16) {
                let slice = Array(value[offset..<(offset + 16)])
                advertisement.serviceUUIDs.append(uuid128(littleEndian: slice))
            }
        case .serviceSolicitationUUIDs16:
            for offset in stride(from: 0, to: value.count - 1, by: 2) {
                advertisement.solicitedServiceUUIDs.append(
                    String(format: "%04X", UInt16(value[offset]) | (UInt16(value[offset + 1]) << 8)))
            }
        case .serviceSolicitationUUIDs128:
            for offset in stride(from: 0, to: value.count - 15, by: 16) {
                let slice = Array(value[offset..<(offset + 16)])
                advertisement.solicitedServiceUUIDs.append(uuid128(littleEndian: slice))
            }
        case .serviceData16:
            if value.count >= 2 {
                let key = String(format: "%04X", UInt16(value[0]) | (UInt16(value[1]) << 8))
                advertisement.serviceData[key] = Data(value.dropFirst(2))
            }
        case .serviceData32:
            if value.count >= 4 {
                let raw = UInt32(value[0])
                    | (UInt32(value[1]) << 8)
                    | (UInt32(value[2]) << 16)
                    | (UInt32(value[3]) << 24)
                advertisement.serviceData[String(format: "%08X", raw)] = Data(value.dropFirst(4))
            }
        case .serviceData128:
            if value.count >= 16 {
                let key = uuid128(littleEndian: Array(value[0..<16]))
                advertisement.serviceData[key] = Data(value.dropFirst(16))
            }
        case .manufacturerSpecific:
            if value.count >= 2 {
                let company = UInt16(value[0]) | (UInt16(value[1]) << 8)
                advertisement.manufacturers.append(
                    BLEManufacturerRecord(companyID: company,
                                          companyName: BluetoothNames.company(company),
                                          payload: Data(value.dropFirst(2))))
            }
        default:
            break
        }
    }

    private static func parseBeacon(_ advertisement: BLEAdvertisement) -> BLEBeacon? {
        if let eddystone = advertisement.serviceData["FEAA"] ?? advertisement.serviceData["0000FEAA-0000-1000-8000-00805F9B34FB"] {
            if let beacon = parseEddystone([UInt8](eddystone)) { return beacon }
        }

        for record in advertisement.manufacturers {
            let payload = [UInt8](record.payload)

            if record.companyID == 0x004C, payload.count >= 23,
               payload[0] == 0x02, payload[1] == 0x15 {
                let uuid = uuid128(bigEndian: Array(payload[2..<18]))
                let major = UInt16(payload[18]) << 8 | UInt16(payload[19])
                let minor = UInt16(payload[20]) << 8 | UInt16(payload[21])
                return BLEBeacon(kind: .iBeacon,
                                 proximityUUID: uuid,
                                 major: major,
                                 minor: minor,
                                 measuredPower: Int(Int8(bitPattern: payload[22])),
                                 raw: record.payload)
            }

            if record.companyID == 0x0118, payload.count >= 24,
               payload[0] == 0xBE, payload[1] == 0xAC {
                let uuid = uuid128(bigEndian: Array(payload[2..<18]))
                let major = UInt16(payload[18]) << 8 | UInt16(payload[19])
                let minor = UInt16(payload[20]) << 8 | UInt16(payload[21])
                return BLEBeacon(kind: .altBeacon,
                                 proximityUUID: uuid,
                                 major: major,
                                 minor: minor,
                                 measuredPower: Int(Int8(bitPattern: payload[22])),
                                 raw: record.payload)
            }
        }

        if let exposure = advertisement.serviceData["FD6F"] {
            return BLEBeacon(kind: .exposureNotification,
                             identifier: BLEHex.string(exposure.prefix(16)),
                             raw: exposure)
        }

        return nil
    }

    private static func parseEddystone(_ bytes: [UInt8]) -> BLEBeacon? {
        guard bytes.count >= 2 else { return nil }
        switch bytes[0] {
        case 0x00:
            guard bytes.count >= 18 else { return nil }
            let namespace = BLEHex.string(Data(bytes[2..<12]))
            let instance = BLEHex.string(Data(bytes[12..<18]))
            return BLEBeacon(kind: .eddystoneUID,
                             measuredPower: Int(Int8(bitPattern: bytes[1])),
                             namespace: namespace,
                             instance: instance,
                             raw: Data(bytes))
        case 0x10:
            guard bytes.count >= 4 else { return nil }
            let url = eddystoneURL(scheme: bytes[2], encoded: Array(bytes[3...]))
            return BLEBeacon(kind: .eddystoneURL,
                             measuredPower: Int(Int8(bitPattern: bytes[1])),
                             url: url,
                             raw: Data(bytes))
        case 0x20:
            guard bytes.count >= 14 else { return nil }
            let battery = Int(bytes[2]) << 8 | Int(bytes[3])
            let temperatureRaw = Int16(bitPattern: UInt16(bytes[4]) << 8 | UInt16(bytes[5]))
            let count = UInt32(bytes[6]) << 24 | UInt32(bytes[7]) << 16
                | UInt32(bytes[8]) << 8 | UInt32(bytes[9])
            let seconds = UInt32(bytes[10]) << 24 | UInt32(bytes[11]) << 16
                | UInt32(bytes[12]) << 8 | UInt32(bytes[13])
            return BLEBeacon(kind: .eddystoneTLM,
                             batteryMillivolts: battery,
                             temperatureCelsius: Double(temperatureRaw) / 256.0,
                             advertisementCount: count,
                             secondsSinceBoot: seconds,
                             raw: Data(bytes))
        case 0x30:
            guard bytes.count >= 10 else { return nil }
            return BLEBeacon(kind: .eddystoneEID,
                             measuredPower: Int(Int8(bitPattern: bytes[1])),
                             identifier: BLEHex.string(Data(bytes[2..<10])),
                             raw: Data(bytes))
        default:
            return nil
        }
    }

    private static func eddystoneURL(scheme: UInt8, encoded: [UInt8]) -> String {
        let prefix: String
        switch scheme {
        case 0x00: prefix = "http://www."
        case 0x01: prefix = "https://www."
        case 0x02: prefix = "http://"
        case 0x03: prefix = "https://"
        default: prefix = ""
        }
        let expansions: [UInt8: String] = [
            0x00: ".com/", 0x01: ".org/", 0x02: ".edu/", 0x03: ".net/",
            0x04: ".info/", 0x05: ".biz/", 0x06: ".gov/",
            0x07: ".com", 0x08: ".org", 0x09: ".edu", 0x0A: ".net",
            0x0B: ".info", 0x0C: ".biz", 0x0D: ".gov"
        ]
        var text = prefix
        for byte in encoded {
            if let expansion = expansions[byte] {
                text += expansion
            } else if byte >= 0x20 && byte < 0x7F {
                text.append(Character(UnicodeScalar(byte)))
            }
        }
        return text
    }

    /// Formats 16 bytes that are already in display (big-endian) order.
    public static func uuid128(bigEndian bytes: [UInt8]) -> String {
        guard bytes.count >= 16 else { return "" }
        let hex = bytes.prefix(16).map { String(format: "%02X", $0) }.joined()
        guard hex.count == 32 else { return hex }
        let a = hex.index(hex.startIndex, offsetBy: 8)
        let b = hex.index(a, offsetBy: 4)
        let c = hex.index(b, offsetBy: 4)
        let d = hex.index(c, offsetBy: 4)
        return "\(hex[..<a])-\(hex[a..<b])-\(hex[b..<c])-\(hex[c..<d])-\(hex[d...])"
    }

    /// Formats 16 bytes received over the air, which are little-endian.
    public static func uuid128(littleEndian bytes: [UInt8]) -> String {
        uuid128(bigEndian: Array(bytes.reversed()))
    }
}

public enum BLEHex {
    public static func string<S: Sequence>(_ data: S, separator: String = " ") -> String where S.Element == UInt8 {
        data.map { String(format: "%02X", $0) }.joined(separator: separator)
    }

    public static func data(from string: String) -> Data? {
        let cleaned = string.filter { $0.isHexDigit }
        guard !cleaned.isEmpty, cleaned.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return Data(bytes)
    }

    public static func ascii(_ data: Data) -> String {
        String(data.map { byte in
            if byte >= 0x20 && byte < 0x7F { return Character(UnicodeScalar(byte)) }
            return "."
        })
    }

    public static func isPrintable(_ data: Data) -> Bool {
        !data.isEmpty && data.allSatisfy { $0 >= 0x20 && $0 < 0x7F }
    }
}
