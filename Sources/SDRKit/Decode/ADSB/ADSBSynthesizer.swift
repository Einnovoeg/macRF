import Foundation

/// Builds valid Mode S extended squitters. Used by the built-in signal
/// simulator and by the test suite to prove the decoder round-trips.
public enum ModeSEncoder {
    /// Assembles a 112-bit DF17 frame with a correct CRC.
    public static func extendedSquitter(icao: UInt32, capability: UInt8 = 5, me: [UInt8]) -> [UInt8] {
        precondition(me.count == 56)
        var bits = [UInt8]()
        bits.reserveCapacity(112)
        append(value: 17, width: 5, to: &bits)
        append(value: UInt32(capability & 0x7), width: 3, to: &bits)
        append(value: icao & 0xFFFFFF, width: 24, to: &bits)
        bits.append(contentsOf: me)
        let crc = ModeS.crc(bits: bits[0..<88])
        append(value: crc, width: 24, to: &bits)
        return bits
    }

    public static func append(value: UInt32, width: Int, to bits: inout [UInt8]) {
        var v = value
        var out = [UInt8](repeating: 0, count: width)
        for i in stride(from: width - 1, through: 0, by: -1) {
            out[i] = UInt8(v & 1)
            v >>= 1
        }
        bits.append(contentsOf: out)
    }

    static func me(value: UInt32, width: Int) -> [UInt8] {
        var bits = [UInt8]()
        append(value: value, width: width, to: &bits)
        return bits
    }

    /// TC 1-4 identification message.
    public static func identification(callsign: String) -> [UInt8] {
        let alphabet = "?ABCDEFGHIJKLMNOPQRSTUVWXYZ????? ???????????????0123456789??????"
        let chars = Array(alphabet)
        var bits = me(value: 4, width: 5)          // TC 4: category set A
        bits += me(value: 1, width: 3)             // category A1
        let upper = callsign.uppercased().padding(toLength: 8, withPad: " ", startingAt: 0)
        for ch in upper.prefix(8) {
            let idx = chars.firstIndex(of: ch) ?? 32
            bits += me(value: UInt32(idx), width: 6)
        }
        return bits
    }

    /// CPR-encodes a latitude/longitude pair for airborne position messages.
    public static func cprEncode(latitude: Double, longitude: Double, odd: Bool)
        -> (lat: UInt32, lon: UInt32)
    {
        let dLat = 360.0 / (odd ? 59.0 : 60.0)
        let yz = floor(131072.0 * (CPR.mod(latitude, dLat) / dLat) + 0.5)
        let rlat = dLat * (yz / 131072.0 + floor(latitude / dLat))
        let nlValue = Double(CPR.nl(latitude: rlat))
        let zones = max(nlValue - (odd ? 1 : 0), 1)
        let dLon = 360.0 / zones
        let xz = floor(131072.0 * (CPR.mod(longitude, dLon) / dLon) + 0.5)
        return (UInt32(yz.truncatingRemainder(dividingBy: 131072)) & 0x1FFFF,
                UInt32(xz.truncatingRemainder(dividingBy: 131072)) & 0x1FFFF)
    }

    /// TC 9-18 airborne position with barometric altitude.
    public static func airbornePosition(latitude: Double, longitude: Double,
                                        altitudeFeet: Int, odd: Bool) -> [UInt8] {
        let cpr = cprEncode(latitude: latitude, longitude: longitude, odd: odd)
        let n = UInt32((altitudeFeet + 1000) / 25)
        // Re-insert the Q bit at position 4.
        let ac12 = ((n & 0x7F0) << 1) | 0x10 | (n & 0x0F)
        var bits = me(value: 11, width: 5)         // TC 11
        bits += me(value: 0, width: 2)             // surveillance status
        bits += me(value: 0, width: 1)             // single antenna flag
        bits += me(value: ac12, width: 12)
        bits += me(value: 0, width: 1)             // UTC sync
        bits += me(value: odd ? 1 : 0, width: 1)   // CPR format
        bits += me(value: cpr.lat, width: 17)
        bits += me(value: cpr.lon, width: 17)
        return bits
    }

