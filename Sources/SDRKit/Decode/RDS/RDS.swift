import Foundation

/// RDS (Radio Data System) rides on a 57 kHz suppressed subcarrier inside a
/// broadcast FM multiplex. This decoder recovers the carrier with a Costas
/// loop, slices the biphase symbols, checks the 26-bit blocks against the
/// standard offset words and assembles programme service, RadioText, programme
/// type, alternative frequencies and clock time.
public enum RDSCoding {
    /// g(x) = x^10 + x^8 + x^7 + x^5 + x^4 + x^3 + 1
    public static let generator: UInt32 = 0x5B9
    public static let offsetA: UInt32 = 0x0FC
    public static let offsetB: UInt32 = 0x198
    public static let offsetC: UInt32 = 0x168
    public static let offsetCPrime: UInt32 = 0x350
    public static let offsetD: UInt32 = 0x1B4

    /// Remainder of a 26-bit block divided by the RDS generator polynomial.
    public static func syndrome(_ block: UInt32) -> UInt32 {
        var register = block & 0x3FF_FFFF
        for shift in stride(from: 25, through: 10, by: -1) {
            if register & (1 << UInt32(shift)) != 0 {
                register ^= generator << UInt32(shift - 10)
            }
        }
        return register & 0x3FF
    }

    /// The ten check bits that make `syndrome(data << 10 | check)` equal the
    /// block's offset word. Remainders are linear over GF(2), so the check bits
    /// are the data remainder XOR the offset.
    public static func checkBits(data: UInt16, offset: UInt32) -> UInt32 {
        syndrome(UInt32(data) << 10) ^ offset
    }

    public static func block(data: UInt16, offset: UInt32) -> UInt32 {
        (UInt32(data) << 10) | checkBits(data: data, offset: offset)
    }
}

/// Everything RDS has told us about the station so far. Fields stay nil until
/// the corresponding group has actually been received.
public struct RDSStation: Sendable, Equatable {
    public var programIdentification: Int?
    public var programService: String?
    public var radioText: String?
    public var programTypeCode: Int?
    public var clock: Date?
    public var alternativeFrequencies: [Double] = []
    public var groupsDecoded = 0

    public init() {}

    public var piHex: String {
        programIdentification.map { String(format: "%04X", $0) } ?? "—"
    }

    public var programTypeName: String {
        RDSDecoder.programTypeName(programTypeCode ?? 0)
    }
}

/// A change worth putting in the message feed. Repeated identical groups do not
/// produce repeats: a station name is emitted once, RadioText when the text
/// actually changes, the clock once per minute.
public enum RDSChange: Sendable, Equatable {
    case programService(String)
    case radioText(String)
    case programType(code: Int, name: String)
    case clock(Date)
    case alternativeFrequencies([Double])
}

public struct RDSDecoder {
    public private(set) var station = RDSStation()

    /// 19 kHz intermediate: exactly 16 samples per 1187.5 bit/s data bit, so a
    /// bit is eight samples of one polarity followed by eight of the other.
    private static let decodeRate: Double = 19_000
    private static let lockSamples = 4_750       // 0.25 s used to find bit timing
    private static let bitRate: Double = 1_187.5

    private var configuredRate: Double = 0
    private var bandpass: FIRFilter?
    private var iFilter: FIRFilter?
    private var qFilter: FIRFilter?
    private var ncoPhase: Float = 0
    private var ncoIncrement: Float = 0
    private var sampleCounter = 0
    private var decimation = 1
    private var basebandRate: Double = 0
    private var costasPhase: Float = 0
    private var costasFrequency: Float = 0
    private let costasAlpha: Float = 0.002
    private let costasBeta: Float = 0.00005

    private var pending: [Float] = []
    private var nextPosition: Double = 0
    private var symbols: [Float] = []
    private var timingPhase: Int?
    private var bitCursor = 0
    private var bits: [UInt8] = []
    private var lastDifferential: UInt8 = 0

    private var psCharacters = [Character?](repeating: nil, count: 8)
    private var rtCharacters = [Character?](repeating: nil, count: 64)
    private var lastPS: String?
    private var lastRT: String?
    private var lastPTY: Int?
    private var lastClockMinute: Int?

    public init() {}

    public mutating func reset() {
        let rate = configuredRate
        self = RDSDecoder()
        if rate > 0 { configure(rate: rate) }
    }

