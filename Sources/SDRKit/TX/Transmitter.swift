import Foundation

public enum TransmitWaveform: String, CaseIterable, Codable, Sendable, Identifiable {
    case cw
    case fmTone
    case amTone
    case twoTone
    case chirp
    case noise

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cw: return "CW carrier"
        case .fmTone: return "FM tone"
        case .amTone: return "AM tone"
        case .twoTone: return "Two-tone test"
        case .chirp: return "Chirp sweep"
        case .noise: return "Noise"
        }
    }

    public var detail: String {
        switch self {
        case .cw: return "Unmodulated carrier for path and antenna checks."
        case .fmTone: return "Single tone at a chosen deviation."
        case .amTone: return "Amplitude modulated carrier."
        case .twoTone: return "Classic two-tone intermodulation test."
        case .chirp: return "Linear sweep across the selected span."
        case .noise: return "Band-limited noise for coverage tests."
        }
    }
}

public struct TransmitPlan: Sendable, Equatable {
    public var frequency: Double
    public var sampleRate: Double
    public var gainDB: Double
    public var waveform: TransmitWaveform
    public var toneHz: Double
    public var deviationHz: Double
    public var amplitude: Float
    public var duration: TimeInterval
    public var looping: Bool
    /// Measured pulse train for a captured OOK fingerprint. When this is not
    /// empty the generator emits these pulses instead of a tone waveform, so a
    /// replayed burst uses exactly the timing the analyser measured.
    public var ookPulses: [OOKPulse]

    public init(frequency: Double,
                sampleRate: Double = 2_000_000,
                gainDB: Double = 20,
                waveform: TransmitWaveform = .cw,
                toneHz: Double = 1_000,
                deviationHz: Double = 2_500,
                amplitude: Float = 0.3,
                duration: TimeInterval = 5,
                looping: Bool = false,
                ookPulses: [OOKPulse] = []) {
        self.frequency = frequency
        self.sampleRate = sampleRate
        self.gainDB = gainDB
        self.waveform = waveform
        self.toneHz = toneHz
        self.deviationHz = deviationHz
        self.amplitude = amplitude
        self.duration = duration
        self.looping = looping
        self.ookPulses = ookPulses
    }

    public var isBurstReplay: Bool { !ookPulses.isEmpty }

    /// A replay plan for a captured burst: the frequency it was measured on and
    /// the measured pulses, at the rate it was sampled at. Returns nil when the
    /// burst carries no measured frequency, no measured rate or no pulses, so no
    /// caller can invent a place to transmit.
    public static func replay(of burst: OOKBurst,
                              capabilities: DeviceCapabilities,
                              gainDB: Double = 20) -> TransmitPlan? {
        guard burst.frequency > 0, !burst.pulses.isEmpty, burst.sampleRate > 0 else { return nil }
        // The measured capture rate, capped by the radio's published maximum.
        // No rate or span of our own is invented here.
        let ceiling = capabilities.maxSampleRate > 0 ? capabilities.maxSampleRate : burst.sampleRate
        let rate = min(burst.sampleRate, ceiling)
        return TransmitPlan(frequency: burst.frequency,
                            sampleRate: rate,
                            gainDB: gainDB,
                            waveform: .cw,
                            amplitude: 0.4,
                            duration: max(burst.durationMicroseconds / 1_000_000, 0.001),
                            ookPulses: burst.pulses)
    }
}

public enum TransmitIssue: Error, Equatable, Sendable {
    case blocking(String)
    case advisory(String)

    public var isBlocking: Bool {
        if case .blocking = self { return true }
        return false
    }

    public var message: String {
        switch self {
        case .blocking(let m), .advisory(let m): return m
        }
    }
}

