import Foundation

public struct PipelineConfiguration: Sendable, Equatable {
    public var centerFrequency: Double
    public var sampleRate: Double
    public var mode: DemodulationMode
    public var bandwidth: Double
    public var channelOffset: Double
    public var squelchDBFS: Float
    public var decoders: Set<ReceiverFeature>
    public var stereoEnabled: Bool
    public var deemphasisUS: Bool
    public var audioRate: Double

    public init(centerFrequency: Double = 100e6,
                sampleRate: Double = 2_400_000,
                mode: DemodulationMode = .wfm,
                bandwidth: Double = 200_000,
                channelOffset: Double = 0,
                squelchDBFS: Float = -120,
                decoders: Set<ReceiverFeature> = [],
                stereoEnabled: Bool = true,
                deemphasisUS: Bool = true,
                audioRate: Double = 48_000) {
        self.centerFrequency = centerFrequency
        self.sampleRate = sampleRate
        self.mode = mode
        self.bandwidth = bandwidth
        self.channelOffset = channelOffset
        self.squelchDBFS = squelchDBFS
        self.decoders = decoders
        self.stereoEnabled = stereoEnabled
        self.deemphasisUS = deemphasisUS
        self.audioRate = audioRate
    }
}

/// The sub-GHz detector's current capture floor and the captures that closed
/// below its reporting peak.
public struct OOKSensitivity: Sendable, Equatable {
    public var floor: Float
    public var weakestCapturePeak: Int

    public init(floor: Float, weakestCapturePeak: Int) {
        self.floor = floor
        self.weakestCapturePeak = weakestCapturePeak
    }
}

public struct PipelineOutput {
    public var spectrum: SpectrumFrame?
    public var audio: [Float]        // interleaved stereo at audioRate
    public var signalDBFS: Float
    public var messages: [DecodedMessage]
    public var aircraft: [AircraftTrack]
    public var bursts: [OOKBurst]
    public var channelPowerDB: Float
}

/// Turns raw IQ into spectrum, audio and decoder messages. Pure and
/// synchronous, so the whole receive chain can be unit tested without threads
/// or hardware.
public final class ReceiverPipeline {
    public private(set) var configuration: PipelineConfiguration
    public let aircraftStore = AircraftStore()
    public let waterfall = WaterfallBuffer(width: 1024, height: 256)

    private let spectrum: SpectrumAnalyzer
    private var mixer: NCOMixer
    private var decimator: Decimator?
    private var decimatorKey: Int = 0
    private var decimatorBandwidth: Double = 0
    private var am = AMDemodulator()
    private var nfm = NFMDemodulator()
    private var wfm: WFMStereoDemodulator
    private var ssb = SSBDemodulator()
    private var cw = CWDemodulator()
    private var audioResampler = AudioResampler()
    private var adsb: ADSBDecoder?
    private var afsk = AFSK1200Demodulator()
    private var pocsag = POCSAGDecoder()
    private var rds = RDSDecoder()
    private var same = SAMEDecoder()
    private var ook: OOKAnalyzer?
    private var lastExpiry = Date()
    private var lastPilotLocked = false
    /// Audio-domain decoders need a whole frame, not one block. At 2.4 MS/s a
    /// block is 6.8 ms, far shorter than an APRS frame, a POCSAG batch or a SAME
    /// header, so the demodulated audio is collected and decoded in windows.
    private var audioWindow: [Float] = []
    private var audioDecodedUpTo = 0
    private var recentAudioKeys: [String] = []
    private var quietSamples = 0
    /// Seconds of new audio before another decode pass.
    private static let audioDecodeStep = 0.5
    /// Seconds kept between passes so a frame on the seam is not cut in half.
    /// Long enough for a SAME header, the longest frame these decoders read.
    private static let audioOverlap = 1.0

    public init(configuration: PipelineConfiguration) {
        self.configuration = configuration
        self.spectrum = SpectrumAnalyzer(fftSize: 2048)
        self.mixer = NCOMixer(frequency: -configuration.channelOffset,
                              sampleRate: configuration.sampleRate)
        self.wfm = WFMStereoDemodulator()
        if configuration.sampleRate >= 1.8e6 {
            self.adsb = ADSBDecoder(sampleRate: configuration.sampleRate)
        }
        if configuration.sampleRate >= 500_000 {
            self.ook = OOKAnalyzer(sampleRate: configuration.sampleRate)
        }
        aircraftStore.receiverLocation = nil
    }