    /// Feeds the demodulated FM multiplex. Returns only changes, so a caller
    /// can append them to a feed without filtering duplicates.
    public mutating func process(multiplex: [Float], sampleRate: Double) -> [RDSChange] {
        guard sampleRate >= 120_000, !multiplex.isEmpty else { return [] }
        if abs(sampleRate - configuredRate) > 1 { configure(rate: sampleRate) }

        var baseband: [Float] = []
        baseband.reserveCapacity(multiplex.count / max(decimation, 1) + 1)

        for sample in multiplex {
            let filtered = bandpass?.process(sample) ?? sample
            let c = cos(ncoPhase)
            let s = sin(ncoPhase)
            let i = filtered * c
            let q = -filtered * s
            ncoPhase += ncoIncrement
            if ncoPhase > SignalMath.twoPi { ncoPhase -= SignalMath.twoPi }
            if ncoPhase < -SignalMath.twoPi { ncoPhase += SignalMath.twoPi }
            let fi = iFilter?.process(i) ?? i
            let fq = qFilter?.process(q) ?? q
            sampleCounter += 1
            guard sampleCounter % decimation == 0 else { continue }

            // Costas loop for suppressed-carrier BPSK: sign(I)·Q is the phase
            // error. A 180° ambiguity is harmless because the data is
            // differentially encoded.
            let cc = cos(costasPhase)
            let ss = sin(costasPhase)
            let di = fi * cc + fq * ss
            let dq = fq * cc - fi * ss
            let error = (di >= 0 ? 1 : -1) * dq
            costasFrequency += costasBeta * error
            costasPhase += costasFrequency + costasAlpha * error
            if costasPhase > SignalMath.twoPi { costasPhase -= SignalMath.twoPi }
            if costasPhase < -SignalMath.twoPi { costasPhase += SignalMath.twoPi }
            baseband.append(di)
        }

        let resampled = resample(baseband, from: basebandRate, to: Self.decodeRate)
        symbols.append(contentsOf: resampled)
        var changes: [RDSChange] = []

        // The bit clock is found once and then kept: the transmitter's clock is
        // stable, and re-searching every block used to drop the same group at
        // every block boundary.
        if timingPhase == nil, symbols.count >= Self.lockSamples {
            if let phase = Self.bestPhase(in: Array(symbols.prefix(Self.lockSamples))) {
                timingPhase = phase
                bitCursor = phase
            }
        }
        if timingPhase != nil {
            var index = bitCursor
            while index + 16 <= symbols.count {
                var y: Float = 0
                for k in 0..<8 { y += symbols[index + k] }
                for k in 8..<16 { y -= symbols[index + k] }
                let symbol: UInt8 = y >= 0 ? 1 : 0
                bits.append(symbol ^ lastDifferential)
                lastDifferential = symbol
                index += 16
            }
            bitCursor = index
            if bitCursor > 0 {
                symbols.removeFirst(bitCursor)
                bitCursor = 0
            }
            changes = synchronize()
        }
        if symbols.count > Self.lockSamples * 4 {
            symbols.removeFirst(symbols.count - Self.lockSamples)
        }
        return changes
    }

    // MARK: - Configuration

    private mutating func configure(rate: Double) {
        configuredRate = rate
        decimation = max(1, Int((rate / 60_000).rounded()))
        basebandRate = rate / Double(decimation)
        bandpass = FIRFilter.bandpass(low: 54_000, high: 60_000, sampleRate: rate, taps: 151)
        iFilter = FIRFilter.lowpass(cutoff: 3_000, sampleRate: rate, taps: 63)
        qFilter = FIRFilter.lowpass(cutoff: 3_000, sampleRate: rate, taps: 63)
        ncoIncrement = Float(2 * Double.pi * 57_000 / rate)
        ncoPhase = 0
        costasPhase = 0
        costasFrequency = 0
        sampleCounter = 0
        pending.removeAll()
        nextPosition = 0
        symbols.removeAll()
        timingPhase = nil
        bitCursor = 0
        bits.removeAll()
        lastDifferential = 0
    }

    /// Linear interpolation from the Costas baseband rate to 19 kHz, carrying
    /// the fractional position across calls so block boundaries do not jitter.
    private mutating func resample(_ input: [Float], from: Double, to: Double) -> [Float] {
        guard !input.isEmpty, from > 0, to > 0 else { return [] }
        let step = from / to
        pending.append(contentsOf: input)
        var out: [Float] = []
        while true {
            let index = Int(nextPosition)
            guard index + 1 < pending.count else { break }
            let frac = Float(nextPosition - Double(index))
            out.append(pending[index] * (1 - frac) + pending[index + 1] * frac)
            nextPosition += step
        }
        let consumed = min(Int(nextPosition), pending.count)
        if consumed > 0 {
            pending.removeFirst(consumed)
            nextPosition -= Double(consumed)
        }
        return out
    }

    // MARK: - Symbol slicing