/// Validation never hides a legal capability: it blocks only what the hardware
/// cannot physically do, and advises where a licence or power limit applies.
public enum TransmitSafety {
    public static func issues(plan: TransmitPlan,
                              capabilities: DeviceCapabilities,
                              region: Region) -> [TransmitIssue] {
        var out: [TransmitIssue] = []

        // An unopened radio has reported nothing. Say that, rather than
        // claiming it has no transmit path or a zero sample-rate ceiling.
        if !capabilities.isKnown {
            out.append(.blocking("This radio's capabilities are unknown until SoapySDR opens it, so macRF cannot confirm it can transmit here."))
        } else {
            if !capabilities.canTransmit {
                out.append(.blocking("This receiver has no transmit path."))
            } else if !capabilities.txRanges.contains(where: { $0.contains(plan.frequency) }) {
                out.append(.blocking("\(FrequencyRange.format(plan.frequency)) is outside this radio's transmit range."))
            }
            if capabilities.maxSampleRate > 0 && plan.sampleRate > capabilities.maxSampleRate {
                out.append(.blocking("Requested sample rate exceeds the radio's maximum."))
            }
        }
        if plan.amplitude > 0.95 {
            out.append(.advisory("Near full-scale drive causes spectral splatter; 0.2–0.4 is typical."))
        }
        if plan.gainDB > 40 {
            out.append(.advisory("High transmit gain may overdrive the amplifier and distort the signal."))
        }

        // Frequency-specific orientation, not enforcement.
        switch plan.frequency {
        case 108e6...137e6:
            out.append(.advisory("Aeronautical band: transmitting is restricted to licensed aviation users."))
        case 156e6...163e6:
            out.append(.advisory("Marine band: a ship station licence or coast station authorisation is required."))
        case 88e6...108e6:
            out.append(.advisory("Broadcast FM band: unlicensed transmission is not permitted in most countries."))
        case 300e6...1000e6:
            out.append(.advisory("Keep within the local licence-free power and duty-cycle limits (e.g. ISM rules)."))
        default:
            break
        }
        if plan.duration > 60 {
            out.append(.advisory("Long transmissions can overheat compact SDR front ends."))
        }
        out.append(.advisory("\(region.displayName): \(region.licensingNote)"))
        return out
    }

    public static func canStart(plan: TransmitPlan,
                                capabilities: DeviceCapabilities,
                                region: Region) -> Bool {
        !issues(plan: plan, capabilities: capabilities, region: region).contains { $0.isBlocking }
    }
}

/// Everything a transmit path needs to be allowed to start. The app builds one
/// of these from the radio that will actually key up, and `TransmitGate` is the
/// single place that decides.
public struct TransmitRequest: Sendable {
    public var plan: TransmitPlan
    /// The capabilities of the radio that will transmit, not of some other
    /// radio that happens to be selected in the UI.
    public var capabilities: DeviceCapabilities
    public var region: Region
    public var acknowledged: Bool

    public init(plan: TransmitPlan,
                capabilities: DeviceCapabilities,
                region: Region,
                acknowledged: Bool) {
        self.plan = plan
        self.capabilities = capabilities
        self.region = region
        self.acknowledged = acknowledged
    }
}

/// The one transmit gate. Every route — the Broadcast panel, a replayed burst
/// and anything added later — authorises through here, so a new route cannot
/// reach the radio while bypassing the acknowledgement or the TX range.
public enum TransmitGate {
    public static func authorize(_ request: TransmitRequest) -> Result<TransmitPlan, TransmitIssue> {
        guard request.acknowledged else {
            return .failure(.blocking("Open Settings → Licensing and acknowledge the transmit notice first."))
        }
        if let blocking = TransmitSafety.issues(plan: request.plan,
                                                capabilities: request.capabilities,
                                                region: request.region).first(where: { $0.isBlocking }) {
            return .failure(blocking)
        }
        return .success(request.plan)
    }
}

/// Carrier and tone state carried between blocks of one transmission.
public struct TransmitState: Sendable {
    public var carrierPhase: Float = 0
    public var tonePhase: Float = 0
    public var secondPhase: Float = 0
    public var rng: SplitMix64

    public init(seed: UInt64 = 0x9E3779B97F4A7C15) {
        self.rng = SplitMix64(seed: seed)
    }
}

