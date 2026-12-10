import Foundation

/// One measured pulse: carrier on for `onMicroseconds`, then off for
/// `offMicroseconds`.
public struct OOKPulse: Sendable, Equatable {
    public var onMicroseconds: Double
    /// Measured low period. Zero when the carrier was still keyed as the
    /// capture closed, in which case `offMeasured` is false: the low period is
    /// unknown, not zero, and nothing may substitute a typical value for it.
    public var offMicroseconds: Double
    public var offMeasured: Bool
    public var amplitude: Float

    public init(onMicroseconds: Double,
                offMicroseconds: Double,
                offMeasured: Bool = true,
                amplitude: Float = 0) {
        self.onMicroseconds = onMicroseconds
        self.offMicroseconds = offMicroseconds
        self.offMeasured = offMeasured
        self.amplitude = amplitude
    }
}

/// How a sub-GHz burst is modulated. OOK switches the carrier; FSK keeps the
/// envelope steady and shifts frequency, so it cannot be sliced into pulses.
public enum BurstModulation: String, Codable, Sendable, Equatable {
    case ook
    case fsk
    case unknown

    public var title: String {
        switch self {
        case .ook: return "OOK"
        case .fsk: return "FSK"
        case .unknown: return "Unclassified"
        }
    }
}

/// Pulse-width histogram for bursts no protocol family explains. macRF shows
/// the measured timings rather than inventing bits.
public struct BurstTimingHistogram: Sendable, Equatable {
    public struct Bucket: Sendable, Equatable, Identifiable {
        public var microseconds: Int
        public var count: Int
        public var id: Int { microseconds }

        public init(microseconds: Int, count: Int) {
            self.microseconds = microseconds
            self.count = count
        }
    }

    public var buckets: [Bucket]
    public var pulseCount: Int
    public var symbolMicroseconds: Double
    public var longMicroseconds: Double?
    public var syncMicroseconds: Double?
    public var summary: String

    public init(buckets: [Bucket] = [],
                pulseCount: Int = 0,
                symbolMicroseconds: Double = 0,
                longMicroseconds: Double? = nil,
                syncMicroseconds: Double? = nil,
                summary: String = "") {
        self.buckets = buckets
        self.pulseCount = pulseCount
        self.symbolMicroseconds = symbolMicroseconds
        self.longMicroseconds = longMicroseconds
        self.syncMicroseconds = syncMicroseconds
        self.summary = summary
    }
}

/// A frame recognised as a known fixed-code family.
public struct DecodedBurstFrame: Sendable, Equatable {
    public var protocolName: String
    public var bits: String
    public var hex: String
    public var summary: String
    public var fields: [String: String]
    public var symbolMicroseconds: Double

    public init(protocolName: String,
                bits: String,
                hex: String,
                summary: String,
                fields: [String: String] = [:],
                symbolMicroseconds: Double = 0) {
        self.protocolName = protocolName
        self.bits = bits
        self.hex = hex
        self.summary = summary
        self.fields = fields
        self.symbolMicroseconds = symbolMicroseconds
    }
}

public struct BurstDecode: Sendable, Equatable {
    public var frames: [DecodedBurstFrame]
    public var histogram: BurstTimingHistogram
    public var symbolMicroseconds: Double
    public var syncMicroseconds: Double?
    public var repeatCount: Int
    public var summary: String
    public var classification: String

    public init(frames: [DecodedBurstFrame] = [],
                histogram: BurstTimingHistogram = BurstTimingHistogram(),
                symbolMicroseconds: Double = 0,
                syncMicroseconds: Double? = nil,
                repeatCount: Int = 1,
                summary: String = "",
                classification: String = "Unclassified") {
        self.frames = frames
        self.histogram = histogram
        self.symbolMicroseconds = symbolMicroseconds
        self.syncMicroseconds = syncMicroseconds
        self.repeatCount = repeatCount
        self.summary = summary
        self.classification = classification
    }
}

