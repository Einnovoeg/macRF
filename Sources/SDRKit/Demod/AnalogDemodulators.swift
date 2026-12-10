import Foundation

/// Amplitude demodulation: envelope detection with DC blocking and a
/// bandwidth-matched low-pass. Used for airband, shortwave and AM broadcast.
public struct AMDemodulator {
    private var dc: Float = 0
    private var lpf: FIRFilter?
    private var configuredRate: Double = 0
    private var configuredBandwidth: Double = 0

    public init() {}

    public mutating func configure(bandwidth: Double, sampleRate: Double) {
        guard sampleRate != configuredRate || bandwidth != configuredBandwidth else { return }
        configuredRate = sampleRate
        configuredBandwidth = bandwidth
        lpf = FIRFilter.lowpass(cutoff: min(bandwidth / 2, sampleRate * 0.45),
                                sampleRate: sampleRate,
                                taps: 63)
    }

    public mutating func process(_ block: IQBlock, sampleRate: Double, bandwidth: Double) -> [Float] {
        configure(bandwidth: bandwidth, sampleRate: sampleRate)
        var audio = [Float](repeating: 0, count: block.count)
        for i in block.indices {
            let env = block[i].magnitude
            // Track the carrier level slowly so the audio stays centred.
            dc += 0.0005 * (env - dc)
            audio[i] = env - dc
        }
        if var filter = lpf {
            audio = filter.process(audio)
            lpf = filter
        }
        return audio
    }
}

/// Narrowband FM: quadrature discriminator, audio low-pass and de-emphasis.
public struct NFMDemodulator {
    private var last: IQSample = .zero
    private var audioLPF: FIRFilter?
    private var deemphasis = Deemphasis()
    private var configuredRate: Double = 0
    private var configuredBW: Double = 0

    public init() {}

    public mutating func configure(bandwidth: Double, sampleRate: Double) {
        guard sampleRate != configuredRate || bandwidth != configuredBW else { return }
        configuredRate = sampleRate
        configuredBW = bandwidth
        audioLPF = FIRFilter.lowpass(cutoff: min(max(bandwidth * 0.6, 2200), 4000),
                                     sampleRate: sampleRate,
                                     taps: 63)
        deemphasis.configure(tauMicroseconds: 300, sampleRate: sampleRate)
    }

    public mutating func process(_ block: IQBlock, sampleRate: Double, bandwidth: Double) -> [Float] {
        configure(bandwidth: bandwidth, sampleRate: sampleRate)
        var disc = [Float](repeating: 0, count: block.count)
        for i in block.indices {
            let s = block[i]
            // arg(s * conj(prev))
            let cross = s.q * last.i - s.i * last.q
            let dot = s.i * last.i + s.q * last.q
            disc[i] = atan2(cross, dot)
            last = s
        }
        if var filter = audioLPF {
            disc = filter.process(disc)
            audioLPF = filter
        }
        return deemphasis.process(disc)
    }
}

/// Broadcast FM with stereo pilot recovery. Emits L/R audio at the input rate.
public struct WFMStereoDemodulator {
    private var last: IQSample = .zero
    private var audioLPF: FIRFilter?
    private var stereoLPF: FIRFilter?
    private var pilotBPF: FIRFilter?
    private var phase: Float = 0
    private var phaseIncrement: Float = 0
    private var loopFilter: Float = 0
    private var locked = false
    private var lockCounter = 0
    private var deempL = Deemphasis()
    private var deempR = Deemphasis()
    private var configuredRate: Double = 0
    private var pilotEnabled = true

    public init(pilotEnabled: Bool = true) {
        self.pilotEnabled = pilotEnabled
    }

    /// RMS amplitude of the 19 kHz pilot, exposed for the UI.
    public private(set) var pilotStrength: Float = 0
    public private(set) var pilotFrequency: Float = 0

    public mutating func configure(sampleRate: Double, stereo: Bool) {
        guard sampleRate != configuredRate else {
            pilotEnabled = stereo
            return
        }
        configuredRate = sampleRate
        pilotEnabled = stereo
        audioLPF = FIRFilter.lowpass(cutoff: 15_000, sampleRate: sampleRate, taps: 95)
        stereoLPF = FIRFilter.lowpass(cutoff: 15_000, sampleRate: sampleRate, taps: 95)
        pilotBPF = FIRFilter.bandpass(low: 18_600, high: 19_400,
                                      sampleRate: sampleRate, taps: 127)
        phaseIncrement = Float(2 * Double.pi * 19_000 / sampleRate)
        deempL = Deemphasis()
        deempR = Deemphasis()
        deempL.configure(tauMicroseconds: 75, sampleRate: sampleRate)
        deempR.configure(tauMicroseconds: 75, sampleRate: sampleRate)
    }