    public func update(configuration newValue: PipelineConfiguration) {
        let rateChanged = abs(newValue.sampleRate - configuration.sampleRate) > 1
        let offsetChanged = abs(newValue.channelOffset - configuration.channelOffset) > 1
        configuration = newValue
        if rateChanged {
            mixer = NCOMixer(frequency: -newValue.channelOffset, sampleRate: newValue.sampleRate)
            decimator = nil
            decimatorBandwidth = 0
            adsb = newValue.sampleRate >= 1.8e6 ? ADSBDecoder(sampleRate: newValue.sampleRate) : nil
            ook = newValue.sampleRate >= 500_000 ? OOKAnalyzer(sampleRate: newValue.sampleRate) : nil
        } else if offsetChanged {
            mixer.setFrequency(-newValue.channelOffset)
        }
        if rateChanged || offsetChanged {
            rds = RDSDecoder()
            same = SAMEDecoder()
            audioWindow.removeAll()
            audioDecodedUpTo = 0
            recentAudioKeys.removeAll()
        }
    }

    public func setReceiverLocation(_ point: GeoPoint?) {
        aircraftStore.receiverLocation = point
    }

    /// What the OOK detector is actually sensitive to right now, so the UI can
    /// say what "nothing heard" means instead of implying a silent band.
    public var ookSensitivity: OOKSensitivity? {
        guard let ook else { return nil }
        return OOKSensitivity(floor: ook.detectionFloor,
                              weakestCapturePeak: ook.weakCaptureCount)
    }

    public func process(_ block: IQBlock, now: Date = Date()) -> PipelineOutput {
        guard !block.isEmpty else {
            return PipelineOutput(spectrum: nil, audio: [], signalDBFS: -160,
                                  messages: [], aircraft: [], bursts: [],
                                  channelPowerDB: -160)
        }

        let frames = spectrum.process(block,
                                      centerFrequency: configuration.centerFrequency,
                                      sampleRate: configuration.sampleRate)
        if let frame = frames.last {
            waterfall.append(frame)
        }

        let signalDBFS = block.dBFS()
        var messages: [DecodedMessage] = []
        var bursts: [OOKBurst] = []
        var audio: [Float] = []
        var channelPower = signalDBFS

        // MARK: Raw-IQ decoders

        if configuration.decoders.contains(.adsb),
           var decoder = adsb,
           configuration.sampleRate >= 1.8e6,
           abs(configuration.centerFrequency - 1090e6) < configuration.sampleRate / 2 {
            let frames = decoder.process(block)
            adsb = decoder
            for bits in frames {
                if let track = aircraftStore.ingest(bits: bits, now: now) {
                    messages.append(Self.message(for: track, frequency: 1090e6))
                }
            }
        }

        if configuration.decoders.contains(.ook),
           let analyzer = ook {
            // Retuning changes the centre without rebuilding the analyser, so
            // the measured frequency is refreshed every block.
            analyzer.centerFrequency = configuration.centerFrequency
            bursts = analyzer.process(block, timestamp: now)
            for burst in bursts {
                messages.append(Self.message(for: burst, frequency: configuration.centerFrequency))
            }
        }

        // MARK: Channelised audio

        if configuration.mode.intermediateRate > 0 {
            let ifRate = channelisedRate()
            let ifBlock = channelisedBlock(block)
            channelPower = ifBlock.isEmpty ? signalDBFS : ifBlock.dBFS()

            var mono: [Float] = []
            var stereo: StereoAudio?

            switch configuration.mode {
            case .am:
                mono = am.process(ifBlock, sampleRate: ifRate,
                                  bandwidth: min(configuration.bandwidth, ifRate * 0.9))
            case .nfm:
                mono = nfm.process(ifBlock, sampleRate: ifRate,
                                   bandwidth: min(configuration.bandwidth, ifRate * 0.9))
            case .wfm:
                let decoded = wfm.process(ifBlock, sampleRate: ifRate,
                                          stereo: configuration.stereoEnabled,
                                          deemphasisUS: configuration.deemphasisUS)
                stereo = decoded
                mono = decoded.left
                lastPilotLocked = decoded.pilotLocked
                // RDS is a 57 kHz subcarrier of the composite, not of the
                // demodulated audio, so it is decoded from the multiplex.
                if configuration.decoders.contains(.rds), !decoded.multiplex.isEmpty {
                    let changes = rds.process(multiplex: decoded.multiplex, sampleRate: ifRate)
                    for change in changes {
                        messages.append(RDSDecoder.message(for: change,
                                                           station: rds.station,
                                                           frequency: configuration.centerFrequency))
                    }
                }
            case .usb, .lsb:
                mono = ssb.process(ifBlock, sampleRate: ifRate,
                                   upperSideband: configuration.mode == .usb,
                                   bandwidth: min(configuration.bandwidth, ifRate * 0.9))
            case .cw:
                mono = cw.process(ifBlock, sampleRate: ifRate,
                                  bandwidth: min(configuration.bandwidth, ifRate * 0.9))
            }

            let gateOpen = configuration.squelchDBFS <= -119 || channelPower > configuration.squelchDBFS
            if gateOpen {
                audioResampler.configure(inputRate: ifRate,
                                         outputRate: configuration.audioRate,
                                         bandwidth: configuration.bandwidth)
                if let stereo {
                    var left = audioResampler.process(stereo.left)
                    var right = audioResampler.process(stereo.right)
                    audio = Self.interleave(&left, &right)
                } else {
                    let resampled = audioResampler.process(mono)
                    if configuration.stereoEnabled {
                        audio = Self.duplicateToStereo(resampled)
                    } else {
                        audio = resampled
                    }
                }
                // Every output path (speaker, WAV capture, external tools) needs
                // audio inside full scale. The WFM stereo matrix routinely peaks
                // above 1.0, which clipped playback, so limit rather than clip.
                let peak = audio.map { abs($0) }.max() ?? 0
                if peak > 0.95 {
                    let g = 0.95 / peak
                    for i in audio.indices { audio[i] *= g }
                }
            }

            // MARK: Audio-domain decoders (work even when muted)
            collectAudio(mono, ifRate: ifRate, into: &messages)
        }

        if now.timeIntervalSince(lastExpiry) > 5 {
            aircraftStore.expire(olderThan: 60, now: now)
            lastExpiry = now
        }

        return PipelineOutput(spectrum: frames.last,
                              audio: audio,
                              signalDBFS: signalDBFS,
                              messages: messages,
                              aircraft: aircraftStore.snapshot(),
                              bursts: bursts,
                              channelPowerDB: channelPower)
    }

