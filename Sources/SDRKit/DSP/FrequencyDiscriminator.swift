import Foundation

/// Instantaneous-frequency estimator for real audio: Hilbert transform, then
/// the phase difference between consecutive analytic samples.
///
/// The Hilbert FIR is causal, so its output is delayed by `delaySamples`. The
/// real part must be delayed by exactly the same amount before forming the
/// analytic pair, and the phase difference must span **one** sample — not the
/// filter's group delay. Both were wrong before and made every FSK decoder
/// report meaningless frequencies.
public struct FrequencyDiscriminator {
    public let delaySamples: Int
    private var hilbert: FIRFilter
    private var realDelay: [Float]
    private var writeIndex = 0
    private var previousReal: Float = 0
    private var previousQuadrature: Float = 0
    private var samplesProcessed = 0

    public init(taps: Int = 95) {
        let filter = FIRFilter.hilbert(taps: taps)
        self.hilbert = filter
        self.delaySamples = filter.groupDelaySamples
        self.realDelay = [Float](repeating: 0, count: max(filter.groupDelaySamples, 1))
    }

    public mutating func reset() {
        hilbert.reset()
        for i in realDelay.indices { realDelay[i] = 0 }
        writeIndex = 0
        previousReal = 0
        previousQuadrature = 0
        samplesProcessed = 0
    }

    /// Converts real audio to instantaneous frequency in Hz. Samples before the
    /// filter has filled with real data report 0.
    public mutating func process(_ input: [Float], sampleRate: Double) -> [Float] {
        var out = [Float](repeating: 0, count: input.count)
        guard !input.isEmpty else { return out }
        let scale = Float(sampleRate / (2 * Double.pi))

        for i in input.indices {
            let x = input[i]
            let quadrature = hilbert.process(x)

            // Read before writing: with a ring of `delaySamples` entries the
            // slot holds x[n - delaySamples], which pairs with this quadrature.
            let delayedReal = realDelay[writeIndex]
            realDelay[writeIndex] = x
            writeIndex += 1
            if writeIndex >= realDelay.count { writeIndex = 0 }

            samplesProcessed += 1
            if samplesProcessed > delaySamples + 1 {
                let cross = quadrature * previousReal - delayedReal * previousQuadrature
                let dot = quadrature * previousQuadrature + delayedReal * previousReal
                out[i] = atan2(cross, dot) * scale
            }
            previousReal = delayedReal
            previousQuadrature = quadrature
        }
        return out
    }

    /// One-shot analysis helper used by tests.
    public static func analyse(_ input: [Float], sampleRate: Double, taps: Int = 95) -> [Float] {
        var discriminator = FrequencyDiscriminator(taps: taps)
        return discriminator.process(input, sampleRate: sampleRate)
    }

    /// Complex-IQ estimator for signals that genuinely have negative
    /// frequencies. Real audio cannot: cos(-ωt) and cos(ωt) are identical, so
    /// the real input path reports magnitude only.
    public static func analyse(i: [Float], q: [Float], sampleRate: Double) -> [Float] {
        let count = min(i.count, q.count)
        var out = [Float](repeating: 0, count: count)
        guard count > 1 else { return out }
        let scale = Float(sampleRate / (2 * Double.pi))
        var previousI = i[0]
        var previousQ = q[0]
        for n in 1..<count {
            let ci = i[n], cq = q[n]
            let cross = cq * previousI - ci * previousQ
            let dot = cq * previousQ + ci * previousI
            out[n] = atan2(cross, dot) * scale
            previousI = ci
            previousQ = cq
        }
        return out
    }
}