    public mutating func process(_ block: IQBlock,
                                 sampleRate: Double,
                                 stereo: Bool,
                                 deemphasisUS: Bool = true,
                                 stereoBlend: Float = 2.0) -> StereoAudio {
        // A broadcast multiplex is scaled by 0.5: the L-R subcarrier after
        // synchronous detection is half the amplitude of L+R, so the matrix
        // needs 2x before (sum ± difference) / 2.
        configure(sampleRate: sampleRate, stereo: stereo)
        // Configure every call so switching back from 50 us to 75 us works.
        let tau = deemphasisUS ? 75.0 : 50.0
        deempL.configure(tauMicroseconds: tau, sampleRate: sampleRate)
        deempR.configure(tauMicroseconds: tau, sampleRate: sampleRate)

        var mpx = [Float](repeating: 0, count: block.count)
        for i in block.indices {
            let s = block[i]
            let cross = s.q * last.i - s.i * last.q
            let dot = s.i * last.i + s.q * last.q
            mpx[i] = atan2(cross, dot)
            last = s
        }

        // Pilot PLL: a phase detector feeding a narrow loop filter.
        var pilot = [Float](repeating: 0, count: mpx.count)
        if var bpf = pilotBPF {
            pilot = bpf.process(mpx)
            pilotBPF = bpf
        }
        var sumSquares: Float = 0
        // Track the 2x pilot carrier per sample. Deriving it from the phase at
        // the end of the block would shift the subcarrier by an arbitrary
        // amount that changes with block size, destroying stereo separation.
        // The pilot band-pass delays the reference by 63 samples, so advance
        // the doubled phase by the same amount.
        let subcarrierOffset = Float(4 * Double.pi * 19_000 * 63 / sampleRate)
        var subcarrier = [Float](repeating: 0, count: mpx.count)
        for i in mpx.indices {
            let p = pilot[i]
            sumSquares += p * p
            subcarrier[i] = cos(2 * phase + subcarrierOffset)
            let error = p * sin(phase)
            loopFilter += 0.001 * (error - loopFilter)
            phase += phaseIncrement - 0.005 * error
            if phase > SignalMath.twoPi { phase -= SignalMath.twoPi }
            if phase < -SignalMath.twoPi { phase += SignalMath.twoPi }
        }
        pilotStrength = (sumSquares / Float(max(mpx.count, 1))).squareRoot()
        // First-order loop: p·sin(phase) is the phase error, and it must be
        // subtracted. Adding it is positive feedback, which lets the carrier
        // slip even while the pilot looks strong.
        pilotFrequency = 19_000 - loopFilter * 0.005 * Float(sampleRate) / SignalMath.twoPi

        if pilotStrength > 0.004 {
            lockCounter = min(lockCounter + 1, 30)
        } else {
            lockCounter = max(lockCounter - 1, 0)
        }
        locked = lockCounter >= 8

        var left = [Float](repeating: 0, count: mpx.count)
        var right = [Float](repeating: 0, count: mpx.count)

        if locked && pilotEnabled {
            // Recover the L-R subcarrier coherently from 2x the pilot phase.
            var lr = [Float](repeating: 0, count: mpx.count)
            for i in mpx.indices {
                lr[i] = mpx[i] * subcarrier[i] * stereoBlend
            }
            if var filter = stereoLPF {
                lr = filter.process(lr)
                stereoLPF = filter
            }
            var sum = mpx
            if var filter = audioLPF {
                sum = filter.process(sum)
                audioLPF = filter
            }
            for i in mpx.indices {
                left[i] = (sum[i] + lr[i]) * 0.5
                right[i] = (sum[i] - lr[i]) * 0.5
            }
            left = deempL.process(left)
            right = deempR.process(right)
        } else {
            var mono = mpx
            if var filter = audioLPF {
                mono = filter.process(mono)
                audioLPF = filter
            }
            mono = deempL.process(mono)
            left = mono
            right = mono
        }

        return StereoAudio(left: left, right: right, pilotLocked: locked, multiplex: mpx)
    }
}

/// Single-sideband demodulation using the Hartley phasing method:
/// USB = I - H(Q), LSB = I + H(Q), then a 3 kHz audio low-pass.
public struct SSBDemodulator {
    private var hilbert: FIRFilter?
    private var audioLPF: FIRFilter?
    private var configuredRate: Double = 0
    private var configuredBandwidth: Double = 0

