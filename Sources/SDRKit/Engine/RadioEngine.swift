import Foundation

public struct EngineUpdate {
    public var spectrum: SpectrumFrame?
    public var signalDBFS: Float
    public var messages: [DecodedMessage]
    public var aircraft: [AircraftTrack]
    public var bursts: [OOKBurst]
    public var pilotLocked: Bool
    public var ookSensitivity: OOKSensitivity?
}

/// Owns one radio's streaming thread. Audio is pushed into `audio` for the
/// platform audio engine to consume; UI updates are delivered on `callbackQueue`.
public final class RadioEngine {
    public let source: IQSource
    public let audio = AudioRingBuffer(capacity: 48_000 * 2)
    public var callbackQueue: DispatchQueue = .main
    public private(set) var pipeline: ReceiverPipeline
    public private(set) var isRunning = false
    public var onUpdate: ((EngineUpdate) -> Void)?
    public var onFailure: ((String) -> Void)?
    /// Optional raw-IQ tap, called on the receiver thread before processing.
    public var tap: ((IQBlock) -> Void)?

    private var thread: Thread?
    private let stateLock = NSLock()
    private var shouldStop = false
    /// IQ samples accepted from the source since `start`. Written on the
    /// receiver thread, read by the app's stats line; the lock keeps the read
    /// from tearing on a 32-bit build.
    private var samplesRead = 0
    private var lastDropReport = Date.distantPast
    private var runSemaphore: DispatchSemaphore?

    public init(source: IQSource, configuration: PipelineConfiguration) {
        self.source = source
        self.pipeline = ReceiverPipeline(configuration: configuration)
    }

    public var configuration: PipelineConfiguration { pipeline.configuration }

    /// Samples the source actually delivered, so a stall shows as a number that
    /// stops moving instead of a plot that looks calm.
    public var totalSamples: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return samplesRead
    }

    public func start(gain: Double = 24) throws {
        guard !isRunning else { return }
        try source.open(centerFrequency: pipeline.configuration.centerFrequency,
                        sampleRate: pipeline.configuration.sampleRate,
                        gain: gain)
        isRunning = true
        shouldStop = false
        let semaphore = DispatchSemaphore(value: 0)
        runSemaphore = semaphore
        let thread = Thread { [weak self] in
            self?.runLoop()
            semaphore.signal()
        }
        thread.name = "macrf.receiver"
        thread.qualityOfService = .userInitiated
        thread.stackSize = 1 << 20
        self.thread = thread
        thread.start()
    }

    public func stop() {
        let wasRunning = isRunning
        shouldStop = true
        isRunning = false
        // Let the reader return before closing the source underneath it. Both
        // backends use bounded reads, so this normally completes immediately.
        if wasRunning, let semaphore = runSemaphore {
            _ = semaphore.wait(timeout: .now() + 0.75)
        }
        source.close()
        runSemaphore = nil
        thread = nil
    }

    public func update(configuration newValue: PipelineConfiguration) {
        let previousRate = pipeline.configuration.sampleRate
        pipeline.update(configuration: newValue)
        if abs(newValue.sampleRate - previousRate) > 1 {
            try? source.setSampleRate(newValue.sampleRate)
        }
    }

    public func retune(_ hz: Double) {
        try? source.retune(hz)
        var config = pipeline.configuration
        config.centerFrequency = hz
        pipeline.update(configuration: config)
    }

    public func setGain(_ db: Double) {
        try? source.setGain(db)
    }

    public func setReceiverLocation(_ point: GeoPoint?) {
        pipeline.setReceiverLocation(point)
    }

    public var aircraft: [AircraftTrack] { pipeline.aircraftStore.snapshot() }

    private func runLoop() {
        var block: IQBlock = []
        let started = Date()
        while true {
            stateLock.lock()
            let stop = shouldStop
            stateLock.unlock()
            if stop { break }

            do {
                let n = try source.read(into: &block, maxSamples: 16384)
                guard n > 0 else { continue }
                stateLock.lock()
                samplesRead += n
                stateLock.unlock()
                tap?(block)
                let output = pipeline.process(block)

                if !output.audio.isEmpty {
                    audio.write(output.audio)
                }

                let update = EngineUpdate(spectrum: output.spectrum,
                                          signalDBFS: output.signalDBFS,
                                          messages: output.messages,
                                          aircraft: output.aircraft,
                                          bursts: output.bursts,
                                          pilotLocked: pipeline.pilotLocked,
                                          ookSensitivity: pipeline.ookSensitivity)
                // Throttle UI delivery to ~20 Hz; audio and decoders keep full rate.
                if Date().timeIntervalSince(lastDropReport) > 0.05 || !output.messages.isEmpty {
                    lastDropReport = Date()
                    let callback = onUpdate
                    callbackQueue.async { callback?(update) }
                }
            } catch {
                let message = error.localizedDescription
                let callback = onFailure
                callbackQueue.async { callback?(message) }
                break
            }
        }
        _ = started
        isRunning = false
    }
}
