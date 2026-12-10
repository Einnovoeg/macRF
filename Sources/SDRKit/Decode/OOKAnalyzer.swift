import Foundation

/// Envelope burst detector for sub-GHz remotes, sensors and OOK/FSK telemetry.
///
/// It tracks an adaptive noise floor, slices the envelope with hysteresis,
/// isolates one transmission (including the repeated frames a remote sends),
/// measures every pulse and gap, classifies OOK versus constant-envelope FSK,
/// and hands the timings to `BurstProtocolDecoder` for EV1527/PT2262 decoding.
/// When no family matches it emits the measured histogram and says so instead
/// of inventing bits.
public final class OOKAnalyzer {
    public private(set) var sampleRate: Double
    /// Tuned centre of the stream being analysed. Each burst reports the
    /// absolute frequency it was heard on so replay does not have to guess.
    public var centerFrequency: Double = 0

    /// Shortest pulse accepted as signal rather than a spike.
    public var minimumOnMicroseconds: Double = 30
    public var minimumOffMicroseconds: Double = 30
    /// Silence longer than this closes a transmission.
    public var burstGapMicroseconds: Double = 80_000
    /// At the end of a block, this much silence is enough to emit. It is longer
    /// than a 31t sync gap, so repeated frames stay in one capture.
    public var quietGapMicroseconds: Double = 15_000

    public var noiseMultiplier: Float = 5
    public var absoluteFloor: Float = 0.02
    /// A completed capture whose peak envelope stays below this is real energy
    /// but not reportable; it is counted instead of silently disappearing.
    public var reportingPeak: Float = 0.03

    /// The envelope a burst must cross to be captured at all, in force for the
    /// last block. Read it so "nothing heard" has a measured meaning.
    public private(set) var detectionFloor: Float = 0
    /// Completed captures that stayed below `reportingPeak`, since the last
    /// `reset()`. A remote keying nearby at low gain shows up here.
    public private(set) var weakCaptureCount = 0

    /// Constant-envelope signals that shift frequency by at least this much are
    /// reported as FSK rather than sliced as OOK.
    public var fskDeviationHz: Double = 8_000
    public var fskMinimumDurationMicroseconds: Double = 15_000

    private var inCapture = false
    private var runs: [(on: Bool, samples: Int)] = []
    private var currentOn = 0
    private var currentOff = 0
    private var globalSample: Double = 0
    private var capturePeak: Float = 0

    private var noiseFloor: Float = 0
    private var envelope: Float = 0
    private var onThreshold: Float = 0.02
    private var offThreshold: Float = 0.01

    private var previous: IQSample = .zero
    private var havePrevious = false
    private var previousMagnitude: Float = 0

    private var frequencySum = 0.0
    private var frequencySumSquares = 0.0
    private var frequencyCount = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    public func configure(sampleRate: Double) {
        if abs(sampleRate - self.sampleRate) > 1 {
            self.sampleRate = sampleRate
            reset()
        }
    }

    public func reset() {
        inCapture = false
        runs.removeAll()
        currentOn = 0
        currentOff = 0
        capturePeak = 0
        noiseFloor = 0
        envelope = 0
        havePrevious = false
        frequencySum = 0
        frequencySumSquares = 0
        frequencyCount = 0
        detectionFloor = 0
        weakCaptureCount = 0
    }

    public func process(_ block: IQBlock, timestamp: Date = Date()) -> [OOKBurst] {
        guard !block.isEmpty else { return [] }
        updateThresholds(block)

        let gapSamples = max(1, Int(burstGapMicroseconds * sampleRate / 1_000_000))
        let quietSamples = max(1, Int(quietGapMicroseconds * sampleRate / 1_000_000))
        let minOnSamples = max(1, Int(minimumOnMicroseconds * sampleRate / 1_000_000))
        let minOffSamples = max(1, Int(minimumOffMicroseconds * sampleRate / 1_000_000))

        var bursts: [OOKBurst] = []

        for index in block.indices {
            let sample = block[index]
            let magnitude = sample.magnitude
            envelope += 0.25 * (magnitude - envelope)
            let active = inCapture ? envelope > offThreshold : envelope > onThreshold

            if active {
                if !inCapture {
                    beginCapture(at: globalSample + Double(index))
                } else if currentOff > 0 {
                    if currentOff >= minOffSamples {
                        runs.append((false, currentOff))
                    }
                    currentOff = 0
                }
                currentOn += 1
                capturePeak = max(capturePeak, envelope)

                if havePrevious, previousMagnitude > offThreshold {
                    let cross = sample.q * previous.i - sample.i * previous.q
                    let dot = sample.i * previous.i + sample.q * previous.q
                    let delta = atan2(cross, dot)
                    let hertz = Double(delta) * sampleRate / (2 * Double.pi)
                    frequencySum += hertz
                    frequencySumSquares += hertz * hertz
                    frequencyCount += 1
                }
            } else {
                if inCapture {
                    if currentOn > 0 {
                        if currentOn >= minOnSamples {
                            runs.append((true, currentOn))
                        } else {
                            // A noise spike is not a pulse: fold it back into the
                            // low period so it cannot keep a finished capture open.
                            currentOff += currentOn
                        }
                        currentOn = 0
                    }
                    currentOff += 1
                    if currentOff >= gapSamples {
                        bursts.append(contentsOf: finish(timestamp: timestamp))
                    }
                }
            }

            previous = sample
            previousMagnitude = envelope
            havePrevious = true
        }

        if inCapture {
            // A quiet tail closes an OOK press; a carrier that never drops (FSK)
            // has to be emitted at the block boundary or it would never report.
            let quiet = currentOff >= quietSamples && currentOff < gapSamples
            let continuousCarrier = currentOff == 0
                && currentOn >= Int(fskMinimumDurationMicroseconds * sampleRate / 1_000_000)
            if quiet || continuousCarrier {
                bursts.append(contentsOf: finish(timestamp: timestamp))
            }
        }
        globalSample += Double(block.count)
        return bursts
    }

