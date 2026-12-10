import Foundation

public enum BLEAddressKind: String, Sendable, CaseIterable {
    case publicAddress = "Public"
    case randomStatic = "Random static"
    case resolvablePrivate = "Resolvable private"
    case nonResolvablePrivate = "Non-resolvable private"
    case reserved = "Reserved"

    public var detail: String {
        switch self {
        case .publicAddress: return "IEEE-assigned public device address."
        case .randomStatic: return "Random static address: fixed for the device's lifetime."
        case .resolvablePrivate: return "Resolvable private address: rotates and can be resolved with an IRK."
        case .nonResolvablePrivate: return "Non-resolvable private address: rotates and is not resolvable."
        case .reserved: return "Top address bits are reserved by the Core Specification."
        }
    }
}

/// A 48-bit Bluetooth device address, formatted most-significant octet first.
public struct BLEAddress: Sendable, Equatable {
    public let octets: [UInt8]
    public let string: String

    public init?(string input: String) {
        let cleaned = input.uppercased().filter { $0.isHexDigit }
        guard cleaned.count == 12 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(octets: bytes)
    }

    public init?(octets: [UInt8]) {
        guard octets.count == 6 else { return nil }
        self.octets = octets
        self.string = octets.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Interprets a six-octet advertising address, which arrives least
    /// significant octet first.
    public init?(littleEndianAdvertisingBytes: [UInt8]) {
        guard littleEndianAdvertisingBytes.count == 6 else { return nil }
        self.init(octets: Array(littleEndianAdvertisingBytes.reversed()))
    }

    /// `declaredPublic` comes from the TxAdd/RxAdd bit of a PDU header or from
    /// the platform. Without it, only the random-address subtype can be known.
    public func kind(declaredPublic: Bool?) -> BLEAddressKind {
        if declaredPublic == true { return .publicAddress }
        guard let first = octets.first else { return .reserved }
        switch first & 0xC0 {
        case 0x00: return .nonResolvablePrivate
        case 0x40: return .resolvablePrivate
        case 0xC0: return .randomStatic
        default: return .reserved
        }
    }

    /// The first three octets. This is an OUI only when the address is public;
    /// pair it with `kind(declaredPublic:)` before treating it as one.
    public var prefix: String {
        octets.prefix(3).map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    public var topBits: String {
        guard let first = octets.first else { return "" }
        return String(format: "%02X", first & 0xC0)
    }
}

public enum BLEProximity {
    public enum Zone: String, Sendable, CaseIterable {
        case immediate = "Immediate"
        case near = "Near"
        case far = "Far"
        case distant = "Distant"

        public var guidance: String {
            switch self {
            case .immediate: return "Within arm's reach"
            case .near: return "Same room"
            case .far: return "Nearby, another room"
            case .distant: return "Weak or far away"
            }
        }
    }

    /// Log-distance path-loss estimate. `txPower` is the RSSI expected at one
    /// metre (the value beacons advertise). The result is clamped to a sane
    /// range because RSSI is a coarse measurement, not a distance sensor.
    public static func distance(rssi: Int,
                                txPower: Int = -59,
                                pathLossExponent: Double = 2.0) -> Double {
        let exponent = min(max(pathLossExponent, 1.0), 5.0)
        let ratio = Double(txPower - rssi) / (10.0 * exponent)
        return min(max(pow(10.0, ratio), 0.05), 1000.0)
    }

    public static func zone(distance: Double?) -> Zone {
        guard let distance else { return .distant }
        if distance < 0.5 { return .immediate }
        if distance < 2.0 { return .near }
        if distance < 10.0 { return .far }
        return .distant
    }

    public static func zone(rssi: Int,
                            txPower: Int = -59,
                            pathLossExponent: Double = 2.0) -> Zone {
        zone(distance: distance(rssi: rssi,
                                txPower: txPower,
                                pathLossExponent: pathLossExponent))
    }
}

/// Rolling RSSI history with robust summary values for a live signal meter.
public struct RSSIHistory: Sendable, Equatable {
    public private(set) var samples: [Int]
    public var capacity: Int

    public init(capacity: Int = 60, samples: [Int] = []) {
        self.capacity = max(1, capacity)
        self.samples = Array(samples.suffix(max(1, capacity)))
    }

    public mutating func append(_ rssi: Int) {
        samples.append(rssi)
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }

    public var latest: Int? { samples.last }

    public var minimum: Int? { samples.min() }
    public var maximum: Int? { samples.max() }

    public var mean: Double? {
        guard !samples.isEmpty else { return nil }
        return Double(samples.reduce(0, +)) / Double(samples.count)
    }

    public var median: Int? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }

    /// Least-squares slope in dB per sample over the most recent window.
    public var trend: Double? {
        let window = Array(samples.suffix(12))
        guard window.count >= 3 else { return nil }
        let n = Double(window.count)
        let meanX = (n - 1.0) / 2.0
        let meanY = window.reduce(0.0) { $0 + Double($1) } / n
        var numerator = 0.0
        var denominator = 0.0
        for (index, value) in window.enumerated() {
            let dx = Double(index) - meanX
            numerator += dx * (Double(value) - meanY)
            denominator += dx * dx
        }
        guard denominator > 0 else { return nil }
        return numerator / denominator
    }

    public var signalFraction: Double {
        guard let latest else { return 0 }
        return min(max((Double(latest) + 100.0) / 70.0, 0.0), 1.0)
    }
}