/// Decodes fixed-code families from measured pulse timings.
///
/// The published encodings:
/// - **EV1527 / HS1527**: 24 bits, address C0…C19 then keys D0…D3, each bit a
///   high/low pair of 1t:3t ("0") or 3t:1t ("1"), frames opened by a 1t:31t
///   sync pulse and repeated back to back.
/// - **PT2262 / Princeton**: 12 trinary bits, each built from two 16α pulse
///   cycles: two short cycles = 0, two long = 1, a short+long pair = floating
///   (F). The sync is 4α high and 124α low, which is also 1:31 in these units.
///
/// A PT2262 word is a strict subset of EV1527 timing: both transmit 24
/// short/long pulse pairs, so the air interface alone cannot say which encoder
/// made a press. The decoder reports the 24-bit code as EV1527 (address + key)
/// and, whenever the pulses also form legal trinary pairs, includes the
/// PT2262 address/data reading rather than pretending to know the encoder.
public enum BurstProtocolDecoder {
    public static func decode(pulses: [OOKPulse], modulation: BurstModulation) -> BurstDecode {
        let onWidths = pulses.map(\.onMicroseconds).filter { $0 >= 25 && $0 <= 6_000 }
        guard let shortestOn = onWidths.min() else {
            return undecoded(pulses: pulses, modulation: modulation, te: 0, sync: nil)
        }

        // The sync pulse's high is always one short unit; its low is 31 units
        // (EV1527 and PT2262 alike). Using the sync high for t keeps the
        // estimate honest even when every data bit is long.
        let syncPair = pulses.first {
            $0.offMicroseconds > shortestOn * 8
                && $0.offMicroseconds < shortestOn * 80
                && $0.onMicroseconds <= shortestOn * 2
        }
        var te = syncPair?.onMicroseconds ?? shortestOn
        if te < 100 { te = shortestOn }
        let sync = syncPair?.offMicroseconds
        guard te >= 100, te <= 3_000 else {
            return undecoded(pulses: pulses, modulation: modulation, te: te, sync: sync)
        }

        // Split on the long sync low. Every data bit's low is at most 3t, so an
        // 8t threshold cannot cut a frame in the middle.
        var segments: [[OOKPulse]] = []
        var current: [OOKPulse] = []
        var sawSync = false
        for pulse in pulses {
            if pulse.offMicroseconds > te * 8 {
                if sawSync, !current.isEmpty { segments.append(current) }
                current = []
                sawSync = true
                continue
            }
            if sawSync { current.append(pulse) }
        }
        if sawSync, !current.isEmpty { segments.append(current) }

        let histogram = makeHistogram(pulses: pulses, te: te, sync: sync)
        var decoded: [DecodedBurstFrame] = []
        for segment in segments {
            guard let frame = decodeFrame(segment, te: te) else { continue }
            if !decoded.contains(where: { $0.hex == frame.hex && $0.protocolName == frame.protocolName }) {
                decoded.append(frame)
            }
        }

        if let first = decoded.first {
            let repeatCount = max(1, segments.count)
            return BurstDecode(frames: decoded,
                               histogram: histogram,
                               symbolMicroseconds: te,
                               syncMicroseconds: sync,
                               repeatCount: repeatCount,
                               summary: first.summary,
                               classification: "\(modulation.title) · \(first.protocolName)")
        }
        return undecoded(pulses: pulses, modulation: modulation, te: te, sync: sync, histogram: histogram)
    }

    private static func undecoded(pulses: [OOKPulse],
                                  modulation: BurstModulation,
                                  te: Double,
                                  sync: Double?,
                                  histogram: BurstTimingHistogram? = nil) -> BurstDecode {
        let timing = histogram ?? makeHistogram(pulses: pulses, te: te, sync: sync)
        let symbol = te > 0 ? String(format: "%.0f µs", te) : "unknown"
        let summary: String
        let classification: String
        if modulation == .fsk {
            summary = "FSK, unrecognised encoding — constant envelope, symbol \(symbol)"
            classification = "FSK, unrecognised encoding"
        } else {
            summary = "OOK, unrecognised protocol — \(pulses.count) pulses, symbol ≈ \(symbol)"
            classification = "OOK, unrecognised protocol"
        }
        return BurstDecode(frames: [],
                           histogram: timing,
                           symbolMicroseconds: te,
                           syncMicroseconds: sync,
                           repeatCount: 1,
                           summary: summary,
                           classification: classification)
    }

