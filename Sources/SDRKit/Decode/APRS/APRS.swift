import Foundation

/// APRS over AFSK1200 (Bell 202): correlator tone detection at eight candidate
/// symbol phases, NRZI decoding, HDLC deframing and FCS validation.
public struct AFSK1200Demodulator {
    public var sampleRate: Double

    public init(sampleRate: Double = 48_000) {
        self.sampleRate = sampleRate
    }

    public func demodulate(audio: [Float], sampleRate: Double? = nil) -> [AX25Frame] {
        let rate = sampleRate ?? self.sampleRate
        let samplesPerBit = max(8, Int((rate / 1200).rounded()))
        guard audio.count > samplesPerBit * 24 else { return [] }

        // Instantaneous-frequency discriminator over the native-rate audio.
        // Working at the input rate avoids fractional-symbol alignment errors
        // that a naive 9600 Hz decimation introduces.
        let n = audio.count
        var discriminator = FrequencyDiscriminator(taps: 95)
        let frequency = discriminator.process(audio, sampleRate: rate)

        var seen = Set<[UInt8]>()
        var frames: [AX25Frame] = []

        for phase in 0..<samplesPerBit {
            var tones: [Bool] = []
            var index = phase
            while index + samplesPerBit <= n {
                var sum: Float = 0
                for k in 0..<samplesPerBit { sum += frequency[index + k] }
                // Magnitude, not sign: the Hilbert phase convention differs by
                // platform, but |frequency| still separates mark from space.
                tones.append(abs(sum / Float(samplesPerBit)) > 1700)
                index += samplesPerBit
            }
            guard tones.count > 16 else { continue }

            // NRZI: a tone change is a 0, keeping the tone is a 1. The first
            // symbol's predecessor is unknown, so decode both hypotheses; the
            // leading flag immediately resolves which one is correct.
            for initialTone in [tones[0], !tones[0]] {
                var bits: [UInt8] = []
                bits.reserveCapacity(tones.count)
                var previous = initialTone
                for tone in tones {
                    bits.append(tone == previous ? 1 : 0)
                    previous = tone
                }
                for frameBytes in extractFrames(bits: bits) {
                    guard !seen.contains(frameBytes) else { continue }
                    seen.insert(frameBytes)
                    if let frame = AX25.parse(frameBytes) {
                        frames.append(frame)
                    }
                }
            }
        }
        return frames
    }

    private func correlate(_ window: [Float], frequency: Double, sampleRate: Double) -> Float {
        var re: Float = 0
        var im: Float = 0
        let step = Float(2 * Double.pi * frequency / sampleRate)
        for (n, sample) in window.enumerated() {
            let angle = step * Float(n)
            re += sample * cos(angle)
            im += sample * sin(angle)
        }
        return (re * re + im * im).squareRoot()
    }

    /// Finds flag-delimited frames in a raw bit stream.
    private func extractFrames(bits: [UInt8]) -> [[UInt8]] {
        var results: [[UInt8]] = []
        let flagBits = AX25.flagBits
        var i = 0
        while i + 8 <= bits.count {
            guard Array(bits[i..<(i + 8)]) == flagBits else {
                i += 1
                continue
            }
            var cursor = i + 8
            var payload: [UInt8] = []
            var foundEnd = false
            while cursor + 8 <= bits.count {
                if Array(bits[cursor..<(cursor + 8)]) == flagBits {
                    foundEnd = true
                    break
                }
                payload.append(bits[cursor])
                cursor += 1
            }
            if foundEnd, payload.count >= 17 * 8 {
                if let unstuffed = AX25.unstuff(payload) {
                    let bytes = AX25.bytes(from: unstuffed)
                    if bytes.count >= 17, AX25.fcsValid(bytes) {
                        results.append(bytes)
                    }
                }
                i = cursor
            } else {
                i += 1
            }
        }
        return results
    }

    private func resampleTo9600(_ input: [Float], inputRate: Double) -> [Float] {
        let factor = max(1, Int((inputRate / 9600).rounded()))
        guard factor > 1 else { return input }
        var filter = FIRFilter.lowpass(cutoff: 3000, sampleRate: inputRate, taps: 47)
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
        return out
    }
}

/// APRS information-field parsing.
public enum APRSParser {
    public static func message(from frame: AX25Frame, frequency: Double) -> DecodedMessage? {
        guard frame.control == 0x03, frame.pid == 0xF0 else { return nil }
        let info = frame.info
        guard let firstByte = info.first else { return nil }
        let firstChar = Character(UnicodeScalar(firstByte))
        let text = frame.infoText
        var fields: [String: String] = [
            "from": frame.source,
            "to": frame.destination
        ]
        if !frame.digipeaters.isEmpty {
            fields["path"] = frame.digipeaters.joined(separator: ",")
        }

        let hasTimestamp = "/@".contains(firstChar)
        let isPosition = "!=/@".contains(firstChar)
        var position: GeoPoint?
        if isPosition {
            position = parsePosition(info: info, hasTimestamp: hasTimestamp)
        }

        if let pos = position {
            fields["latitude"] = String(format: "%.5f", pos.latitude)
            fields["longitude"] = String(format: "%.5f", pos.longitude)
        }
        fields["info"] = text

        let comment = isPosition ? commentField(info: info, hasTimestamp: hasTimestamp) : nil
        let detail = (comment?.isEmpty == false ? comment! : text)

        return DecodedMessage(decoder: .aprs,
                              title: "\(frame.source) → \(frame.destination)",
                              detail: detail,
                              frequency: frequency,
                              fields: fields,
                              position: position)
    }