    public init() {}

    public mutating func configure(bandwidth: Double, sampleRate: Double) {
        guard sampleRate != configuredRate || bandwidth != configuredBandwidth else { return }
        configuredRate = sampleRate
        configuredBandwidth = bandwidth
        hilbert = FIRFilter.hilbert(taps: 63)
        audioLPF = FIRFilter.lowpass(cutoff: min(max(bandwidth / 2, 1200), 3200),
                                     sampleRate: sampleRate, taps: 63)
    }

    public mutating func process(_ block: IQBlock,
                                 sampleRate: Double,
                                 upperSideband: Bool,
                                 bandwidth: Double) -> [Float] {
        configure(bandwidth: bandwidth, sampleRate: sampleRate)
        var audio = [Float](repeating: 0, count: block.count)
        guard var h = hilbert else { return audio }
        for i in block.indices {
            let qH = h.process(block[i].q)
            audio[i] = upperSideband
                ? (block[i].i - qH) * 0.5
                : (block[i].i + qH) * 0.5
        }
        hilbert = h
        if var filter = audioLPF {
            audio = filter.process(audio)
            audioLPF = filter
        }
        return audio
    }
}

/// CW: mix the tone down by a BFO offset, then narrow-filter and detect.
public struct CWDemodulator {
    private var mixer: NCOMixer?
    private var lpf: FIRFilter?
    private var reject: FIRFilter?
    private var configuredRate: Double = 0
    private var configuredBandwidth: Double = 0

    public init(bfoOffset: Double = 700) {
        self.bfoOffset = bfoOffset
    }

    public var bfoOffset: Double

    public mutating func configure(sampleRate: Double, bandwidth: Double) {
        guard sampleRate != configuredRate || bandwidth != configuredBandwidth else { return }
        configuredRate = sampleRate
        configuredBandwidth = bandwidth
        mixer = NCOMixer(frequency: -bfoOffset, sampleRate: sampleRate)
        let cutoff = min(max(bandwidth / 2, 80), 400)
        lpf = FIRFilter.lowpass(cutoff: cutoff, sampleRate: sampleRate, taps: 127)
        reject = FIRFilter.bandpass(low: bfoOffset - cutoff, high: bfoOffset + cutoff,
                                    sampleRate: sampleRate, taps: 127)
    }

    public mutating func process(_ block: IQBlock, sampleRate: Double, bandwidth: Double) -> [Float] {
        configure(sampleRate: sampleRate, bandwidth: bandwidth)
        guard var mix = mixer, var filter = reject else { return [] }
        let mixed = mix.mix(block)
        mixer = mix
        // Real part of the BFO-shifted signal, band-limited around the sidetone.
        var real = [Float](repeating: 0, count: mixed.count)
        for i in mixed.indices { real[i] = mixed[i].i }
        real = filter.process(real)
        reject = filter
        var out = [Float](repeating: 0, count: real.count)
        for i in real.indices { out[i] = abs(real[i]) }
        if var l = lpf {
            out = l.process(out)
            lpf = l
        }
        return out
    }
}

/// Integer decimation of real audio to the engine's output rate.
public struct AudioResampler {
    public private(set) var factor: Int = 1
    private var filter: FIRFilter?
    private var phase = 0
    private var configuredBandwidth: Double = 0

    public init() {}

    public mutating func configure(inputRate: Double, outputRate: Double, bandwidth: Double) {
        let f = max(1, Int((inputRate / outputRate).rounded()))
        let filterStale = f > 1 && (filter == nil || abs(bandwidth - configuredBandwidth) > 1)
        guard f != factor || filterStale else { return }
        factor = f
        configuredBandwidth = bandwidth
        if f > 1 {
            // Anti-alias below the output Nyquist, never above the audio band.
            let cutoff = min(outputRate * 0.45, max(bandwidth, 3000))
            filter = FIRFilter.lowpass(cutoff: cutoff, sampleRate: inputRate, taps: 63)
            phase = 0
        }
    }

    public mutating func process(_ input: [Float]) -> [Float] {
        guard factor > 1, var f = filter else { return input }
        var out = [Float]()
        out.reserveCapacity(input.count / factor + 1)
        for v in input {
            let y = f.process(v)
            phase += 1
            if phase >= factor {
                phase = 0
                out.append(y)
            }
        }
        filter = f
        return out
    }
}