    /// Biphase matched filter. Each data bit is 16 samples at 19 kHz: eight of
    /// one polarity, eight of the other. The clock phase is recovered by trying
    /// every sample offset and keeping the one with the most energy.
    private static func bestPhase(in chunk: [Float]) -> Int? {
        guard chunk.count >= 32 else { return nil }
        var bestPhase = 0
        var bestScore: Float = -1
        for phase in 0..<16 {
            var score: Float = 0
            var index = phase
            while index + 16 <= chunk.count {
                var y: Float = 0
                for k in 0..<8 { y += chunk[index + k] }
                for k in 8..<16 { y -= chunk[index + k] }
                score += abs(y)
                index += 16
            }
            if score > bestScore {
                bestScore = score
                bestPhase = phase
            }
        }
        return bestScore > Float(chunk.count) * 0.01 ? bestPhase : nil
    }

    // MARK: - Block synchronisation

    private mutating func synchronize() -> [RDSChange] {
        var changes: [RDSChange] = []
        var index = 0
        while index + 104 <= bits.count {
            guard let a = block(at: index, offset: RDSCoding.offsetA),
                  let b = block(at: index + 26, offset: RDSCoding.offsetB) else {
                index += 1
                continue
            }
            if let c = block(at: index + 52, offset: RDSCoding.offsetC),
               let d = block(at: index + 78, offset: RDSCoding.offsetD) {
                parseGroup(a: a, b: b, c: c, d: d, version: 0, changes: &changes)
                index += 104
                continue
            }
            if let c = block(at: index + 52, offset: RDSCoding.offsetCPrime),
               let d = block(at: index + 78, offset: RDSCoding.offsetD) {
                parseGroup(a: a, b: b, c: c, d: d, version: 1, changes: &changes)
                index += 104
                continue
            }
            index += 1
        }
        if index > 0 { bits.removeFirst(min(index, bits.count)) }
        if bits.count > 4_096 { bits.removeFirst(bits.count - 4_096) }
        return changes
    }

    private func block(at index: Int, offset: UInt32) -> UInt16? {
        guard index >= 0, index + 26 <= bits.count else { return nil }
        var word: UInt32 = 0
        for k in 0..<26 { word = (word << 1) | UInt32(bits[index + k]) }
        guard RDSCoding.syndrome(word) == offset else { return nil }
        return UInt16((word >> 10) & 0xFFFF)
    }

    // MARK: - Groups

    private mutating func parseGroup(a: UInt16, b: UInt16, c: UInt16, d: UInt16,
                                     version: Int, changes: inout [RDSChange]) {
        station.programIdentification = Int(a)
        station.groupsDecoded += 1
        let type = Int((b >> 12) & 0xF)
        let pty = Int((b >> 5) & 0x1F)
        if lastPTY != pty {
            lastPTY = pty
            station.programTypeCode = pty
            changes.append(.programType(code: pty, name: Self.programTypeName(pty)))
        }

        switch type {
        case 0:
            let segment = Int(b & 0x3)
            setProgramService(segment: segment,
                              characters: [UInt8((d >> 8) & 0xFF), UInt8(d & 0xFF)],
                              changes: &changes)
            if version == 0 {
                setAlternativeFrequencies(UInt8((c >> 8) & 0xFF),
                                          UInt8(c & 0xFF),
                                          changes: &changes)
            }
        case 2:
            let segment = Int(b & 0xF)
            if version == 0 {
                setRadioText(base: segment * 4,
                             characters: [UInt8((c >> 8) & 0xFF), UInt8(c & 0xFF),
                                          UInt8((d >> 8) & 0xFF), UInt8(d & 0xFF)],
                             changes: &changes)
            } else {
                setRadioText(base: segment * 2,
                             characters: [UInt8((d >> 8) & 0xFF), UInt8(d & 0xFF)],
                             changes: &changes)
            }
        case 4:
            if version == 0 { setClock(b: b, c: c, d: d, changes: &changes) }
        default:
            break
        }
    }

    private mutating func setProgramService(segment: Int,
                                            characters: [UInt8],
                                            changes: inout [RDSChange]) {
        let base = segment * 2
        guard base + 1 < psCharacters.count else { return }
        psCharacters[base] = Character(UnicodeScalar(characters[0]))
        psCharacters[base + 1] = Character(UnicodeScalar(characters[1]))
        guard psCharacters.allSatisfy({ $0 != nil }) else { return }
        let text = String(psCharacters.map { $0 ?? " " }).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text != lastPS else { return }
        lastPS = text
        station.programService = text
        changes.append(.programService(text))
    }

    private mutating func setRadioText(base: Int,
                                       characters: [UInt8],
                                       changes: inout [RDSChange]) {
        var terminatedAt: Int?
        for (offset, byte) in characters.enumerated() {
            let index = base + offset
            guard index < rtCharacters.count else { break }
            if byte == 0x0D {
                terminatedAt = index
                break
            }
            rtCharacters[index] = Character(UnicodeScalar(byte))
        }
        if let end = terminatedAt {
            finishRadioText(length: end, changes: &changes)
        } else if rtCharacters.allSatisfy({ $0 != nil }) {
            finishRadioText(length: rtCharacters.count, changes: &changes)
        }
    }

