import Foundation

/// A decoded pager message.
public struct POCSAGMessage: Sendable, Equatable {
    public var address: Int
    public var function: Int
    public var text: String
    public var numeric: Bool
    public var timestamp: Date
    public var correctableErrors: Int
}

/// POCSAG 1200/2400 baud receiver. Takes discriminator audio from the NFM
/// demodulator, recovers the FSK symbols with a quadrature discriminator and
/// decodes BCH-protected batches.
public struct POCSAGDecoder {
    public var baud: Int
    public var maxCorrectableBits: Int

    private static let syncWord: UInt32 = 0x7CD2_15D8
    private static let idleWord: UInt32 = 0x7A89_C197
    private static let generator: UInt32 = 0x769

    public init(baud: Int = 1200, maxCorrectableBits: Int = 2) {
        self.baud = baud
        self.maxCorrectableBits = maxCorrectableBits
    }

    public func process(audio: [Float], sampleRate: Double) -> [POCSAGMessage] {
        let target = Double(baud) * 20.0
        let (resampled, rate) = resample(audio, inputRate: sampleRate, target: target)
        guard resampled.count > 600 else { return [] }

        // The input is already FM-discriminator audio, so it is a bipolar NRZ
        // waveform: integrate each bit and slice at zero. Running a Hilbert
        // instantaneous-frequency estimate here would throw the sign away.
        var dc: Float = 0
        var disc = [Float](repeating: 0, count: resampled.count)
        for i in resampled.indices {
            dc += 0.0005 * (resampled[i] - dc)
            disc[i] = resampled[i] - dc
        }

        let spb = max(4, Int((rate / Double(baud)).rounded()))
        var messages: [POCSAGMessage] = []
        var dedupe = Set<String>()

        for polarity in [false, true] {
            for phase in 0..<spb {
                var bits: [UInt8] = []
                var index = phase
                while index < disc.count {
                    // Accept a partial trailing bit: the anti-alias filter's
                    // delay routinely costs the last sample or two, and dropping
                    // that bit loses the final codeword of a batch.
                    let end = min(index + spb, disc.count)
                    if end - index < spb / 2 { break }
                    var sum: Float = 0
                    for k in index..<end { sum += disc[k] }
                    var bit: UInt8 = sum < 0 ? 1 : 0
                    if polarity { bit ^= 1 }
                    bits.append(bit)
                    index += spb
                }
                guard bits.count > 40 else { continue }
                for message in decodeBatches(bits: bits) {
                    let key = "\(message.address)-\(message.text)"
                    if dedupe.contains(key) { continue }
                    dedupe.insert(key)
                    messages.append(message)
                }
            }
        }
        return messages
    }

    private func decodeBatches(bits: [UInt8]) -> [POCSAGMessage] {
        var out: [POCSAGMessage] = []
        var currentAddress: Int?
        var currentFunction = 0
        var payloadBits: [UInt8] = []
        var errorTotal = 0

        func flush() {
            guard let address = currentAddress else { return }
            let text = Self.text(from: payloadBits)
            if !text.isEmpty {
                out.append(POCSAGMessage(address: address,
                                         function: currentFunction,
                                         text: text,
                                         numeric: false,
                                         timestamp: Date(),
                                         correctableErrors: errorTotal))
            }
            currentAddress = nil
            payloadBits.removeAll()
            errorTotal = 0
        }

        var index = 0
        while index + 32 <= bits.count {
            guard word(bits, at: index) == Self.syncWord else {
                index += 1
                continue
            }
            index += 32
            var slot = 0
            while slot < 16, index + 32 <= bits.count {
                if word(bits, at: index) == Self.syncWord { break }
                var codeword: UInt32 = 0
                for k in 0..<32 {
                    codeword = (codeword << 1) | UInt32(bits[index + k] & 1)
                }
                index += 32

                // Idle codewords are padding: skip them but stay in the batch so
                // an address in a later frame is still found.
                if codeword == Self.idleWord {
                    slot += 1
                    continue
                }
                let corrected = Self.correct(codeword, maxBits: maxCorrectableBits)
                guard let resolved = corrected.word else {
                    slot += 1
                    continue
                }
                errorTotal += corrected.errors

                let flag = (resolved >> 30) & 1
                if flag == 0 {
                    flush()
                    // 31-bit word: flag(30), address(29…12), function(11…10).
                    let address18 = (resolved >> 12) & 0x3FFFF
                    let function = Int((resolved >> 10) & 0x3)
                    currentAddress = Int(address18) << 3 | (slot / 2)
                    currentFunction = function
                } else {
                    let payload = (resolved >> 10) & 0xFFFFF
                    for k in stride(from: 19, through: 0, by: -1) {
                        payloadBits.append(UInt8((payload >> UInt32(k)) & 1))
                    }
                }
                slot += 1
            }
            // Message state deliberately survives the batch boundary: long
            // alphanumeric pages continue into the next 16-codeword batch.
        }
        flush()
        return out
    }

    private func word(_ bits: [UInt8], at index: Int) -> UInt32 {
        var w: UInt32 = 0
        for k in 0..<32 { w = (w << 1) | UInt32(bits[index + k] & 1) }
        return w
    }

