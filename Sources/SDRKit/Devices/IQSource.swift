import Foundation

/// A blocking stream of baseband samples from one radio.
///
/// macRF has a single implementation, `SoapyIQSource` in the app target, which
/// drives real hardware through SoapySDR. Tests supply their own sources, or
/// hand synthesised IQ blocks straight to `ReceiverPipeline`.
public protocol IQSource: AnyObject {
    var descriptor: DeviceDescriptor { get }
    var isOpen: Bool { get }

    func open(centerFrequency: Double, sampleRate: Double, gain: Double) throws
    func read(into buffer: inout IQBlock, maxSamples: Int) throws -> Int
    func retune(_ hz: Double) throws
    func setSampleRate(_ hz: Double) throws
    func setGain(_ db: Double) throws
    func close()
}

public enum SDRDeviceError: LocalizedError {
    case notOpen
    case deviceUnavailable(String)
    case unsupportedRate(Double)
    case ioFailure(String)

    public var errorDescription: String? {
        switch self {
        case .notOpen: return "The radio is not open."
        case .deviceUnavailable(let m): return m
        case .unsupportedRate(let r): return "Sample rate \(FrequencyRange.format(r)) is not supported."
        case .ioFailure(let m): return m
        }
    }
}
