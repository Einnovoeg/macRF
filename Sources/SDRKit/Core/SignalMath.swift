import Foundation

public enum SignalMath {
    public static let twoPi = Float.pi * 2

    @inlinable public static func clamp<T: Comparable>(_ value: T, _ lo: T, _ hi: T) -> T {
        min(max(value, lo), hi)
    }

    @inlinable public static func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * t
    }

    public static func nextPowerOfTwo(_ n: Int) -> Int {
        var p = 1
        while p < n { p <<= 1 }
        return p
    }

    public static func isPowerOfTwo(_ n: Int) -> Bool {
        n > 0 && (n & (n - 1)) == 0
    }

    /// Round-to-nearest integer division helper used by CPR and timing maths.
    public static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let d = a / b
        let r = a % b
        return (r != 0 && ((r < 0) != (b < 0))) ? d - 1 : d
    }

    public static func median(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[mid - 1] + sorted[mid]) / 2
        }
        return sorted[mid]
    }

    /// Percentile using nearest-rank; `p` in 0...1.
    public static func percentile(_ values: [Float], _ p: Float) -> Float {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let idx = Int(clamp(p, 0, 1) * Float(sorted.count - 1))
        return sorted[idx]
    }

    /// Decibel conversion for power ratios.
    public static func dB(_ power: Float) -> Float {
        power <= 0 ? -160 : 10 * log10(power)
    }

    /// Simple first-order DC blocker, used after envelope detection.
    public static func dcBlock(_ input: [Float], alpha: Float = 0.9995) -> [Float] {
        var out = [Float](repeating: 0, count: input.count)
        var prevIn: Float = 0
        var prevOut: Float = 0
        for n in 0..<input.count {
            let x = input[n]
            let y = x - prevIn + alpha * prevOut
            out[n] = y
            prevIn = x
            prevOut = y
        }
        return out
    }

    /// Normalises a float buffer to a target peak, leaving silence alone.
    public static func normalise(_ input: inout [Float], peak target: Float = 0.9) {
        var peak: Float = 0
        for v in input { peak = max(peak, abs(v)) }
        guard peak > 1e-6 else { return }
        let g = target / peak
        for i in input.indices { input[i] *= g }
    }
}

/// A tiny deterministic PRNG so simulated signals and tests are reproducible.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64 = 0x9E3779B97F4A7C15) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    public mutating func nextFloat() -> Float {
        Float(next() >> 40) / Float(1 << 24)
    }

    public mutating func nextGaussian() -> Float {
        var u1 = nextFloat()
        if u1 < 1e-7 { u1 = 1e-7 }
        let u2 = nextFloat()
        return (-2 * log(u1)).squareRoot() * cos(SignalMath.twoPi * u2)
    }
}
