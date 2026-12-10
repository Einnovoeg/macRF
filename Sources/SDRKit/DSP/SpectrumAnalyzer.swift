import Foundation

/// One analysed sweep. Bins are ordered from lowest to highest frequency.
public struct SpectrumFrame: Sendable {
    public var bins: [Float]          // dBFS per bin
    public var centerFrequency: Double
    public var span: Double
    public var noiseFloor: Float
    public var peakDB: Float
    public var peakFrequency: Double
    public var timestamp: Date

    public var binWidth: Double { span / Double(max(bins.count, 1)) }

    public func frequency(atBin index: Int) -> Double {
        let start = centerFrequency - span / 2
        return start + Double(index) * binWidth
    }

    public func bin(forFrequency hz: Double) -> Int? {
        let start = centerFrequency - span / 2
        let idx = Int(((hz - start) / binWidth).rounded())
        return (idx >= 0 && idx < bins.count) ? idx : nil
    }
}

/// FFT spectrum analyser with overlap, averaging and noise-floor estimation.
public final class SpectrumAnalyzer {
    public private(set) var fftSize: Int
    public var window: Window = .blackmanHarris
    public var averaging: Float = 0.35      // 0 = frozen, 1 = no averaging
    public var referenceOffsetDB: Float = 0 // user calibration (e.g. S-meter trim)

    private var fft: FFT
    private var windowValues: [Float]
    private var pending: IQBlock = []
    private var smoothed: [Float] = []
    private var hop: Int

    public init(fftSize: Int = 2048) {
        let size = SignalMath.isPowerOfTwo(fftSize) ? fftSize : SignalMath.nextPowerOfTwo(fftSize)
        self.fftSize = size
        self.fft = FFT(size: size)!
        self.windowValues = Window.blackmanHarris.values(count: size)
        self.hop = size / 2
        self.smoothed = [Float](repeating: -160, count: size)
    }

    public func configure(fftSize newSize: Int, window newWindow: Window) {
        let size = SignalMath.isPowerOfTwo(newSize) ? newSize : SignalMath.nextPowerOfTwo(newSize)
        let sizeChanged = size != fftSize
        if sizeChanged {
            fftSize = size
            fft = FFT(size: size)!
            hop = size / 2
            smoothed = [Float](repeating: -160, count: size)
            pending.removeAll()
        }
        if sizeChanged || window != newWindow {
            window = newWindow
            windowValues = newWindow.values(count: size)
        }
    }

    /// Number of spectrum frames produced by one IQ block.
    public func process(_ block: IQBlock,
                        centerFrequency: Double,
                        sampleRate: Double) -> [SpectrumFrame] {
        pending.append(contentsOf: block)
        var frames: [SpectrumFrame] = []
        while pending.count >= fftSize {
            let slice = Array(pending[0..<fftSize])
            frames.append(analyse(slice, centerFrequency: centerFrequency, sampleRate: sampleRate))
            if pending.count > hop {
                pending.removeFirst(hop)
            } else {
                pending.removeAll()
            }
        }
        // Keep the tail bounded if a device hands us very large blocks.
        if pending.count > fftSize * 4 {
            pending.removeFirst(pending.count - fftSize)
        }
        return frames
    }

    private func analyse(_ slice: IQBlock,
                         centerFrequency: Double,
                         sampleRate: Double) -> SpectrumFrame {
        let cg = window.coherentGain(count: fftSize)
        // Complex baseband: a tone of amplitude A has |X| = A·N·cg, so scale by
        // 1/(N·cg) and the bin reads A (0 dBFS = full scale).
        let scale = 1 / (Float(fftSize) * cg)
        var windowed = IQBlock()
        windowed.reserveCapacity(fftSize)
        for i in 0..<fftSize {
            let w = windowValues[i]
            windowed.append(IQSample(i: slice[i].i * w, q: slice[i].q * w))
        }
        let raw = fft.shiftedSpectrumDB(windowed, scale: scale)

        var out = [Float](repeating: -160, count: fftSize)
        for i in 0..<fftSize {
            let v = raw[i] + referenceOffsetDB
            out[i] = smoothed[i] + (v - smoothed[i]) * averaging
            smoothed[i] = out[i]
        }

        // Noise floor from the quieter half of the bins, robust against strong carriers.
        let sorted = out.sorted()
        let cut = max(1, sorted.count / 4)
        var floorSum: Float = 0
        for i in 0..<cut { floorSum += sorted[i] }
        let floorDB = floorSum / Float(cut)

        var peakDB: Float = -160
        var peakBin = 0
        for i in 0..<out.count where out[i] > peakDB {
            peakDB = out[i]
            peakBin = i
        }

        let start = centerFrequency - sampleRate / 2
        let peakFreq = start + (Double(peakBin) + 0.5) * (sampleRate / Double(fftSize))

        return SpectrumFrame(bins: out,
                             centerFrequency: centerFrequency,
                             span: sampleRate,
                             noiseFloor: floorDB,
                             peakDB: peakDB,
                             peakFrequency: peakFreq,
                             timestamp: Date())
    }
}

/// Scrolling waterfall storage. Rows are normalized 0...1 for cheap rendering.
public final class WaterfallBuffer {
    public let width: Int
    public let height: Int
    private var rows: [[Float]]
    private var index = 0
    public private(set) var rowCount = 0

    public init(width: Int = 1024, height: Int = 256) {
        self.width = width
        self.height = height
        self.rows = Array(repeating: [Float](repeating: 0, count: width), count: height)
    }

    public func append(_ frame: SpectrumFrame) {
        var row = [Float](repeating: 0, count: width)
        let bins = frame.bins
        guard !bins.isEmpty else { return }
        let low = frame.noiseFloor - 6
        let high = low + 55
        for x in 0..<width {
            let src = Int(Float(x) / Float(width) * Float(bins.count))
            let v = bins[min(max(src, 0), bins.count - 1)]
            row[x] = SignalMath.clamp((v - low) / max(high - low, 1), 0, 1)
        }
        index = (index + 1) % height
        rows[index] = row
        rowCount = min(rowCount + 1, height)
    }

    /// Rows ordered oldest to newest.
    public func snapshot() -> [[Float]] {
        guard rowCount > 0 else { return [] }
        var out: [[Float]] = []
        out.reserveCapacity(rowCount)
        let start = (index + 1) % height
        for k in 0..<rowCount {
            out.append(rows[(start + k) % height])
        }
        return out
    }

    public func clear() {
        rows = Array(repeating: [Float](repeating: 0, count: width), count: height)
        rowCount = 0
        index = 0
    }
}
