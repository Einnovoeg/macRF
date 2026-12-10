import Foundation

/// Capabilities the UI can enable or grey out for a selected radio.
public enum ReceiverFeature: String, CaseIterable, Codable, Sendable, Identifiable {
    case audio
    case waterfall
    case scanner
    case recording
    case adsb
    case aprs
    case pocsag
    case ais
    case rds
    case eas
    case ism
    case ook
    case apt
    case tv
    case dab
    case gps
    case hf
    case sstv
    case transmit

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .audio: return "Audio demodulation"
        case .waterfall: return "Spectrum & waterfall"
        case .scanner: return "Channel scanner"
        case .recording: return "IQ recording"
        case .adsb: return "ADS-B aircraft"
        case .aprs: return "APRS / packet"
        case .pocsag: return "POCSAG pagers"
        case .ais: return "AIS marine"
        case .rds: return "RDS station data"
        case .eas: return "EAS / SAME alerts"
        case .ism: return "ISM sensors (rtl_433)"
        case .ook: return "RF remote & burst analysis"
        case .apt: return "Weather satellite APT"
        case .tv: return "Broadcast television"
        case .dab: return "DAB / DAB+ radio"
        case .gps: return "GNSS / GPS L1"
        case .hf: return "HF utility & shortwave"
        case .sstv: return "SSTV images"
        case .transmit: return "Transmit"
        }
    }
}

/// How a feature actually produces data. Anything that is not `native` has no
/// in-app decoder, so the UI must label it instead of offering a toggle that
/// would silently do nothing.
public enum FeatureProcessing: String, Codable, Sendable, CaseIterable {
    /// Demodulated and decoded inside SDRKit from live IQ.
    case native
    /// A helper process supplies the physical layer; macRF parses its stdout.
    case externalTool
    /// macRF tunes, records and shows live IQ, but no decoder is bundled.
    case captureOnly
}

public extension ReceiverFeature {
    var processing: FeatureProcessing {
        switch self {
        case .audio, .waterfall, .scanner, .recording, .adsb, .aprs, .pocsag, .rds, .eas, .ook, .transmit:
            return .native
        case .ais, .ism:
            return .externalTool
        case .apt, .tv, .dab, .gps, .hf, .sstv:
            return .captureOnly
        }
    }

    /// True only when the receiver pipeline has a decoder for this feature.
    var hasNativeDecoder: Bool { processing == .native }
}

public struct FeatureRequirement: Sendable {
    public var minimumBandwidth: Double
    public var ranges: [FrequencyRange]      // any of these must be reachable
    public var requiresTransmit: Bool
    public var minimumBits: Int
    public var explanation: String
}

public enum FeatureAvailability: Equatable, Sendable {
    case available
    case limited(String)
    case unavailable(String)

    public var isAvailable: Bool {
        if case .unavailable = self { return false }
        return true
    }

    public var reason: String? {
        switch self {
        case .available: return nil
        case .limited(let r), .unavailable(let r): return r
        }
    }

    public var label: String {
        switch self {
        case .available: return "Ready"
        case .limited: return "Limited"
        case .unavailable: return "Not available"
        }
    }
}