    private static func makeHistogram(pulses: [OOKPulse],
                                      te: Double,
                                      sync: Double?) -> BurstTimingHistogram {
        var counts: [Int: Int] = [:]
        for pulse in pulses {
            for width in [pulse.onMicroseconds, pulse.offMicroseconds] where width > 0 {
                let key = max(10, Int((width / 10).rounded()) * 10)
                counts[key, default: 0] += 1
            }
        }
        let buckets = counts.map { BurstTimingHistogram.Bucket(microseconds: $0.key, count: $0.value) }
            .sorted { $0.microseconds < $1.microseconds }
        let long = buckets.map(\.microseconds)
            .filter { te > 0 && Double($0) > te * 1.8 && Double($0) < te * 8 }
            .max()
            .map(Double.init)
        var parts = ["\(pulses.count) pulses"]
        if te > 0 { parts.append("short \(Int(te.rounded())) µs") }
        if let long { parts.append("long \(Int(long.rounded())) µs") }
        if let sync { parts.append("sync \(Int(sync.rounded())) µs") }
        return BurstTimingHistogram(buckets: Array(buckets.prefix(12)),
                                    pulseCount: pulses.count,
                                    symbolMicroseconds: te,
                                    longMicroseconds: long,
                                    syncMicroseconds: sync,
                                    summary: parts.joined(separator: " · "))
    }

    // MARK: - Frame decoding

    /// "S" = short high + long low (a 0 cycle), "L" = long high + short low
    /// (a 1 cycle). Anything else means this is not a fixed-code frame.
    private static func shape(_ pulse: OOKPulse, te: Double) -> Character? {
        let onShort = abs(pulse.onMicroseconds - te) <= te * 0.55
        let onLong = abs(pulse.onMicroseconds - 3 * te) <= te * 1.15
        let offShort = abs(pulse.offMicroseconds - te) <= te * 0.55
        let offLong = abs(pulse.offMicroseconds - 3 * te) <= te * 1.15
        if onShort && offLong { return "S" }
        if onLong && offShort { return "L" }
        return nil
    }

    private static func decodeFrame(_ pulses: [OOKPulse], te: Double) -> DecodedBurstFrame? {
        guard pulses.count == 24 else { return nil }
        var shapes: [Character] = []
        shapes.reserveCapacity(24)
        for pulse in pulses {
            guard let shape = shape(pulse, te: te) else { return nil }
            shapes.append(shape)
        }
        return fixedCode(shapes: shapes, te: te)
    }

