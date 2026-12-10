import Foundation

/// AX.25 UI-frame handling for APRS. Bit-level helpers are shared with the
/// AFSK demodulator and the packet modulator used to build test vectors.
public enum AX25 {
    public static let flag: UInt8 = 0x7E

    /// CRC-16/X.25 (reflected 0x8408, init 0xFFFF) used by AX.25 FCS.
    public static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                if crc & 1 == 1 {
                    crc = (crc >> 1) ^ 0x8408
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    /// A frame with a correct FCS leaves the residue 0xF0B8.
    public static func fcsValid(_ bytes: [UInt8]) -> Bool {
        guard bytes.count >= 18 else { return false }
        return crc16(bytes) == 0xF0B8
    }

    public static func appendFCS(_ bytes: [UInt8]) -> [UInt8] {
        let fcs = crc16(bytes) ^ 0xFFFF
        var out = bytes
        out.append(UInt8(fcs & 0xFF))
        out.append(UInt8(fcs >> 8))
        return out
    }

    // MARK: - Bits

    /// LSB-first bit expansion, matching AX.25 transmission order.
    public static func bits(from bytes: [UInt8]) -> [UInt8] {
        var bits: [UInt8] = []
        bits.reserveCapacity(bytes.count * 8)
        for b in bytes {
            for k in 0..<8 {
                bits.append((b >> UInt8(k)) & 1)
            }
        }
        return bits
    }

    public static func bytes(from bits: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var current: UInt8 = 0
        var count = 0
        for bit in bits {
            current |= (bit & 1) << UInt8(count)
            count += 1
            if count == 8 {
                out.append(current)
                current = 0
                count = 0
            }
        }
        return out
    }

    /// Inserts a zero after five consecutive ones.
    public static func stuff(_ bits: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var ones = 0
        for bit in bits {
            out.append(bit)
            if bit == 1 {
                ones += 1
                if ones == 5 {
                    out.append(0)
                    ones = 0
                }
            } else {
                ones = 0
            }
        }
        return out
    }

    /// Removes stuffed zeros and reports invalid (six-ones) sequences.
    public static func unstuff(_ bits: [UInt8]) -> [UInt8]? {
        var out: [UInt8] = []
        var ones = 0
        var i = 0
        while i < bits.count {
            let bit = bits[i]
            out.append(bit)
            if bit == 1 {
                ones += 1
                if ones == 5 {
                    if i + 1 < bits.count {
                        guard bits[i + 1] == 0 else { return nil }
                        i += 1
                    }
                    ones = 0
                }
            } else {
                ones = 0
            }
            i += 1
        }
        return out
    }

    public static var flagBits: [UInt8] { bits(from: [flag]) }

    // MARK: - Frames

    /// Builds a UI frame (control 0x03, PID 0xF0) with valid FCS.
    public static func build(destination: String,
                             source: String,
                             digipeaters: [String] = [],
                             info: String) -> [UInt8] {
        var fields = [address(destination), address(source)]
        fields += digipeaters.map { address($0) }
        for i in fields.indices { fields[i][6] &= 0xFE }
        fields[fields.count - 1][6] |= 0x01
        var bytes = fields.flatMap { $0 }
        bytes.append(0x03)
        bytes.append(0xF0)
        bytes += Array(info.utf8)
        return appendFCS(bytes)
    }

    /// Encodes a callsign-SSID into the 7-byte AX.25 address field.
    public static func address(_ text: String) -> [UInt8] {
        var call = text.uppercased()
        var ssid = 0
        if let dash = call.firstIndex(of: "-") {
            let suffix = call[call.index(after: dash)...]
            ssid = Int(suffix) ?? 0
            call = String(call[..<dash])
        }
        let padded = call.padding(toLength: 6, withPad: " ", startingAt: 0)
        var out: [UInt8] = []
        for ch in padded.utf8.prefix(6) {
            out.append(ch << 1)
        }
        // SSID byte: extension bit 0, SSID in bits 1-4, reserved bits set.
        out.append(0x60 | UInt8((ssid & 0x0F) << 1))
        return out
    }

    public static func parse(_ bytes: [UInt8]) -> AX25Frame? {
        guard bytes.count >= 18, fcsValid(bytes) else { return nil }
        let body = Array(bytes.dropLast(2))
        var index = 0
        var addresses: [String] = []
        while index + 7 <= body.count {
            let field = Array(body[index..<(index + 7)])
            let call = String(bytes: field[0..<6].map { $0 >> 1 }, encoding: .ascii)?
                .trimmingCharacters(in: .whitespaces) ?? "?"
            let ssidByte = field[6]
            let ssid = Int((ssidByte >> 1) & 0x0F)
            addresses.append(ssid == 0 ? call : "\(call)-\(ssid)")
            index += 7
            if ssidByte & 0x01 == 1 { break }
        }
        guard addresses.count >= 2, index + 2 <= body.count else { return nil }
        let control = body[index]
        index += 1
        var pid: UInt8 = 0
        if control == 0x03 {
            guard index < body.count else { return nil }
            pid = body[index]
            index += 1
        }
        let info = Array(body[index...])
        return AX25Frame(destination: addresses[0],
                         source: addresses[1],
                         digipeaters: Array(addresses.dropFirst(2)),
                         control: control,
                         pid: pid,
                         info: info,
                         raw: bytes)
    }
}

public struct AX25Frame: Sendable, Equatable {
    public var destination: String
    public var source: String
    public var digipeaters: [String]
    public var control: UInt8
    public var pid: UInt8
    public var info: [UInt8]
    public var raw: [UInt8]

    public var infoText: String {
        String(bytes: info, encoding: .utf8)
            ?? String(bytes: info.filter { $0 >= 32 && $0 < 127 }, encoding: .ascii)
            ?? ""
    }
}