public enum CapabilityEngine {
    public static func requirement(for feature: ReceiverFeature) -> FeatureRequirement {
        switch feature {
        case .audio:
            return FeatureRequirement(minimumBandwidth: 3_000, ranges: [], requiresTransmit: false,
                                      minimumBits: 8, explanation: "Any tuner can demodulate audio.")
        case .waterfall:
            return FeatureRequirement(minimumBandwidth: 200_000, ranges: [], requiresTransmit: false,
                                      minimumBits: 8, explanation: "Needs at least 200 kHz of spectrum.")
        case .scanner:
            return FeatureRequirement(minimumBandwidth: 8_000, ranges: [], requiresTransmit: false,
                                      minimumBits: 8, explanation: "Needs a tunable receiver.")
        case .recording:
            return FeatureRequirement(minimumBandwidth: 200_000, ranges: [], requiresTransmit: false,
                                      minimumBits: 8, explanation: "Records raw IQ from the active stream.")
        case .adsb:
            return FeatureRequirement(minimumBandwidth: 1_800_000,
                                      ranges: [FrequencyRange(1085e6, 1095e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "1090 MHz with at least 1.8 MHz of instantaneous bandwidth.")
        case .aprs:
            return FeatureRequirement(minimumBandwidth: 12_500,
                                      ranges: [FrequencyRange(144e6, 146e6), FrequencyRange(430e6, 440e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "144.39/144.80 MHz with a 12.5 kHz channel.")
        case .pocsag:
            return FeatureRequirement(minimumBandwidth: 12_500,
                                      ranges: [FrequencyRange(148e6, 174e6),
                                               FrequencyRange(448e6, 470e6),
                                               FrequencyRange(925e6, 935e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "A paging allocation with a 12.5 kHz channel.")
        case .ais:
            return FeatureRequirement(minimumBandwidth: 25_000,
                                      ranges: [FrequencyRange(161.9e6, 162.1e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "161.975/162.025 MHz marine AIS channels.")
        case .rds:
            return FeatureRequirement(minimumBandwidth: 180_000,
                                      ranges: [FrequencyRange(87.5e6, 108e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "RDS rides on the 57 kHz subcarrier of an FM broadcast station; tune a 200 kHz WFM channel.")
        case .eas:
            return FeatureRequirement(minimumBandwidth: 12_500,
                                      ranges: [FrequencyRange(162.4e6, 162.55e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "NOAA Weather Radio and EAS stations send SAME headers on the seven 162 MHz weather channels.")
        case .ism:
            return FeatureRequirement(minimumBandwidth: 1_000_000,
                                      ranges: [FrequencyRange(300e6, 950e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "ISM bands around 315/433/868/915 MHz with ~1 MHz of bandwidth.")
        case .ook:
            return FeatureRequirement(minimumBandwidth: 1_000_000,
                                      ranges: [FrequencyRange(300e6, 950e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "Sub-GHz remotes live around 315/433/868/915 MHz; ~1 MHz of bandwidth resolves their short pulses.")
        case .apt:
            return FeatureRequirement(minimumBandwidth: 40_000,
                                      ranges: [FrequencyRange(137e6, 138e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "137 MHz weather satellites with a 40 kHz channel.")
        case .tv:
            return FeatureRequirement(minimumBandwidth: 6_000_000,
                                      ranges: [FrequencyRange(470e6, 700e6), FrequencyRange(54e6, 216e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "A 6–8 MHz TV channel requires 6 MHz+ of instantaneous bandwidth.")
        case .dab:
            return FeatureRequirement(minimumBandwidth: 1_600_000,
                                      ranges: [FrequencyRange(174e6, 240e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "Band III DAB ensembles are ~1.54 MHz wide.")
        case .gps:
            return FeatureRequirement(minimumBandwidth: 2_000_000,
                                      ranges: [FrequencyRange(1575.0e6, 1575.9e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "L1 at 1575.42 MHz; an active antenna and bias tee are strongly recommended.")
        case .hf:
            return FeatureRequirement(minimumBandwidth: 3_000,
                                      ranges: [FrequencyRange(100_000, 900_000)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "Needs continuous coverage below 1 MHz: direct sampling, an HF receiver or an upconverter.")
        case .sstv:
            return FeatureRequirement(minimumBandwidth: 3_000,
                                      ranges: [FrequencyRange(3e6, 30e6), FrequencyRange(144e6, 146e6)],
                                      requiresTransmit: false, minimumBits: 8,
                                      explanation: "HF or VHF narrowband voice channel.")
        case .transmit:
            return FeatureRequirement(minimumBandwidth: 200_000,
                                      ranges: [FrequencyRange(1e6, 6e9)],
                                      requiresTransmit: true, minimumBits: 8,
                                      explanation: "Requires a transmitter-capable SDR with TX coverage.")
        }
    }

    public static func evaluate(_ feature: ReceiverFeature,
                                on capabilities: DeviceCapabilities) -> FeatureAvailability {
        let req = requirement(for: feature)

        // Nothing has been reported yet. Say "unknown" rather than claiming the
        // radio delivers 0 Hz or has no transmit path.
        guard capabilities.isKnown else {
            return .unavailable("Capabilities are unknown until SoapySDR opens this radio.")
        }

        if req.requiresTransmit && !capabilities.canTransmit {
            return .unavailable("This receiver has no transmit path.")
        }
        if capabilities.maxBandwidth < req.minimumBandwidth {
            return .unavailable("Needs \(FrequencyRange.format(req.minimumBandwidth)) of bandwidth; this radio delivers \(FrequencyRange.format(capabilities.maxBandwidth)).")
        }
        if capabilities.adcBits > 0 && capabilities.adcBits < req.minimumBits {
            return .unavailable("Needs at least a \(req.minimumBits)-bit converter.")
        }

        guard !req.ranges.isEmpty else {
            return capabilities.maxBandwidth >= req.minimumBandwidth ? .available
                : .limited("Narrow instantaneous bandwidth; some views will be cropped.")
        }

        let reachable = req.ranges.filter { target in
            capabilities.rxRanges.contains { $0.overlaps(target) }
        }
        if reachable.isEmpty {
            let target = req.ranges.map { $0.display }.joined(separator: " or ")
            return .unavailable("Tuning range does not reach \(target).")
        }

        // Warn when the required bandwidth is more than half the available span.
        if req.minimumBandwidth > capabilities.maxBandwidth * 0.8 {
            return .limited("Works, but uses almost the radio's entire bandwidth.")
        }
        return .available
    }

    public static func evaluate(channelBandwidth: Double,
                               frequency: Double,
                               on capabilities: DeviceCapabilities) -> FeatureAvailability {
        guard capabilities.isKnown else {
            return .unavailable("Capabilities are unknown until SoapySDR opens this radio.")
        }
        guard capabilities.canTune(frequency) else {
            return .unavailable("\(FrequencyRange.format(frequency)) is outside this radio's tuning range.")
        }
        if channelBandwidth > capabilities.maxBandwidth {
            return .unavailable("Channel is \(FrequencyRange.format(channelBandwidth)); this radio delivers \(FrequencyRange.format(capabilities.maxBandwidth)).")
        }
        return .available
    }

    public static func availableFeatures(on capabilities: DeviceCapabilities) -> [ReceiverFeature] {
        ReceiverFeature.allCases.filter { evaluate($0, on: capabilities).isAvailable }
    }
}
