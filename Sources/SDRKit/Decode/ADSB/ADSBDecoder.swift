import Foundation

/// 1090 MHz ADS-B receiver: magnitude envelope, 8 us preamble search,
/// PPM bit slicing and CRC-validated frame extraction.
///
/// Works at any sample rate above ~1.8 Msps; 2.0 and 2.4 Msps are typical.
public struct ADSBDecoder {
    public private(set) var sampleRate: Double
    private var carry: IQBlock = []
    private var noiseFloor: Float = 0.001
    private var recentKeys = Set<String>()
    private var recentOrder: [String] = []
    public private(set) var framesDecoded: Int = 0
    public private(set) var preamblesSeen: Int = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    private static func signature(_ bits: [UInt8]) -> String {
        var out = ""
        out.reserveCapacity(28)
        var i = 0
        while i + 4 <= bits.count {
            var nibble: UInt8 = 0
            for k in 0..<4 { nibble = (nibble << 1) | (bits[i + k] & 1) }
            out.append(String(nibble, radix: 16))
            i += 4
        }
        return out
    }

    public mutating func configure(sampleRate: Double) {
        if abs(sampleRate - self.sampleRate) > 1 {
            self.sampleRate = sampleRate
            carry.removeAll()
        }
    }

    /// Feeds an IQ block and returns validated 112-bit frames.
    public mutating func process(_ block: IQBlock) -> [[UInt8]] {
        var work = carry
        work.append(contentsOf: block)
        let samplesPerUS = sampleRate / 1_000_000
        let frameSamples = Int((8.0 + 112.0) * samplesPerUS) + 2
        // A block may contain exactly one frame and nothing else; only give up
        // when even the preamble cannot fit.
        guard work.count > Int(8.0 * samplesPerUS) + 8 else {
            carry = work
            return []
        }

        var mags = [Float](repeating: 0, count: work.count)
        var mean: Float = 0
        for i in work.indices {
            let m = work[i].magnitude
            mags[i] = m
            mean += m
        }
        mean /= Float(max(work.count, 1))
        noiseFloor = max(noiseFloor * 0.7 + mean * 0.3, 0.0001)

        // Offsets in microseconds for the four preamble pulses.
        let offsets = [0.0, 1.0, 3.5, 4.5].map { Int(($0 * samplesPerUS).rounded()) }
        let threshold = max(noiseFloor * 2.2, 0.004)

        var frames: [[UInt8]] = []
        var i = 0
        let limit = Swift.max(0, work.count - 20)
        while i < limit {
            if let frame = tryFrame(at: i, mags: mags, offsets: offsets,
                                    threshold: threshold, samplesPerUS: samplesPerUS) {
                let key = Self.signature(frame)
                if !recentKeys.contains(key) {
                    recentKeys.insert(key)
                    recentOrder.append(key)
                    if recentOrder.count > 64 {
                        recentKeys.remove(recentOrder.removeFirst())
                    }
                    frames.append(frame)
                    framesDecoded += 1
                }
                i += Int(120 * samplesPerUS)
                continue
            }
            i += 1
        }

        // Keep enough tail to complete a frame that starts near the end.
        let keep = frameSamples + 4
        if work.count > keep {
            carry = Array(work[(work.count - keep)...])
            // Recompute magnitudes lazily next call.
        } else {
            carry = work
        }
        return frames
    }

    private mutating func tryFrame(at index: Int,
                                   mags: [Float],
                                   offsets: [Int],
                                   threshold: Float,
                                   samplesPerUS: Double) -> [UInt8]? {
        guard index + offsets[3] + 1 < mags.count else { return nil }
        var pulses = [Float](repeating: 0, count: 4)
        for (k, off) in offsets.enumerated() {
            var best: Float = 0
            for d in 0...max(0, Int(samplesPerUS * 0.35)) {
                let idx = index + off + d
                if idx < mags.count { best = max(best, mags[idx]) }
            }
            guard best > threshold else { return nil }
            pulses[k] = best
        }
        // All four preamble pulses should be comparable in strength.
        let minPulse = pulses.min() ?? 0
        let maxPulse = pulses.max() ?? 1
        guard minPulse > maxPulse * 0.25 else { return nil }
        preamblesSeen += 1

        let dataStart = Double(index) + 8.0 * samplesPerUS
        let halfBit = 0.5 * samplesPerUS
        var bits = [UInt8](repeating: 0, count: 112)

        // Compare the energy in the first half of the bit cell (a 1) with the
        // second half (a 0). The window never reaches into the previous bit,
        // which is what corrupted runs of zeros when the peak was merely the
        // first maximum in a padded window.
        func energy(at position: Double) -> Float {
            let first = Int(position.rounded())
            let last = Int((position + halfBit).rounded()) - 1
            let lo = Swift.max(0, first)
            let hi = Swift.min(mags.count - 1, Swift.max(lo, last))
            guard lo <= hi else { return 0 }
            var sum: Float = 0
            for k in lo...hi { sum += mags[k] }
            return sum
        }

        for b in 0..<112 {
            let start = dataStart + Double(b) * samplesPerUS
            guard Int((start + samplesPerUS).rounded()) <= mags.count else { return nil }
            let one = energy(at: start)
            let zero = energy(at: start + halfBit)
            guard max(one, zero) > threshold * 0.5 else { return nil }
            bits[b] = one >= zero ? 1 : 0
        }

        if ModeS.validateExtendedSquitter(bits) {
            return bits
        }
        // A frame that fails CRC-24 is noise, whatever its downlink format.
        return nil
    }
}