    private mutating func finishRadioText(length: Int, changes: inout [RDSChange]) {
        // A terminator can arrive before every segment of the same text has
        // been received; wait for the missing segments rather than emitting a
        // string full of holes.
        guard rtCharacters.prefix(length).allSatisfy({ $0 != nil }) else { return }
        let text = String(rtCharacters.prefix(length).map { $0 ?? " " })
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text != lastRT else { return }
        lastRT = text
        station.radioText = text
        changes.append(.radioText(text))
    }

    private mutating func setAlternativeFrequencies(_ first: UInt8,
                                                    _ second: UInt8,
                                                    changes: inout [RDSChange]) {
        var frequencies = station.alternativeFrequencies
        for code in [first, second] where code >= 1 && code <= 204 {
            let hz = (87.5 + Double(code) * 0.1) * 1_000_000
            if !frequencies.contains(where: { abs($0 - hz) < 1 }) {
                frequencies.append(hz)
            }
        }
        guard frequencies.count != station.alternativeFrequencies.count else { return }
        station.alternativeFrequencies = frequencies
        changes.append(.alternativeFrequencies(frequencies))
    }

    private mutating func setClock(b: UInt16, c: UInt16, d: UInt16,
                                   changes: inout [RDSChange]) {
        let mjd = (UInt32(b & 0x3) << 15) | (UInt32(c) >> 1)
        let hour = Int(((c & 1) << 4) | ((d >> 12) & 0xF))
        let minute = Int((d >> 6) & 0x3F)
        guard hour < 24, minute < 60, mjd > 0 else { return }
        let negative = (d >> 5) & 1 == 1
        let offsetHalfHours = Int(d & 0x1F)
        let localSeconds = (Double(mjd) - 40_587) * 86_400
            + Double(hour * 3_600 + minute * 60)
        let signedOffset = (negative ? -offsetHalfHours : offsetHalfHours) * 1_800
        let utcSeconds = localSeconds - Double(signedOffset)
        let minuteKey = Int(utcSeconds / 60)
        guard minuteKey != lastClockMinute else { return }
        lastClockMinute = minuteKey
        let date = Date(timeIntervalSince1970: utcSeconds)
        station.clock = date
        changes.append(.clock(date))
    }

    // MARK: - Presentation

    public static func programTypeName(_ code: Int) -> String {
        let names = ["None", "News", "Current affairs", "Information", "Sport",
                     "Education", "Drama", "Culture", "Science", "Varied",
                     "Pop music", "Rock music", "Easy listening", "Light classics",
                     "Serious classics", "Other music", "Weather", "Finance",
                     "Children's", "Social affairs", "Religion", "Phone-in",
                     "Travel", "Leisure", "Jazz", "Country", "National music",
                     "Oldies", "Folk", "Documentary", "Alarm test", "Alarm"]
        return names.indices.contains(code) ? names[code] : "Unknown"
    }

    public static func message(for change: RDSChange,
                               station: RDSStation,
                               frequency: Double) -> DecodedMessage {
        var fields: [String: String] = [
            "PI": station.piHex,
            "PTY": station.programTypeName
        ]
        if let service = station.programService { fields["service"] = service }
        if let text = station.radioText { fields["radiotext"] = text }
        if !station.alternativeFrequencies.isEmpty {
            fields["AF"] = station.alternativeFrequencies
                .map { String(format: "%.1f", $0 / 1e6) }
                .joined(separator: ", ")
        }

        switch change {
        case .programService(let name):
            return DecodedMessage(decoder: .rds, title: name,
                                  detail: "RDS programme service", frequency: frequency,
                                  fields: fields)
        case .radioText(let text):
            return DecodedMessage(decoder: .rds, title: "RadioText", detail: text,
                                  frequency: frequency, fields: fields)
        case .programType(_, let name):
            return DecodedMessage(decoder: .rds, title: "Programme type: \(name)",
                                  detail: "PTY \(station.programTypeCode ?? 0)",
                                  frequency: frequency, fields: fields)
        case .clock(let date):
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyy-MM-dd HH:mm 'UTC'"
            fields["clock"] = formatter.string(from: date)
            return DecodedMessage(decoder: .rds, title: "RDS clock",
                                  detail: formatter.string(from: date),
                                  frequency: frequency, fields: fields)
        case .alternativeFrequencies(let frequencies):
            let text = frequencies.map { String(format: "%.1f MHz", $0 / 1e6) }
                .joined(separator: ", ")
            return DecodedMessage(decoder: .rds, title: "Alternative frequencies",
                                  detail: text, frequency: frequency, fields: fields)
        }
    }
}
