import Foundation

/// Direct-form FIR filter with a windowed-sinc designer.
public struct FIRFilter {
    public let taps: [Float]
    private var history: [Float]
    private var writeIndex: Int = 0

    public init(taps: [Float]) {
        self.taps = taps
        self.history = [Float](repeating: 0, count: max(taps.count, 1))
    }

    public mutating func reset() {
        for i in history.indices { history[i] = 0 }
        writeIndex = 0
    }

    public mutating func process(_ x: Float) -> Float {
        let n = taps.count
        guard n > 0 else { return x }
        history[writeIndex] = x
        var acc: Float = 0
        var idx = writeIndex
        for k in 0..<n {
            acc += taps[k] * history[idx]
            idx -= 1
            if idx < 0 { idx = n - 1 }
        }
        writeIndex += 1
        if writeIndex >= n { writeIndex = 0 }
        return acc
    }

    public mutating func process(_ input: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: input.count)
        for i in input.indices { out[i] = process(input[i]) }
        return out
    }

    /// Windowed-sinc low-pass. `cutoff` is the -6 dB point in Hz.
    public static func lowpass(cutoff: Double,
                               sampleRate: Double,
                               taps requestedTaps: Int = 63,
                               window: Window = .blackmanHarris) -> FIRFilter {
        let n = max(3, requestedTaps | 1)
        let fc = min(max(cutoff / sampleRate, 0.0001), 0.49)
        let m = n - 1
        let w = window.values(count: n)
        var taps = [Float](repeating: 0, count: n)
        var sum: Float = 0
        for i in 0..<n {
            let k = Double(i) - Double(m) / 2
            let sinc: Double
            if abs(k) < 1e-9 {
                sinc = 2 * fc
            } else {
                sinc = sin(2 * Double.pi * fc * k) / (Double.pi * k)
            }
            taps[i] = Float(sinc) * w[i]
            sum += taps[i]
        }
        // Unity DC gain so amplitude readings stay honest.
        if abs(sum) > 1e-9 {
            for i in 0..<n { taps[i] /= sum }
        }
        return FIRFilter(taps: taps)
    }

    /// Windowed-sinc band-pass: the difference of two low-pass prototypes.
    /// Multiplying a prototype by a cosine would shift it, but combining that
    /// with a difference of sincs produces an unpredictable response.
    public static func bandpass(low: Double,
                                high: Double,
                                sampleRate: Double,
                                taps requestedTaps: Int = 127,
                                window: Window = .blackmanHarris) -> FIRFilter {
        let n = max(5, requestedTaps | 1)
        let fl = min(max(low / sampleRate, 0.0001), 0.4998)
        let fh = min(max(high / sampleRate, fl + 0.0001), 0.4999)
        let m = n - 1
        let w = window.values(count: n)
        var taps = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let k = Double(i) - Double(m) / 2
            let sincHigh: Double = abs(k) < 1e-9
                ? 2 * fh
                : sin(2 * Double.pi * fh * k) / (Double.pi * k)
            let sincLow: Double = abs(k) < 1e-9
                ? 2 * fl
                : sin(2 * Double.pi * fl * k) / (Double.pi * k)
            taps[i] = Float(sincHigh - sincLow) * w[i]
        }
        return FIRFilter(taps: taps)
    }

    /// Half-band Hilbert transformer: odd taps follow 2/(pi*n), even taps zero.
    public static func hilbert(taps requestedTaps: Int = 63,
                               window: Window = .blackmanHarris) -> FIRFilter {
        let n = max(7, requestedTaps | 1)
        let m = n - 1
        let w = window.values(count: n)
        var taps = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let k = i - m / 2
            if k % 2 != 0 {
                taps[i] = Float(2 / (Double.pi * Double(k))) * w[i]
            }
        }
        return FIRFilter(taps: taps)
    }

    public var groupDelaySamples: Int { (taps.count - 1) / 2 }
}

/// Complex decimator: anti-alias filter followed by integer rate reduction.
public struct Decimator {
    public let factor: Int
    /// One filter per component. A single shared filter would push I and Q
    /// through the same delay line, mixing the two and destroying the signal
    /// every demodulator downstream depends on.
    private var iFilter: FIRFilter
    private var qFilter: FIRFilter
    private var phase: Int = 0

    public init(factor: Int, cutoff: Double, sampleRate: Double, taps: Int = 63) {
        self.factor = max(1, factor)
        self.iFilter = FIRFilter.lowpass(cutoff: cutoff, sampleRate: sampleRate, taps: taps)
        self.qFilter = FIRFilter.lowpass(cutoff: cutoff, sampleRate: sampleRate, taps: taps)
    }

    public mutating func process(_ input: IQBlock) -> IQBlock {
        guard factor > 1 else { return input }
        var out = IQBlock()
        out.reserveCapacity(input.count / factor + 1)
        for s in input {
            let y = iFilter.process(s.i)
            let z = qFilter.process(s.q)
            phase += 1
            if phase >= factor {
                phase = 0
                out.append(IQSample(i: y, q: z))
            }
        }
        return out
    }

    public var outputRate: (Double) -> Double {
        { $0 / Double(self.factor) }
    }
}

/// Complex frequency translator (NCO mixer) for tuning within a captured band.
public struct NCOMixer {
    private var phase: Float = 0
    private var increment: Float
    private let sampleRate: Double

    public init(frequency: Double, sampleRate: Double) {
        self.sampleRate = sampleRate
        self.increment = Float(2 * Double.pi * frequency / sampleRate)
    }

    public mutating func setFrequency(_ hz: Double) {
        increment = Float(2 * Double.pi * hz / sampleRate)
    }

    public mutating func mix(_ input: IQBlock) -> IQBlock {
        var out = IQBlock()
        out.reserveCapacity(input.count)
        var p = phase
        for s in input {
            let c = cos(p), sn = sin(p)
            out.append(IQSample(i: s.i * c + s.q * sn, q: s.q * c - s.i * sn))
            p += increment
            if p > SignalMath.twoPi { p -= SignalMath.twoPi }
            if p < -SignalMath.twoPi { p += SignalMath.twoPi }
        }
        phase = p
        return out
    }
}