    /// Both families send 24 short/long pairs, so the decoded frame carries the
    /// EV1527 reading (address + key, the common fixed-code remote) and the
    /// PT2262 trinary reading when the same pulses form legal trinary pairs.
    private static func fixedCode(shapes: [Character], te: Double) -> DecodedBurstFrame {
        let bitValues = shapes.map { $0 == "L" ? 1 : 0 }
        let bits = bitValues.map(String.init).joined()
        var address = 0
        for index in 0..<20 {
            address |= bitValues[index] << index
        }
        var button = 0
        for index in 0..<4 {
            button |= bitValues[20 + index] << index
        }
        // The 24-bit word is address in bits 0…19 and key in bits 20…23, so
        // its numeric value is address | (key << 20).
        let code = address | (button << 20)
        let hex = String(format: "0x%06X", code)
        let key = keyLabel(button)

        // PT2262 trinary pairs: two short cycles = 0, two long = 1, short+long
        // = floating (F). Long+short is not a legal trit, which happens when an
        // EV1527 bit pair runs 1 then 0.
        var trits: [Character] = []
        var trinaryValid = true
        var index = 0
        while index < 24 {
            let first = shapes[index]
            let second = shapes[index + 1]
            if first == "S", second == "S" {
                trits.append("0")
            } else if first == "L", second == "L" {
                trits.append("1")
            } else if first == "S", second == "L" {
                trits.append("F")
            } else {
                trinaryValid = false
                break
            }
            index += 2
        }

        let protocolName = trinaryValid ? "EV1527 / PT2262" : "EV1527/HS1527"
        var fields: [String: String] = ["protocol": protocolName,
                                        "ev1527 address": String(format: "0x%05X", address),
                                        "ev1527 key": key,
                                        "button": String(format: "0x%X", button),
                                        "code": hex,
                                        "symbol": String(format: "%.0f µs", te)]
        var summary = String(format: "EV1527 · address 0x%05X · key %@", address, key)

        if trinaryValid {
            let tritString = String(trits)
            let tritData = trits.suffix(4).map { $0 == "1" ? "1" : "0" }
            let dataValue = tritData.reduce(0) { ($0 << 1) | ($1 == "1" ? 1 : 0) }
            fields["trits"] = tritString
            fields["pt2262 address"] = String(trits.prefix(8))
            fields["pt2262 data"] = String(format: "0x%X", dataValue)
            summary += String(format: " · PT2262 A=%@ D=0x%X", String(trits.prefix(8)), dataValue)
        }

        return DecodedBurstFrame(protocolName: protocolName,
                                 bits: bits,
                                 hex: hex,
                                 summary: summary,
                                 fields: fields,
                                 symbolMicroseconds: te)
    }

    private static func keyLabel(_ value: Int) -> String {
        switch value {
        case 1: return "K0"
        case 2: return "K1"
        case 4: return "K2"
        case 8: return "K3"
        case 15: return "K0–K3"
        default: return String(format: "0x%X", value)
        }
    }
}

/// A captured sub-GHz burst with the timing fingerprint and, when recognised,
/// the decoded fixed-code frame.
public struct OOKBurst: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public var timestamp: Date
    /// Absolute frequency the burst was measured on (tuned centre plus the
    /// measured carrier offset). A replay transmits here, never at whatever
    /// the receiver happens to be tuned to later.
    public var frequency: Double
    /// Rate the burst was sampled at, so a replay reproduces its timing at the
    /// same rate instead of assuming one.
    public var sampleRate: Double
    public var pulses: [OOKPulse]
    public var classification: String
    public var baseUnitMicroseconds: Double
    public var bitString: String
    public var carrierOffset: Double
    public var peakAmplitude: Float
    public var durationMicroseconds: Double
    public var repeatCount: Int
    public var modulation: BurstModulation
    public var decodedFrames: [DecodedBurstFrame]
    public var timingHistogram: BurstTimingHistogram?
    public var summary: String

    public init(timestamp: Date,
                frequency: Double,
                sampleRate: Double,
                pulses: [OOKPulse],
                classification: String,
                baseUnitMicroseconds: Double,
                bitString: String,
                carrierOffset: Double,
                peakAmplitude: Float,
                durationMicroseconds: Double,
                repeatCount: Int,
                modulation: BurstModulation = .ook,
                decodedFrames: [DecodedBurstFrame] = [],
                timingHistogram: BurstTimingHistogram? = nil,
                summary: String = "") {
        self.timestamp = timestamp
        self.frequency = frequency
        self.sampleRate = sampleRate
        self.pulses = pulses
        self.classification = classification
        self.baseUnitMicroseconds = baseUnitMicroseconds
        self.bitString = bitString
        self.carrierOffset = carrierOffset
        self.peakAmplitude = peakAmplitude
        self.durationMicroseconds = durationMicroseconds
        self.repeatCount = repeatCount
        self.modulation = modulation
        self.decodedFrames = decodedFrames
        self.timingHistogram = timingHistogram
        self.summary = summary
    }

    public var frequencyDescription: String {
        String(format: "%+.1f kHz", carrierOffset / 1000)
    }
}