    private func resample(_ input: [Float], inputRate: Double, target: Double)
        -> (samples: [Float], rate: Double)
    {
        let factor = max(1, Int((inputRate / target).rounded()))
        let rate = inputRate / Double(factor)
        guard factor > 1 else { return (input, inputRate) }
        var filter = FIRFilter.lowpass(cutoff: min(rate * 0.45, 10_000),
                                       sampleRate: inputRate, taps: 47)
        var out: [Float] = []
        out.reserveCapacity(input.count / factor + 1)
        var phase = 0
        for sample in input {
            let y = filter.process(sample)
            phase += 1
            if phase >= factor {
                phase = 0
                out.append(y)
            }
        }
        return (out, rate)
    }

    // MARK: - BCH(31,21) with even parity

    static func syndrome(_ word31: UInt32) -> UInt32 {
        var w = word31 & 0x7FFF_FFFF
        for i in stride(from: 30, through: 10, by: -1) {
            if (w >> UInt32(i)) & 1 == 1 {
                w ^= generator << UInt32(i - 10)
            }
        }
        return w & 0x3FF
    }

    /// Corrects up to `maxBits` errors using syndrome search.
    static func correct(_ codeword32: UInt32, maxBits: Int) -> (word: UInt32?, errors: Int) {
        let word31 = codeword32 >> 1
        if syndrome(word31) == 0 { return (word31, 0) }
        guard maxBits >= 1 else { return (nil, 0) }

        for bit in 0..<31 {
            let candidate = word31 ^ (1 << UInt32(bit))
            if syndrome(candidate) == 0 { return (candidate, 1) }
        }
        guard maxBits >= 2 else { return (nil, 0) }
        for a in 0..<31 {
            for b in (a + 1)..<31 {
                let candidate = word31 ^ (1 << UInt32(a)) ^ (1 << UInt32(b))
                if syndrome(candidate) == 0 { return (candidate, 2) }
            }
        }
        return (nil, 0)
    }

    /// Converts a payload bit stream to 7-bit characters (LSB first per byte).
    static func text(from bits: [UInt8]) -> String {
        var scalars = ""
        var index = 0
        while index + 7 <= bits.count {
            var value: UInt8 = 0
            for k in 0..<7 {
                value |= (bits[index + k] & 1) << UInt8(k)
            }
            if value >= 32 && value < 127 {
                scalars.append(Character(UnicodeScalar(value)))
            } else if value == 0 {
                break
            }
            index += 7
        }
        return scalars
    }
}

/// Builds valid POCSAG batches for round-trip tests and synthetic vectors.
public enum POCSAGEncoder {
    public static func batchBits(address: Int, function: Int, text: String) -> [UInt8] {
        var codewords = [UInt32](repeating: 0x7A89_C197, count: 16)

        func encode(data21: UInt32) -> UInt32 {
            var shifted = data21 << 10
            for i in stride(from: 30, through: 10, by: -1) {
                if (shifted >> UInt32(i)) & 1 == 1 {
                    shifted ^= 0x769 << UInt32(i - 10)
                }
            }
            let check = shifted & 0x3FF
            var word31 = (data21 << 10) | check
            let parity: UInt32 = word31.nonzeroBitCount % 2 == 0 ? 0 : 1
            word31 = (word31 << 1) | parity
            return word31
        }

        let frame = address & 0x7
        let addressWord: UInt32 = (0 << 20)
            | (UInt32(address >> 3) << 2)
            | UInt32(function & 0x3)
        codewords[frame * 2] = encode(data21: addressWord)

        var payload: [UInt8] = []
        for byte in text.utf8.prefix(80) {
            let value = byte & 0x7F
            for k in 0..<7 { payload.append((value >> UInt8(k)) & 1) }
        }
        var chunks: [UInt32] = []
        var index = 0
        while index < payload.count {
            var chunk: UInt32 = 0
            for k in 0..<20 {
                chunk <<= 1
                if index + k < payload.count { chunk |= UInt32(payload[index + k]) }
            }
            chunks.append(chunk)
            index += 20
        }

        // A message can span batches. Each batch carries its own sync word and
        // unused slots stay idle, which also pads the final payload codeword so
        // a receiver never has to decide the last bit on a truncated stream.
        var batches: [[UInt32]] = []
        var batch = codewords
        var slot = frame * 2 + 1
        for chunk in chunks {
            if slot >= 16 {
                batches.append(batch)
                batch = [UInt32](repeating: 0x7A89_C197, count: 16)
                slot = 0
            }
            batch[slot] = encode(data21: (1 << 20) | chunk)
            slot += 1
        }
        batches.append(batch)

        var bits: [UInt8] = []
        for k in 0..<576 { bits.append(UInt8(k % 2)) }
        let sync: UInt32 = 0x7CD2_15D8
        for oneBatch in batches {
            for k in stride(from: 31, through: 0, by: -1) {
                bits.append(UInt8((sync >> UInt32(k)) & 1))
            }
            for cw in oneBatch {
                for k in stride(from: 31, through: 0, by: -1) {
                    bits.append(UInt8((cw >> UInt32(k)) & 1))
                }
            }
        }
        return bits
    }

    /// Produces discriminator-style NRZ audio: bit 0 is +deviation, bit 1 is
    /// -deviation. A real cosine cannot represent negative deviation, so the
    /// old tone-switching generator was mathematically identical for both bits.
    public static func audio(bits: [UInt8], sampleRate: Double = 48_000, baud: Int = 1200) -> [Float] {
        var out: [Float] = []
        out.reserveCapacity(bits.count * Int(sampleRate / Double(baud)))
        let samplesPerBit = sampleRate / Double(baud)
        for bit in bits {
            let level: Float = bit == 1 ? -0.8 : 0.8
            let n = max(1, Int(samplesPerBit))
            for _ in 0..<n { out.append(level) }
        }
        return out
    }
}
