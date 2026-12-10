import Foundation

/// Iterative radix-2 complex FFT with precomputed twiddles.
/// Used for spectrum analysis, Hilbert filtering and OFDM-style inspection.
public struct FFT {
    public let size: Int
    public let levels: Int

    private let cosTable: [Float]
    private let sinTable: [Float]
    private let reversed: [Int]

    public init?(size: Int) {
        guard SignalMath.isPowerOfTwo(size), size >= 8 else { return nil }
        self.size = size
        self.levels = Int(log2(Double(size)))

        var cosT = [Float](repeating: 0, count: size / 2)
        var sinT = [Float](repeating: 0, count: size / 2)
        for k in 0..<(size / 2) {
            let angle = -2 * Float.pi * Float(k) / Float(size)
            cosT[k] = cos(angle)
            sinT[k] = sin(angle)
        }
        self.cosTable = cosT
        self.sinTable = sinT

        var rev = [Int](repeating: 0, count: size)
        var j = 0
        for i in 1..<size {
            var bit = size >> 1
            while j & bit != 0 {
                j ^= bit
                bit >>= 1
            }
            j |= bit
            rev[i] = j
        }
        self.reversed = rev
    }

    /// In-place forward transform (negative exponent, no scaling).
    public func forward(_ re: inout [Float], _ im: inout [Float]) {
        precondition(re.count == size && im.count == size, "FFT buffer size mismatch")

        for i in 0..<size {
            let j = reversed[i]
            if j > i {
                re.swapAt(i, j)
                im.swapAt(i, j)
            }
        }

        var len = 2
        while len <= size {
            let half = len >> 1
            let step = size / len
            var k = 0
            while k < size {
                var j = 0
                var t = 0
                while j < half {
                    let wr = cosTable[t]
                    let wi = sinTable[t]
                    let ur = re[k + j]
                    let ui = im[k + j]
                    let vr = re[k + j + half] * wr - im[k + j + half] * wi
                    let vi = re[k + j + half] * wi + im[k + j + half] * wr
                    re[k + j] = ur + vr
                    im[k + j] = ui + vi
                    re[k + j + half] = ur - vr
                    im[k + j + half] = ui - vi
                    j += 1
                    t += step
                }
                k += len
            }
            len <<= 1
        }
    }

    /// In-place inverse transform (positive exponent, 1/N scaling).
    public func inverse(_ re: inout [Float], _ im: inout [Float]) {
        for i in 0..<size { im[i] = -im[i] }
        forward(&re, &im)
        let scale = 1 / Float(size)
        for i in 0..<size {
            re[i] *= scale
            im[i] = -im[i] * scale
        }
    }

    /// Computes half-spectrum magnitudes (0 ... Nyquist) of a real buffer,
    /// padding or truncating to the transform size.
    public func realMagnitudes(_ samples: [Float], pad: Bool = false) -> [Float] {
        var re = [Float](repeating: 0, count: size)
        var im = [Float](repeating: 0, count: size)
        let n = min(size, samples.count)
        for i in 0..<n { re[i] = samples[i] }
        _ = pad
        forward(&re, &im)
        var mags = [Float](repeating: 0, count: size / 2)
        for k in 0..<(size / 2) {
            mags[k] = (re[k] * re[k] + im[k] * im[k]).squareRoot()
        }
        return mags
    }

    /// FFT-shifted power spectrum in dB for complex input. Bin 0 is the most
    /// negative frequency, the middle bin is DC, the last is just under Nyquist.
    public func shiftedSpectrumDB(_ block: IQBlock, scale: Float) -> [Float] {
        var re = [Float](repeating: 0, count: size)
        var im = [Float](repeating: 0, count: size)
        let n = min(size, block.count)
        for i in 0..<n {
            re[i] = block[i].i
            im[i] = block[i].q
        }
        forward(&re, &im)

        let half = size / 2
        // `scale` is an amplitude scale: a complex tone of amplitude A must read
        // 20*log10(A), so it is applied to the magnitude, not to the power.
        let offsetDB = scale > 0 ? 20 * log10(scale) : -160
        var out = [Float](repeating: -160, count: size)
        for k in 0..<size {
            let shifted = (k + half) % size
            let power = re[k] * re[k] + im[k] * im[k]
            out[shifted] = power > 0 ? 10 * log10(power) + offsetDB : -160
        }
        return out
    }
}

/// Overlap-save FFT convolution, used where an FIR would be too long-winded
/// (Hilbert transforms, channel filters with hundreds of taps).
public struct OverlapSaveConvolver {
    public let blockSize: Int
    public let filterLength: Int
    private let fft: FFT
    private var kernelRe: [Float]
    private var kernelIm: [Float]
    private var history: [Float]

    public init?(taps: [Float], blockSize: Int = 1024) {
        guard let fft = FFT(size: blockSize * 2) else { return nil }
        self.fft = fft
        self.blockSize = blockSize
        self.filterLength = taps.count
        var re = [Float](repeating: 0, count: blockSize * 2)
        var im = [Float](repeating: 0, count: blockSize * 2)
        for (i, t) in taps.enumerated() where i < blockSize {
            re[i] = t
        }
        fft.forward(&re, &im)
        self.kernelRe = re
        self.kernelIm = im
        self.history = [Float](repeating: 0, count: max(taps.count, blockSize))
    }

    public mutating func process(_ input: [Float]) -> [Float] {
        guard input.count == blockSize, let fft = Optional(fft) else { return input }
        let n = blockSize * 2
        var re = [Float](repeating: 0, count: n)
        var im = [Float](repeating: 0, count: n)
        let overlap = min(history.count, blockSize)
        for i in 0..<overlap { re[i] = history[history.count - overlap + i] }
        for i in 0..<blockSize { re[overlap + i] = input[i] }

        fft.forward(&re, &im)
        for k in 0..<n {
            let ar = re[k], ai = im[k]
            let br = kernelRe[k], bi = kernelIm[k]
            re[k] = ar * br - ai * bi
            im[k] = ar * bi + ai * br
        }
        fft.inverse(&re, &im)

        var out = [Float](repeating: 0, count: blockSize)
        let offset = overlap
        for i in 0..<blockSize {
            let idx = offset + i
            out[i] = idx < n ? re[idx] : 0
        }

        history.removeAll(keepingCapacity: true)
        history.append(contentsOf: input)
        return out
    }
}
