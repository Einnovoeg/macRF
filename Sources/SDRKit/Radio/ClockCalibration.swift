import Foundation

// MARK: - The correction itself

/// Frequency error of one radio's reference clock, in parts per million (ppm).
///
/// Cheap SDRs use a crystal that runs a little fast or slow. 1 ppm is 100 Hz at
/// 100 MHz, so a dongle that is 20 ppm fast puts a 162 MHz weather station
/// 3.2 kHz away from where the app expects it. That offset costs decodes: ADS-B
/// needs the pulses near the centre of the passband, and a sub-GHz burst
/// analyser measures timing on a signal it has to find first.
///
/// Sign convention: a **positive** value means the radio's clock runs fast, so
/// the tuned frequency lands **above** the frequency that was requested. That is
/// also the sign of the measured offset: "the carrier was seen 1.6 kHz above the
/// nominal frequency" is +10 ppm at 162.55 MHz.
public struct ClockCalibration: Codable, Sendable, Equatable {
    /// A correction outside this range is not a clock error: it is a different
    /// signal, a wrong reference, or a broken measurement. Refusing to store it
    /// keeps one bad measurement from wrecking every later decode.
    public static let plausibleRange = -200.0...200.0

    public var partsPerMillion: Double
    public var measuredAt: Date
    /// Carrier the reading came from, kept so the operator can see what the
    /// number was measured against.
    public var referenceHz: Double

    public init(partsPerMillion: Double, measuredAt: Date = Date(), referenceHz: Double) {
        self.partsPerMillion = partsPerMillion
        self.measuredAt = measuredAt
        self.referenceHz = referenceHz
    }

    /// True when the correction is too small to matter (below 0.01 ppm).
    public var isNegligible: Bool { abs(partsPerMillion) < 0.01 }

    /// The frequency to hand to the tuner so that `hz` lands on the air.
    ///
    /// A radio that runs fast is asked for a slightly lower number, which pulls
    /// the real signal back onto the requested frequency. `h ≈ f / (1 + ppm·1e-6)`
    /// is the first-order form of `f · (1 - ppm·1e-6)` and stays exact far beyond
    /// any error a crystal produces.
    public func corrected(_ hz: Double) -> Double {
        guard partsPerMillion != 0 else { return hz }
        return hz / (1 + partsPerMillion * 1e-6)
    }

    public var ppmText: String {
        String(format: "%+.2f ppm", partsPerMillion)
    }

    /// One line for the interface, e.g. "+12.40 ppm · measured 162.5500 MHz on
    /// 10 Dec 2026".
    public var summary: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM yyyy"
        return "\(ppmText) · measured \(FrequencyRange.format(referenceHz)) on \(formatter.string(from: measuredAt))"
    }
}

// MARK: - Per-radio storage

/// Corrections keyed by the radio's SoapySDR identity (`driver=…,serial=…`).
///
/// The identity survives a relaunch and a replug, so a correction follows the
/// hardware. Two identical radios that publish no serial share one entry — the
/// interface says so instead of pretending the key is perfect.
public struct ClockCalibrationBook: Codable, Sendable, Equatable {
    public private(set) var entries: [String: ClockCalibration]

    public init(entries: [String: ClockCalibration] = [:]) {
        self.entries = entries
    }

    public subscript(deviceID: String) -> ClockCalibration? {
        get { entries[deviceID] }
        set { entries[deviceID] = newValue }
    }

    public mutating func set(_ calibration: ClockCalibration?, for deviceID: String) {
        if let calibration {
            entries[deviceID] = calibration
        } else {
            entries.removeValue(forKey: deviceID)
        }
    }

    /// Zero when the radio has no stored correction: an uncalibrated radio is
    /// used exactly as before.
    public func ppm(for deviceID: String?) -> Double {
        guard let deviceID, let calibration = entries[deviceID] else { return 0 }
        return calibration.partsPerMillion
    }

    public var count: Int { entries.count }

    public static func decoded(from data: Data) -> ClockCalibrationBook {
        (try? JSONDecoder().decode(ClockCalibrationBook.self, from: data)) ?? ClockCalibrationBook()
    }

    public func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }
}

// MARK: - Measuring a carrier

/// What one spectrum measurement found.
public struct CarrierReading: Sendable, Equatable {
    /// Distance of the measured carrier from the frequency that was requested.
    public var offsetHz: Double
    /// Peak above the median noise floor of the search window. `measure`
    /// refuses anything below 18 dB.
    public var snrDB: Float
    /// Width of one FFT bin. This is the resolution of the measurement: the
    /// estimate cannot be claimed finer than this.
    public var binWidthHz: Double

    /// Public so a caller that measured at a deliberately shifted tuning can
    /// move the reading back to the reference frequency it really describes.
    public init(offsetHz: Double, snrDB: Float, binWidthHz: Double) {
        self.offsetHz = offsetHz
        self.snrDB = snrDB
        self.binWidthHz = binWidthHz
    }
}

