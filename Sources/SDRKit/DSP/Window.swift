import Foundation

/// Windowing functions for spectral analysis. The rectangular window is
/// offered for calibrated measurements, Blackman-Harris for waterfall clarity.
public enum Window: String, CaseIterable, Sendable {
    case rectangular
    case hann
    case hamming
    case blackmanHarris

    public var displayName: String {
        switch self {
        case .rectangular: return "Rectangular"
        case .hann: return "Hann"
        case .hamming: return "Hamming"
        case .blackmanHarris: return "Blackman-Harris"
        }
    }

    public func values(count: Int) -> [Float] {
        guard count > 1 else { return [1] }
        var out = [Float](repeating: 1, count: count)
        let n = Float(count - 1)
        for i in 0..<count {
            let x = Float(i) / n
            switch self {
            case .rectangular:
                out[i] = 1
            case .hann:
                out[i] = 0.5 - 0.5 * cos(SignalMath.twoPi * x)
            case .hamming:
                out[i] = 0.54 - 0.46 * cos(SignalMath.twoPi * x)
            case .blackmanHarris:
                let a0: Float = 0.35875, a1: Float = 0.48829
                let a2: Float = 0.14128, a3: Float = 0.01168
                out[i] = a0 - a1 * cos(SignalMath.twoPi * x)
                    + a2 * cos(2 * SignalMath.twoPi * x)
                    - a3 * cos(3 * SignalMath.twoPi * x)
            }
        }
        return out
    }

    /// Sum of the window divided by its length; used to calibrate FFT bins.
    public func coherentGain(count: Int) -> Float {
        let v = values(count: count)
        var sum: Float = 0
        for x in v { sum += x }
        return max(sum / Float(count), 1e-6)
    }
}