/// The only waveform generator in the app. Every transmit route renders through
/// `renderSession`, so what the radio writes is exactly what the tests render.
public enum WaveformGenerator {
    /// Generates one block of transmit IQ for a plan.
    public static func render(plan: TransmitPlan,
                              count: Int,
                              state: inout TransmitState,
                              startSample: Int = 0) -> IQBlock {
        var out = IQBlock()
        out.reserveCapacity(count)
        let rate = plan.sampleRate
        let twoPi = Float(2 * Double.pi)

        // Short raised-cosine ramp avoids key clicks at burst edges.
        let rampSamples = max(1, Int(rate * 0.005))
        let totalSamples = max(1, Int(plan.duration * rate))

        for n in 0..<count {
            let global = startSample + n
            let local = global % totalSamples
            let progress = Double(local) / Double(totalSamples)

            var envelope = plan.amplitude
            if global < rampSamples {
                envelope *= Float(global) / Float(rampSamples)
            }
            let remaining = totalSamples - local
            if remaining < rampSamples {
                envelope *= Float(max(remaining, 0)) / Float(rampSamples)
            }

            switch plan.waveform {
            case .cw:
                out.append(IQSample(i: envelope, q: 0))
            case .amTone:
                let modulation = 0.5 + 0.5 * sin(state.tonePhase)
                out.append(IQSample(i: envelope * modulation, q: 0))
                state.tonePhase += twoPi * Float(plan.toneHz / rate)
            case .fmTone:
                state.carrierPhase += twoPi * Float(plan.deviationHz / rate) * sin(state.tonePhase)
                state.tonePhase += twoPi * Float(plan.toneHz / rate)
                out.append(IQSample(magnitude: envelope, phase: state.carrierPhase))
            case .twoTone:
                let deviation = twoPi * Float(plan.deviationHz / rate * 0.5)
                state.carrierPhase += deviation * (sin(state.tonePhase) + sin(state.secondPhase))
                state.tonePhase += twoPi * Float(plan.toneHz / rate)
                state.secondPhase += twoPi * Float(plan.toneHz * 1.4 / rate)
                out.append(IQSample(magnitude: envelope, phase: state.carrierPhase))
            case .chirp:
                // Linear sweep across `deviationHz`, centred on `toneHz`.
                let instantaneous = plan.toneHz + (progress - 0.5) * plan.deviationHz
                state.carrierPhase += twoPi * Float(instantaneous / rate)
                out.append(IQSample(magnitude: envelope, phase: state.carrierPhase))
            case .noise:
                out.append(IQSample(i: state.rng.nextGaussian() * envelope * 0.5,
                                    q: state.rng.nextGaussian() * envelope * 0.5))
            }

            state.carrierPhase = wrap(state.carrierPhase)
            state.tonePhase = wrap(state.tonePhase)
            state.secondPhase = wrap(state.secondPhase)
        }
        return out
    }

    /// The complete transmission as the radio would write it. A captured burst
    /// is synthesised from its measured pulses; every other waveform comes from
    /// the same `render` loop in fixed-size blocks.
    public static func renderSession(plan: TransmitPlan, chunkSize: Int = 4_096) -> [IQBlock] {
        if plan.isBurstReplay {
            let iq = TransmitSynthesis.ookBurst(sampleRate: plan.sampleRate,
                                                amplitude: plan.amplitude,
                                                pulses: plan.ookPulses.map {
                                                    (onUS: $0.onMicroseconds, offUS: $0.offMicroseconds)
                                                })
            return [iq]
        }

        let totalFrames = Int(min(max(plan.duration, 0.1), 20) * plan.sampleRate)
        var state = TransmitState()
        var blocks: [IQBlock] = []
        var start = 0
        while start < totalFrames {
            let count = min(max(chunkSize, 1), totalFrames - start)
            blocks.append(render(plan: plan, count: count, state: &state, startSample: start))
            start += count
        }
        return blocks
    }

    /// The exact interleaved CF32 samples the TX stream receives, in the
    /// write-sized chunks `SoapyIQSource` hands to the bridge. The app target
    /// performs no conversion of its own, so the bytes on air are these bytes.
    public static func interleavedChunks(plan: TransmitPlan,
                                         chunkSize: Int = 4_096) -> [[Float]] {
        let limit = max(chunkSize, 1)
        var chunks: [[Float]] = []
        for block in renderSession(plan: plan, chunkSize: limit) {
            var offset = 0
            while offset < block.count {
                let frames = min(limit, block.count - offset)
                var samples = [Float](repeating: 0, count: frames * 2)
                for index in 0..<frames {
                    let sample = block[offset + index]
                    samples[index * 2] = sample.i
                    samples[index * 2 + 1] = sample.q
                }
                chunks.append(samples)
                offset += frames
            }
        }
        return chunks
    }

    private static func wrap(_ phase: Float) -> Float {
        if phase > SignalMath.twoPi { return phase - SignalMath.twoPi }
        if phase < -SignalMath.twoPi { return phase + SignalMath.twoPi }
        return phase
    }
}
