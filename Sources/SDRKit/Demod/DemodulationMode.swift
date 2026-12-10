import Foundation

/// The demodulation families macRF supports. Each mode advertises the
/// channel bandwidth it needs, which feeds device-capability gating.
public enum DemodulationMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case am
    case nfm
    case wfm
    case usb
    case lsb
    case cw

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .am: return "AM"
        case .nfm: return "NFM"
        case .wfm: return "WFM"
        case .usb: return "USB"
        case .lsb: return "LSB"
        case .cw: return "CW"
        }
    }

    public var detail: String {
        switch self {
        case .am: return "Amplitude modulation — airband, shortwave, broadcast MW"
        case .nfm: return "Narrow FM — land mobile, weather radio, APRS, pagers"
        case .wfm: return "Wide FM — broadcast radio with stereo and RDS"
        case .usb: return "Upper sideband — HF voice and data"
        case .lsb: return "Lower sideband — HF amateur voice"
        case .cw: return "Morse code, narrow passband"
        }
    }

    /// Minimum instantaneous bandwidth the SDR must deliver.
    public var requiredBandwidth: Double {
        switch self {
        case .am: return 12_000
        case .nfm: return 15_000
        case .wfm: return 200_000
        case .usb, .lsb: return 3_000
        case .cw: return 1_000
        }
    }

    /// Sample rate the demodulator wants after channelisation.
    public var intermediateRate: Double {
        switch self {
        case .am: return 48_000
        case .nfm: return 48_000
        case .wfm: return 240_000
        case .usb, .lsb: return 48_000
        case .cw: return 48_000
        }
    }

    var isSSB: Bool { self == .usb || self == .lsb }
}

public struct StereoAudio {
    public var left: [Float]
    public var right: [Float]
    public var pilotLocked: Bool
    /// The raw FM multiplex before matrixing. RDS lives at 57 kHz here, so the
    /// decoder needs the composite rather than the demodulated audio.
    public var multiplex: [Float]

    public init(left: [Float], right: [Float], pilotLocked: Bool, multiplex: [Float] = []) {
        self.left = left
        self.right = right
        self.pilotLocked = pilotLocked
        self.multiplex = multiplex
    }

    /// Interleaved stereo, ready for a single ring buffer.
    public func interleaved() -> [Float] {
        var out = [Float]()
        out.reserveCapacity(min(left.count, right.count) * 2)
        for i in 0..<min(left.count, right.count) {
            out.append(left[i])
            out.append(right[i])
        }
        return out
    }
}

/// One-pole de-emphasis (FM audio pre-emphasis inverse).
public struct Deemphasis {
    private var state: Float = 0
    private var alpha: Float = 0.5

    public init() {}

    public mutating func configure(tauMicroseconds: Double, sampleRate: Double) {
        let dt = 1.0 / sampleRate
        let rc = tauMicroseconds * 1e-6
        alpha = Float(dt / (rc + dt))
    }

    public mutating func process(_ input: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: input.count)
        for i in input.indices {
            state += alpha * (input[i] - state)
            out[i] = state
        }
        return out
    }
}