public enum CarrierMeasurement {
    /// Finds the strongest carrier near the centre of a captured block and
    /// returns how far it sits from that centre.
    ///
    /// The block must come from a radio tuned to the carrier's nominal
    /// frequency. The search is limited to `searchHz` either side of centre so a
    /// stronger neighbour cannot be mistaken for the reference. A peak that
    /// touches the edge of that window is refused: it means the carrier is
    /// outside the window, so the reading would describe the window, not the
    /// carrier.
    ///
    /// Returns nil when the block is too short, the peak is too weak, or the
    /// signal is at the edge of the search window.
    ///
    /// The default 18 dB threshold is set from a measurement, not a guess: one
    /// 32 768-bin FFT of pure noise produces a chance peak about 12 dB above the
    /// median bin, so anything lower would let noise pass as a carrier. A
    /// reference signal that cannot clear 18 dB is not a reference.
    ///
    /// This does not reuse `SpectrumAnalyzer`, because that one is a display
    /// tool: it averages across frames, searches the whole span for its peak and
    /// lets the UI shift its reference level. A calibration reading needs one
    /// unsmoothed FFT, a peak restricted to the search window and a noise floor
    /// taken from that window's median, so a strong neighbour outside the window
    /// cannot win and a strong carrier cannot lift the floor it is measured
    /// against.
    public static func measure(_ block: IQBlock,
                               sampleRate: Double,
                               fftSize: Int = 32_768,
                               searchHz: Double = 50_000,
                               minimumSNRDB: Float = 18) -> CarrierReading? {
        guard sampleRate > 0, searchHz > 0, block.count >= 512 else { return nil }
        // The largest power of two the capture can fill, so a 20 000-sample
        // capture still measures with a 16 384-point FFT instead of nothing.
        var size = SignalMath.nextPowerOfTwo(min(fftSize, block.count))
        while size > block.count { size /= 2 }
        guard size >= 512, let fft = FFT(size: size) else { return nil }

        // Use the newest samples: an older part of the block may belong to a
        // different tuning step.
        let slice = Array(block.suffix(size))

        // Blackman-Harris suppresses the window skirts, so a strong neighbour
        // 20 kHz away cannot lift the noise floor around the carrier.
        let windowValues = Window.blackmanHarris.values(count: size)
        var windowed = IQBlock()
        windowed.reserveCapacity(size)
        for index in 0..<size {
            let w = windowValues[index]
            windowed.append(IQSample(i: slice[index].i * w, q: slice[index].q * w))
        }

        let scale = 1 / Float(size)
        let spectrum = fft.shiftedSpectrumDB(windowed, scale: scale)
        let binWidth = sampleRate / Double(size)
        let centre = size / 2          // DC bin in the shifted spectrum

        let halfBins = max(1, Int(searchHz / binWidth))
        let low = max(1, centre - halfBins)
        let high = min(size - 2, centre + halfBins)
        guard low < high else { return nil }

        // A cheap radio adds a DC offset at its tuning centre, and that spike is
        // often the strongest thing in the capture. It is not a reference
        // carrier: measuring it reports a perfect zero-ppm clock every time. So
        // the bins around centre are left out of both the peak search and the
        // noise floor. A carrier this close to the centre cannot be told apart
        // from the spike anyway.
        let dcRadius = 3

        // One pass for the strongest bin in the window and the window itself.
        var window: [Float] = []
        window.reserveCapacity(high - low + 1)
        var peakBin = low
        var peakDB: Float = -Float.infinity
        for index in low...high where abs(index - centre) > dcRadius {
            let value = spectrum[index]
            window.append(value)
            if value > peakDB {
                peakDB = value
                peakBin = index
            }
        }
        guard peakDB.isFinite, !window.isEmpty else { return nil }
        // Noise floor from the median of the window: one carrier and its skirts
        // cannot move it, and neither can a strong signal outside the window.
        window.sort()
        let noise = window[window.count / 2]
        // A peak on the window edge is not a measurement of its centre.
        guard peakBin > low, peakBin < high else { return nil }
        // An empty or silent capture produces bins near the bottom of the float
        // range, which can differ by tens of dB and look like a peak. Nothing
        // this quiet is a carrier.
        guard peakDB > -140 else { return nil }

        let snr = peakDB - noise
        guard snr >= minimumSNRDB else { return nil }

        // Parabolic interpolation on the three bins around the peak. On a
        // clean carrier this lands well inside one bin; the reported resolution
        // stays at one bin, because that is what can be proven.
        let left = spectrum[peakBin - 1]
        let right = spectrum[peakBin + 1]
        let denominator = left - 2 * peakDB + right
        var delta = 0.0
        if abs(denominator) > 1e-6 {
            delta = 0.5 * Double(left - right) / Double(denominator)
            delta = min(max(delta, -0.5), 0.5)
        }

        let offsetHz = (Double(peakBin - centre) + delta) * binWidth
        return CarrierReading(offsetHz: offsetHz, snrDB: snr, binWidthHz: binWidth)
    }
}

/// A finished clock measurement: the carrier reading turned into a correction
/// for one radio, with the honesty figures the interface shows.
public struct ClockMeasurement: Sendable, Equatable {
    public var referenceHz: Double
    public var offsetHz: Double
    public var ppm: Double
    public var snrDB: Float
    /// One FFT bin expressed in ppm: the finest figure this capture can support.
    public var resolutionPPM: Double
    public var measuredAt: Date
    public var calibration: ClockCalibration

    public init?(reading: CarrierReading, referenceHz: Double, measuredAt: Date = Date()) {
        guard referenceHz > 0 else { return nil }
        let errorPPM = reading.offsetHz / referenceHz * 1e6
        self.referenceHz = referenceHz
        self.offsetHz = reading.offsetHz
        self.ppm = errorPPM
        self.snrDB = reading.snrDB
        self.resolutionPPM = reading.binWidthHz / referenceHz * 1e6
        self.measuredAt = measuredAt
        self.calibration = ClockCalibration(partsPerMillion: errorPPM,
                                            measuredAt: measuredAt,
                                            referenceHz: referenceHz)
    }

    /// False when the reading is too far from the nominal frequency to be a
    /// clock error. Nothing is stored in that case.
    public var isPlausible: Bool {
        ClockCalibration.plausibleRange.contains(ppm)
    }

    public var detail: String {
        String(format: "offset %+.0f Hz · %+.2f ppm · SNR %.0f dB · resolution ±%.2f ppm",
               offsetHz, ppm, snrDB, resolutionPPM)
    }
}