    public var pilotLocked: Bool { lastPilotLocked }

    // MARK: - Audio-domain decoding

    /// Adds this block's audio to the window and, once enough new audio has
    /// arrived, runs the audio decoders over the whole window. Without this a
    /// decoder only ever saw one block and no real frame could fit inside it.
    private func collectAudio(_ mono: [Float], ifRate: Double, into messages: inout [DecodedMessage]) {
        let wanted = configuration.decoders
        guard wanted.contains(.aprs) || wanted.contains(.pocsag) || wanted.contains(.eas) else { return }
        guard !mono.isEmpty else { return }

        audioWindow.append(contentsOf: mono)

        // A short burst (one APRS packet is about 0.3 s) never reaches the step
        // on its own, so a quiet gap also closes the window. Real radios keep
        // streaming, so the gap arrives as silence.
        var meanSquare: Float = 0
        for value in mono { meanSquare += value * value }
        meanSquare /= Float(mono.count)
        quietSamples = meanSquare < 0.0001 ? quietSamples + mono.count : 0

        let newAudio = audioWindow.count - audioDecodedUpTo
        let step = Int(ifRate * Self.audioDecodeStep)
        let quietEnough = quietSamples >= Int(ifRate * 0.25)
        let minimum = Int(ifRate * 0.2)
        guard newAudio >= step || (quietEnough && newAudio >= minimum) else { return }

        let window = audioWindow
        if wanted.contains(.aprs) {
            for frame in afsk.demodulate(audio: window, sampleRate: ifRate) {
                if let message = APRSParser.message(from: frame,
                                                    frequency: configuration.centerFrequency) {
                    append(message, to: &messages)
                }
            }
        }
        if wanted.contains(.pocsag) {
            for item in pocsag.process(audio: window, sampleRate: ifRate) {
                append(DecodedMessage(
                    decoder: .pocsag,
                    title: "Pager \(item.address)",
                    detail: item.text,
                    frequency: configuration.centerFrequency,
                    fields: ["address": "\(item.address)",
                             "function": "\(item.function)",
                             "corrected bits": "\(item.correctableErrors)"]),
                       to: &messages)
            }
        }
        if wanted.contains(.eas) {
            for item in same.process(audio: window, sampleRate: ifRate) {
                append(SAMEDecoder.message(for: item,
                                           frequency: configuration.centerFrequency),
                       to: &messages)
            }
        }

        // Keep only the overlap: it was already decoded, and it lets a frame
        // that straddles the seam finish on the next pass.
        let keep = Int(ifRate * Self.audioOverlap)
        if audioWindow.count > keep {
            audioWindow.removeFirst(audioWindow.count - keep)
        }
        audioDecodedUpTo = audioWindow.count
        quietSamples = 0
    }