    public static func parsePosition(info: [UInt8], hasTimestamp: Bool) -> GeoPoint? {
        var index = 1
        if hasTimestamp { index += 7 }
        guard index < info.count else { return nil }

        if looksUncompressed(info, from: index) {
            guard info.count >= index + 19 else { return nil }
            guard let latText = String(bytes: info[index..<(index + 8)], encoding: .ascii),
                  let lonText = String(bytes: info[(index + 9)..<(index + 18)], encoding: .ascii) else {
                return nil
            }
            guard let lat = parseCoord(latText, degreeDigits: 2, hemi: "NS"),
                  let lon = parseCoord(lonText, degreeDigits: 3, hemi: "EW") else {
                return nil
            }
            return GeoPoint(latitude: lat, longitude: lon)
        }

        // Compressed: symbol table char, 4 base-91 latitude, 4 longitude.
        guard info.count >= index + 9 else { return nil }
        var y = 0, x = 0
        for k in 1...4 { y = y * 91 + Int(info[index + k]) - 33 }
        for k in 5...8 { x = x * 91 + Int(info[index + k]) - 33 }
        guard y > 0, x > 0 else { return nil }
        let lat = 90.0 - Double(y) / 380_926.0
        let lon = -180.0 + Double(x) / 190_463.0
        return GeoPoint(latitude: lat, longitude: lon)
    }

    private static func looksUncompressed(_ info: [UInt8], from index: Int) -> Bool {
        guard info.count > index + 7 else { return false }
        let latChars = info[index..<(index + 8)]
        let digits = latChars.prefix(2).allSatisfy { $0 >= 48 && $0 <= 57 }
        let hemi = latChars.last == UInt8(ascii: "N") || latChars.last == UInt8(ascii: "S")
        return digits && hemi
    }

    /// Parses `4903.50N` / `07201.75W`. Ambiguous spaces are treated as zeros.
    public static func parseCoord(_ text: String, degreeDigits: Int, hemi: String) -> Double? {
        guard text.count >= degreeDigits + 5 else { return nil }
        let chars = Array(text)
        guard let hemisphere = chars.last.map(String.init),
              hemi.contains(hemisphere.uppercased()) else { return nil }
        let digits = chars[0..<(degreeDigits + 5)].map { $0 == " " ? "0" : String($0) }
        let degrees = Double(digits[0..<degreeDigits].joined()) ?? 0
        let minutes = Double(digits[degreeDigits..<digits.count].joined()) ?? 0
        var value = degrees + minutes / 60
        if hemisphere.uppercased() == "S" || hemisphere.uppercased() == "W" {
            value = -value
        }
        return value
    }

    static func commentField(info: [UInt8], hasTimestamp: Bool) -> String? {
        let offset = 1 + (hasTimestamp ? 7 : 0) + 19
        guard info.count > offset else { return nil }
        return String(bytes: info[offset...], encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Modulator used to build test vectors and round-trip tests.
public enum APRSEncoder {
    public static func frame(source: String,
                             destination: String = "APRS",
                             digipeaters: [String] = ["WIDE1-1", "WIDE2-1"],
                             info: String) -> [UInt8] {
        AX25.build(destination: destination, source: source,
                   digipeaters: digipeaters, info: info)
    }

    /// Produces AFSK audio for a frame (flags + stuffed payload + flags).
    public static func audio(for frame: [UInt8], sampleRate: Double = 48_000) -> [Float] {
        let payload = AX25.stuff(AX25.bits(from: frame))
        var bits: [UInt8] = []
        // Several leading flags matter: the first NRZI symbol has no known
        // predecessor, so a single flag would be lost to that ambiguity.
        for _ in 0..<3 { bits += AX25.flagBits }
        bits += payload
        for _ in 0..<2 { bits += AX25.flagBits }

        // NRZI: a 1 keeps the tone, a 0 flips it.
        var tones: [Bool] = []
        var mark = true
        for bit in bits {
            if bit == 0 { mark.toggle() }
            tones.append(mark)
        }

        var out: [Float] = []
        let samplesPerBit = sampleRate / 1200
        var phase: Float = 0
        for tone in tones {
            let freq: Float = tone ? 1200 : 2200
            let n = Int(samplesPerBit)
            for _ in 0..<n {
                out.append(0.6 * sin(phase))
                phase += Float(SignalMath.twoPi) * freq / Float(sampleRate)
                if phase > SignalMath.twoPi { phase -= SignalMath.twoPi }
            }
        }
        return out
    }
}