    /// TC 19 subtype 1 airborne velocity (ground speed).
    public static func velocity(speedKt: Double, trackDeg: Double, verticalFPM: Double) -> [UInt8] {
        let rad = trackDeg * .pi / 180
        let ew = speedKt * sin(rad)
        let ns = speedKt * cos(rad)
        let ewRaw = UInt32(abs(ew).rounded()) + 1
        let nsRaw = UInt32(abs(ns).rounded()) + 1
        var bits = me(value: 19, width: 5)
        bits += me(value: 1, width: 3)             // subtype 1
        bits += me(value: 0, width: 1)             // intent change
        bits += me(value: 0, width: 1)             // reserved
        bits += me(value: 0, width: 3)             // NACv
        bits += me(value: ew < 0 ? 1 : 0, width: 1)
        bits += me(value: min(ewRaw, 1023), width: 10)
        bits += me(value: ns < 0 ? 1 : 0, width: 1)
        bits += me(value: min(nsRaw, 1023), width: 10)
        bits += me(value: 0, width: 1)             // vertical rate source
        bits += me(value: verticalFPM < 0 ? 1 : 0, width: 1)
        bits += me(value: UInt32(abs(verticalFPM) / 64) + 1, width: 9)
        bits += me(value: 0, width: 2)             // reserved
        bits += me(value: 0, width: 1)             // GNSS-baro difference sign
        bits += me(value: 0, width: 7)             // GNSS-baro difference
        return bits
    }

    /// Modulates a bit frame as a 1090 MHz Mode S PPM burst at `sampleRate`.
    public static func iq(forBits bits: [UInt8],
                          sampleRate: Double,
                          amplitude: Float = 0.5) -> IQBlock {
        let samplesPerUS = sampleRate / 1_000_000
        let totalUS = 8.0 + Double(bits.count)
        let count = Int(totalUS * samplesPerUS) + 4
        var out = IQBlock(repeating: IQSample.zero, count: count)

        func pulse(atUS us: Double, durationUS: Double = 0.5) {
            let start = Int((us * samplesPerUS).rounded())
            let length = max(1, Int((durationUS * samplesPerUS).rounded()))
            for k in 0..<length where start + k < count {
                out[start + k] = IQSample(i: amplitude, q: 0)
            }
        }

        // Preamble: pulses at 0.0, 1.0, 3.5, 4.5 us.
        pulse(atUS: 0.0)
        pulse(atUS: 1.0)
        pulse(atUS: 3.5)
        pulse(atUS: 4.5)

        for (index, bit) in bits.enumerated() {
            let bitStart = 8.0 + Double(index)
            pulse(atUS: bitStart + (bit == 1 ? 0.0 : 0.5))
        }
        return out
    }
}

/// Small helpers used to build synthetic transmissions for tests.
public enum TransmitSynthesis {
    /// OOK burst with a repeating PWM remote-style pattern.
    public static func ookBurst(sampleRate: Double,
                                carrierOffset: Double = 0,
                                amplitude: Float = 0.6,
                                pulses: [(onUS: Double, offUS: Double)]) -> IQBlock {
        var out = IQBlock()
        var phase: Float = 0
        let step = Float(2 * Double.pi * carrierOffset / sampleRate)
        func append(us: Double, on: Bool) {
            let n = Int(us * sampleRate / 1_000_000)
            for _ in 0..<max(0, n) {
                let v: Float = on ? amplitude : 0
                out.append(IQSample(i: v * cos(phase), q: v * sin(phase)))
                phase += step
            }
        }
        for p in pulses {
            append(us: p.onUS, on: true)
            append(us: p.offUS, on: false)
        }
        return out
    }

    /// AFSK1200 APRS-style burst.
    public static func afsk1200(bits: [UInt8], sampleRate: Double, amplitude: Float = 0.6) -> [Float] {
        var out = [Float]()
        let samplesPerBit = sampleRate / 1200.0
        var phase: Float = 0
        for bit in bits {
            let freq: Float = bit == 1 ? 1200 : 2200
            let n = Int(samplesPerBit)
            for _ in 0..<n {
                out.append(amplitude * sin(phase))
                phase += Float(SignalMath.twoPi) * freq / Float(sampleRate)
                if phase > SignalMath.twoPi { phase -= SignalMath.twoPi }
            }
        }
        return out
    }

    /// FM-modulates a real audio waveform onto IQ at the given deviation.
    public static func fm(audio: [Float], sampleRate: Double, deviation: Double) -> IQBlock {
        var out = IQBlock()
        out.reserveCapacity(audio.count)
        var phase: Float = 0
        let k = Float(deviation / sampleRate) * Float(SignalMath.twoPi)
        for a in audio {
            out.append(IQSample(i: cos(phase), q: sin(phase)))
            phase += k * a
            if phase > SignalMath.twoPi { phase -= SignalMath.twoPi }
            if phase < -SignalMath.twoPi { phase += SignalMath.twoPi }
        }
        return out
    }

    /// White Gaussian noise with a given RMS amplitude.
    public static func noise(count: Int, amplitude: Float, seed: UInt64 = 7) -> IQBlock {
        var rng = SplitMix64(seed: seed)
        var out = IQBlock()
        out.reserveCapacity(count)
        for _ in 0..<count {
            out.append(IQSample(i: rng.nextGaussian() * amplitude,
                                q: rng.nextGaussian() * amplitude))
        }
        return out
    }
}