    /// One decoded item per real transmission: the overlap between passes can
    /// otherwise repeat a frame that was already reported.
    private func append(_ message: DecodedMessage, to messages: inout [DecodedMessage]) {
        let fields = message.fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ",")
        let key = "\(message.decoder.rawValue)|\(message.title)|\(message.detail)|\(fields)"
        guard !recentAudioKeys.contains(key) else { return }
        recentAudioKeys.append(key)
        if recentAudioKeys.count > 64 {
            recentAudioKeys.removeFirst(recentAudioKeys.count - 64)
        }
        messages.append(message)
    }

    // MARK: - Channelisation

    private func channelisedRate() -> Double {
        let target = configuration.mode.intermediateRate
        let factor = max(1, Int((configuration.sampleRate / target).rounded()))
        return configuration.sampleRate / Double(factor)
    }

    private func channelisedBlock(_ block: IQBlock) -> IQBlock {
        let target = configuration.mode.intermediateRate
        guard target > 0 else { return [] }
        let factor = max(1, Int((configuration.sampleRate / target).rounded()))
        let ifRate = configuration.sampleRate / Double(factor)

        if factor != decimatorKey || decimator == nil
            || abs(configuration.bandwidth - decimatorBandwidth) > 1 {
            decimatorKey = factor
            decimatorBandwidth = configuration.bandwidth
            decimator = Decimator(factor: factor,
                                  cutoff: min(ifRate * 0.45, configuration.bandwidth * 0.75),
                                  sampleRate: configuration.sampleRate,
                                  taps: factor > 16 ? 31 : 63)
        }

        let mixed = mixer.mix(block)
        guard var dec = decimator else { return mixed }
        let out = dec.process(mixed)
        decimator = dec
        return out
    }

    private static func duplicateToStereo(_ mono: [Float]) -> [Float] {
        var out = [Float]()
        out.reserveCapacity(mono.count * 2)
        for v in mono { out.append(v); out.append(v) }
        return out
    }

    private static func interleave(_ left: inout [Float], _ right: inout [Float]) -> [Float] {
        let n = min(left.count, right.count)
        var out = [Float]()
        out.reserveCapacity(n * 2)
        for i in 0..<n {
            out.append(left[i])
            out.append(right[i])
        }
        return out
    }

    // MARK: - Message formatting

    private static func message(for track: AircraftTrack, frequency: Double) -> DecodedMessage {
        var fields: [String: String] = [
            "ICAO": track.icao,
            "callsign": track.callsign,
            "messages": "\(track.messageCount)"
        ]
        if let alt = track.altitudeFeet { fields["altitude"] = "\(alt) ft" }
        if let speed = track.groundSpeedKt { fields["speed"] = String(format: "%.0f kt", speed) }
        if let trackDeg = track.trackDeg { fields["track"] = String(format: "%.0f°", trackDeg) }
        if let vr = track.verticalRateFPM { fields["vertical rate"] = String(format: "%.0f fpm", vr) }
        if let squawk = track.squawk { fields["squawk"] = squawk }
        if let distance = track.distanceNM { fields["distance"] = String(format: "%.1f NM", distance) }

        let detail: String
        if let alt = track.altitudeFeet, let speed = track.groundSpeedKt {
            detail = "\(alt) ft · \(Int(speed)) kt"
        } else if let alt = track.altitudeFeet {
            detail = "\(alt) ft"
        } else {
            detail = track.category
        }
        return DecodedMessage(decoder: .adsb,
                              title: track.displayName,
                              detail: detail,
                              frequency: frequency,
                              fields: fields,
                              position: track.coordinate)
    }

    private static func message(for burst: OOKBurst, frequency: Double) -> DecodedMessage {
        if let frame = burst.decodedFrames.first {
            var fields = frame.fields
            fields["modulation"] = burst.modulation.title
            fields["hex"] = frame.hex
            fields["bits"] = frame.bits
            fields["symbol"] = String(format: "%.0f µs", frame.symbolMicroseconds)
            fields["repeats"] = "\(burst.repeatCount)"
            fields["offset"] = String(format: "%+.1f kHz", burst.carrierOffset / 1000)
            return DecodedMessage(decoder: .ook,
                                  title: frame.summary,
                                  detail: "\(frame.protocolName) · \(frame.hex)",
                                  frequency: frequency,
                                  fields: fields)
        }
        var fields: [String: String] = [
            "modulation": burst.modulation.title,
            "pulses": "\(burst.pulses.count)",
            "symbol": String(format: "%.0f µs", burst.baseUnitMicroseconds),
            "offset": String(format: "%+.1f kHz", burst.carrierOffset / 1000)
        ]
        if let histogram = burst.timingHistogram {
            fields["timing"] = histogram.summary
        }
        return DecodedMessage(decoder: .ook,
                              title: burst.summary.isEmpty
                                  ? "\(burst.modulation.title) burst · \(burst.pulses.count) pulses"
                                  : burst.summary,
                              detail: burst.classification,
                              frequency: frequency,
                              fields: fields)
    }
}
