import Foundation

/// Mode S framing: bit extraction, CRC-24 and DF17/18 extended squitter parsing.
/// References: ICAO Annex 10 Vol IV, DO-260B, and the public dump1090 decoder.
public enum ModeS {
    public static let polynomial: UInt32 = 0xFFF409

    /// Builds an integer from a big-endian bit range.
    public static func value(_ bits: [UInt8], _ range: Range<Int>) -> UInt32 {
        var v: UInt32 = 0
        for i in range where i < bits.count && i >= 0 {
            v = (v << 1) | UInt32(bits[i] & 1)
        }
        return v
    }

    /// CRC-24 remainder over a bit sequence using the Mode S generator.
    public static func crc(bits: ArraySlice<UInt8>) -> UInt32 {
        var crc: UInt32 = 0
        for bit in bits {
            let top = (crc >> 23) & 1
            crc = ((crc << 1) & 0xFFFFFF)
            if (top ^ UInt32(bit & 1)) == 1 {
                crc ^= polynomial
            }
        }
        return crc
    }

    /// Extracts the 24-bit parity field of a frame.
    public static func parityField(_ bits: [UInt8]) -> UInt32 {
        guard bits.count >= 56 else { return 0 }
        return value(bits, (bits.count - 24)..<bits.count)
    }

    /// Validates a DF17/18 extended squitter (parity is a pure CRC).
    public static func validateExtendedSquitter(_ bits: [UInt8]) -> Bool {
        guard bits.count == 112 else { return false }
        let computed = crc(bits: bits[0..<(bits.count - 24)])
        return computed == parityField(bits)
    }

    /// Validates any Mode S frame given the known ICAO address (parity XOR address).
    public static func validate(_ bits: [UInt8], icao: UInt32) -> Bool {
        guard bits.count >= 56 else { return false }
        let computed = crc(bits: bits[0..<(bits.count - 24)])
        return (computed ^ icao) == parityField(bits)
    }

    public static func downlinkFormat(_ bits: [UInt8]) -> Int {
        Int(value(bits, 0..<5))
    }

    public static func icaoAddress(_ bits: [UInt8]) -> UInt32 {
        value(bits, 8..<32)
    }

    private static let callsignAlphabet = Array("?ABCDEFGHIJKLMNOPQRSTUVWXYZ????? ???????????????0123456789??????")

    /// Decodes the 8-character identification from a TC 1-4 message.
    public static func callsign(_ me: [UInt8]) -> String {
        guard me.count >= 56 else { return "" }
        var out = ""
        for i in 0..<8 {
            let start = 8 + i * 6
            let idx = Int(value(me, start..<(start + 6)))
            if idx < callsignAlphabet.count {
                let c = callsignAlphabet[idx]
                if c != "?" { out.append(c) }
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Barometric altitude in feet from the 12-bit AC field (Q=1; Q=0 reported raw).
    public static func altitude(feetFromAC12 ac12: UInt32) -> Int? {
        guard ac12 != 0 else { return nil }
        let q = (ac12 >> 4) & 1
        if q == 1 {
            let n = ((ac12 & 0x0FE0) >> 1) | (ac12 & 0x000F)
            return Int(n) * 25 - 1000
        }
        // Gillham-coded altitude: decode the 500/100 ft Gray-coded bands.
        let n = gillham(ac12)
        return n
    }

    /// Gillham (Mode C) decode for the rare Q=0 messages.
    private static func gillham(_ ac12: UInt32) -> Int? {
        func bit(_ n: UInt32) -> Int { Int((ac12 >> n) & 1) }
        let c1 = bit(0), a1 = bit(1), c2 = bit(2), a2 = bit(3), c4 = bit(4), a4 = bit(5)
        let b1 = bit(7), d1 = bit(8), b2 = bit(9), d2 = bit(10), b4 = bit(11), d4 = bit(12)
        _ = d1 // D1 is not part of the 100 ft Gray code on this path
        // 100-foot increments: D2 D4 A1 A2 A4 B1 B2 B4 (Gray code)
        let gray100 = (d2 << 7) | (d4 << 6) | (a1 << 5) | (a2 << 4) | (a4 << 3)
            | (b1 << 2) | (b2 << 1) | b4
        var n100 = 0
        var g = gray100
        while g != 0 {
            n100 ^= g
            g >>= 1
        }
        let fiveHundred = (c1 << 2) | (c2 << 1) | c4
        let fiveHundredGray = [0, 1, 3, 2, 6, 7, 5, 4][min(max(fiveHundred, 0), 7)]
        let value = n100 & 0x7F
        let alt = (fiveHundredGray * 500) + (value % 5) * 100 - 1300
        return alt
    }

    /// 13-bit identity (squawk) from a surveillance identity message.
    public static func squawk(identity: UInt32) -> String {
        func bit(_ n: UInt32) -> UInt32 { (identity >> n) & 1 }
        let c1 = bit(0), a1 = bit(1), c2 = bit(2), a2 = bit(3), c4 = bit(4), a4 = bit(5)
        let b1 = bit(7), d1 = bit(8), b2 = bit(9), d2 = bit(10), b4 = bit(11), d4 = bit(12)
        let a = Int(a4 << 2 | a2 << 1 | a1)
        let b = Int(b4 << 2 | b2 << 1 | b1)
        let c = Int(c4 << 2 | c2 << 1 | c1)
        let d = Int(d4 << 2 | d2 << 1 | d1)
        return String(format: "%d%d%d%d", a, b, c, d)
    }

    /// Velocity report (TC 19).
    public static func velocity(me: [UInt8]) -> (speedKt: Double, trackDeg: Double, verticalFPM: Double)? {
        guard me.count >= 56 else { return nil }
        let subtype = Int(value(me, 5..<8))
        guard subtype >= 1 && subtype <= 4 else { return nil }
        let scale = subtype == 2 || subtype == 4 ? 4.0 : 1.0

        let ewSign = value(me, 13..<14) == 1 ? -1.0 : 1.0
        let ewRaw = Double(value(me, 14..<24))
        let nsSign = value(me, 24..<25) == 1 ? -1.0 : 1.0
        let nsRaw = Double(value(me, 25..<35))

        guard ewRaw != 0 || nsRaw != 0 else { return nil }
        let ew = (ewRaw - 1) * scale * ewSign
        let ns = (nsRaw - 1) * scale * nsSign
        let speed = (ew * ew + ns * ns).squareRoot()
        var track = atan2(ew, ns) * 180 / .pi
        if track < 0 { track += 360 }

        let vrSource = value(me, 35..<36)
        let vrSign = value(me, 36..<37) == 1 ? -1.0 : 1.0
        let vrRaw = Double(value(me, 37..<46))
        let vertical: Double
        if vrRaw == 0 {
            vertical = 0
        } else {
            vertical = (vrRaw - 1) * 64 * vrSign
        }
        _ = vrSource
        return (speed, track, vertical)
    }

    public static func altitude(fromPositionME me: [UInt8]) -> Int? {
        guard me.count >= 56 else { return nil }
        let ac12 = value(me, 8..<20)
        return altitude(feetFromAC12: ac12)
    }

    public static func isAirbornePosition(_ typeCode: Int) -> Bool {
        (9...18).contains(typeCode)
    }

    public static func isIdentification(_ typeCode: Int) -> Bool {
        (1...4).contains(typeCode)
    }
}