    // MARK: - Thresholding

    private func updateThresholds(_ block: IQBlock) {
        var magnitudes = [Float]()
        magnitudes.reserveCapacity(block.count)
        for sample in block { magnitudes.append(sample.magnitude) }
        // A continuous FSK transmission fills the block, so the floor estimate
        // is capped: otherwise the threshold would climb over the signal.
        let blockNoise = min(SignalMath.percentile(magnitudes, 0.35), 0.05)
        if noiseFloor <= 0 {
            noiseFloor = max(blockNoise, 0.0005)
        } else {
            noiseFloor = noiseFloor * 0.92 + max(blockNoise, 0.0005) * 0.08
        }
        onThreshold = max(noiseFloor * noiseMultiplier, absoluteFloor)
        offThreshold = max(noiseFloor * (noiseMultiplier * 0.5), absoluteFloor * 0.5)
        detectionFloor = onThreshold
    }

    // MARK: - Capture

    private func beginCapture(at sample: Double) {
        inCapture = true
        runs.removeAll()
        currentOn = 0
        currentOff = 0
        capturePeak = 0
        frequencySum = 0
        frequencySumSquares = 0
        frequencyCount = 0
        _ = sample
    }

    private func resetCapture() {
        inCapture = false
        runs.removeAll()
        currentOn = 0
        currentOff = 0
        capturePeak = 0
        frequencySum = 0
        frequencySumSquares = 0
        frequencyCount = 0
    }

    private func finish(timestamp: Date) -> [OOKBurst] {
        if currentOn > 0 {
            runs.append((true, currentOn))
            currentOn = 0
        }
        // Only measured runs are reported. A carrier that was still keyed when
        // the capture closed has no measured low period, so it is not given a
        // plausible-looking one: the last complete pulse is reported as is, and
        // a replay cannot transmit a gap the device never sent.
        let capturedRuns = runs
        let capturedPeak = capturePeak
        let meanFrequency = frequencyCount > 0 ? frequencySum / Double(frequencyCount) : 0
        let variance = frequencyCount > 1
            ? max(frequencySumSquares / Double(frequencyCount) - meanFrequency * meanFrequency, 0)
            : 0
        let frequencyDeviation = variance.squareRoot()
        resetCapture()

        guard !capturedRuns.isEmpty else { return [] }
        let totalSamples = capturedRuns.reduce(0) { $0 + $1.samples }
        let durationMicroseconds = Double(totalSamples) / sampleRate * 1_000_000
        guard durationMicroseconds >= 500 else { return [] }
        guard capturedPeak >= reportingPeak else {
            // Energy crossed the capture floor but not the reporting peak: it is
            // a weak transmission, not noise, so record that it happened.
            weakCaptureCount += 1
            return []
        }

        var pulses: [OOKPulse] = []
        var index = 0
        while index < capturedRuns.count {
            guard capturedRuns[index].on else {
                index += 1
                continue
            }
            let onMicroseconds = Double(capturedRuns[index].samples) / sampleRate * 1_000_000
            let hasMeasuredOff = index + 1 < capturedRuns.count && !capturedRuns[index + 1].on
            let offMicroseconds = hasMeasuredOff
                ? Double(capturedRuns[index + 1].samples) / sampleRate * 1_000_000
                : 0
            pulses.append(OOKPulse(onMicroseconds: onMicroseconds,
                                   offMicroseconds: offMicroseconds,
                                   offMeasured: hasMeasuredOff,
                                   amplitude: capturedPeak))
            index += hasMeasuredOff ? 2 : 1
        }

        let onSamples = capturedRuns.filter { $0.on }.reduce(0) { $0 + $1.samples }
        let offSamples = capturedRuns.filter { !$0.on }.reduce(0) { $0 + $1.samples }
        let offFraction = Double(offSamples) / Double(max(onSamples + offSamples, 1))

        // Only complete on/off pairs can describe a keyed pulse train. A lone
        // carrier with no measured low is FSK (or not a burst at all), and an
        // FSK signal has no pulses to report.
        let completePulses = pulses.filter(\.offMeasured)
        let modulation: BurstModulation
        if completePulses.isEmpty {
            // A single long carrier with no gaps can only be FSK or an
            // unmodulated carrier; it is a burst only if the frequency moves.
            guard durationMicroseconds >= fskMinimumDurationMicroseconds,
                  frequencyDeviation >= fskDeviationHz else {
                return []
            }
            modulation = .fsk
        } else if offFraction < 0.1,
                  durationMicroseconds >= fskMinimumDurationMicroseconds,
                  frequencyDeviation >= fskDeviationHz {
            modulation = .fsk
        } else {
            modulation = .ook
        }

        let reportedPulses = modulation == .fsk ? [] : pulses
        let decode = BurstProtocolDecoder.decode(pulses: reportedPulses, modulation: modulation)

        return [OOKBurst(timestamp: timestamp,
                         frequency: centerFrequency + meanFrequency,
                         sampleRate: sampleRate,
                         pulses: reportedPulses,
                         classification: decode.classification,
                         baseUnitMicroseconds: decode.symbolMicroseconds,
                         bitString: decode.frames.first?.bits ?? "",
                         carrierOffset: meanFrequency,
                         peakAmplitude: capturedPeak,
                         durationMicroseconds: durationMicroseconds,
                         repeatCount: decode.repeatCount,
                         modulation: modulation,
                         decodedFrames: decode.frames,
                         timingHistogram: decode.histogram,
                         summary: decode.summary)]
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
