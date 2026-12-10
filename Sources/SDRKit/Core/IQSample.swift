import Foundation

/// A single baseband sample: in-phase and quadrature components, normalised
/// to roughly -1.0 ... 1.0 regardless of the device's native bit depth.
public struct IQSample: Equatable, Sendable {
    public var i: Float
    public var q: Float

    public init(i: Float, q: Float) {
        self.i = i
        self.q = q
    }

    public init(magnitude: Float, phase: Float) {
        self.i = magnitude * cos(phase)
        self.q = magnitude * sin(phase)
    }

    public static let zero = IQSample(i: 0, q: 0)

    @inlinable public var magnitudeSquared: Float { i * i + q * q }

    @inlinable public var magnitude: Float { magnitudeSquared.squareRoot() }

    @inlinable public var phase: Float { atan2(q, i) }

    /// Power in dB relative to full scale, floored at -160 dB.
    @inlinable public var dB: Float {
        let m2 = magnitudeSquared
        return m2 <= 0 ? -160 : 10 * log10(m2)
    }

    @inlinable public func rotated(by angle: Float) -> IQSample {
        let c = cos(angle), s = sin(angle)
        return IQSample(i: i * c - q * s, q: i * s + q * c)
    }

    public static func + (lhs: IQSample, rhs: IQSample) -> IQSample {
        IQSample(i: lhs.i + rhs.i, q: lhs.q + rhs.q)
    }

    public static func * (lhs: IQSample, rhs: Float) -> IQSample {
        IQSample(i: lhs.i * rhs, q: lhs.q * rhs)
    }
}

public typealias IQBlock = [IQSample]

extension Array where Element == Float {
    /// Root-mean-square of a real buffer (audio or baseband magnitude).
    public var rms: Float {
        guard !isEmpty else { return 0 }
        var sum: Float = 0
        for v in self { sum += v * v }
        return (sum / Float(count)).squareRoot()
    }

    public func dBFS() -> Float {
        let r = rms
        return r <= 0 ? -160 : 20 * log10(r)
    }
}

extension Array where Element == IQSample {
    /// Root-mean-square amplitude of a block, used for S-meter and AGC.
    public var rms: Float {
        guard !isEmpty else { return 0 }
        var sum: Float = 0
        for s in self { sum += s.magnitudeSquared }
        return (sum / Float(count)).squareRoot()
    }

    public func dBFS() -> Float {
        let r = rms
        return r <= 0 ? -160 : 20 * log10(r)
    }

    public func maxMagnitude() -> Float {
        var m: Float = 0
        for s in self { m = Swift.max(m, s.magnitudeSquared) }
        return m.squareRoot()
    }
}

/// Converts interleaved native-format buffers into normalised IQ.
public enum IQConversion {
    /// 8-bit unsigned I/Q pairs, centred at 127.5 (RTL-SDR, HackRF, rtlsdr_tcp).
    public static func fromUInt8(_ bytes: UnsafeBufferPointer<UInt8>, count: Int) -> IQBlock {
        var out = IQBlock()
        out.reserveCapacity(count)
        var k = 0
        while k + 1 < bytes.count && out.count < count {
            out.append(IQSample(i: (Float(bytes[k]) - 127.5) / 127.5,
                                q: (Float(bytes[k + 1]) - 127.5) / 127.5))
            k += 2
        }
        return out
    }

    /// 16-bit signed I/Q pairs (Airspy, SDRplay, LimeSDR, Funcube, Pluto).
    public static func fromInt16(_ samples: UnsafeBufferPointer<Int16>, count: Int) -> IQBlock {
        var out = IQBlock()
        out.reserveCapacity(count)
        var k = 0
        while k + 1 < samples.count && out.count < count {
            out.append(IQSample(i: Float(samples[k]) / 32768.0,
                                q: Float(samples[k + 1]) / 32768.0))
            k += 2
        }
        return out
    }

    /// 32-bit float I/Q pairs (Soapy CF32 streams, USRP, file playback).
    public static func fromFloat32(_ samples: UnsafeBufferPointer<Float>, count: Int) -> IQBlock {
        var out = IQBlock()
        out.reserveCapacity(count)
        var k = 0
        while k + 1 < samples.count && out.count < count {
            out.append(IQSample(i: samples[k], q: samples[k + 1]))
            k += 2
        }
        return out
    }
}
