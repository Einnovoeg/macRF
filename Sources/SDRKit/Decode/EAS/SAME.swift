import Foundation

/// One SAME (Specific Area Message Encoding) header, the digital burst NOAA
/// Weather Radio and EAS stations transmit before a voice announcement.
public struct SAMEMessage: Sendable, Equatable {
    public var originator: String        // WXR, EAS, CIV, PEP
    public var eventCode: String         // RWT, TOR, SVR…
    public var eventName: String
    public var locations: [String]       // PSSCCC county codes
    public var purgeHours: Int?
    public var purgeMinutes: Int?
    public var julianDay: Int?
    public var issuedHour: Int?
    public var issuedMinute: Int?
    public var callsign: String
    public var raw: String

    public init(originator: String, eventCode: String, eventName: String,
                locations: [String], purgeHours: Int?, purgeMinutes: Int?,
                julianDay: Int?, issuedHour: Int?, issuedMinute: Int?,
                callsign: String, raw: String) {
        self.originator = originator
        self.eventCode = eventCode
        self.eventName = eventName
        self.locations = locations
        self.purgeHours = purgeHours
        self.purgeMinutes = purgeMinutes
        self.julianDay = julianDay
        self.issuedHour = issuedHour
        self.issuedMinute = issuedMinute
        self.callsign = callsign
        self.raw = raw
    }
}

/// Decodes the SAME AFSK burst: 520.83 bit/s, mark 2083.3 Hz, space
/// 1562.5 Hz, asynchronous bytes (one start bit, eight data bits LSB first,
/// one stop bit). Each header is sent three times; identical repeats are
/// suppressed.
public struct SAMEDecoder {
    public static let bitRate: Double = 520.8333
    static let markHz: Double = 2_083.3
    static let spaceHz: Double = 1_562.5
    static let thresholdHz: Double = (markHz + spaceHz) / 2

    private var configuredRate: Double = 0
    private var discriminator: FrequencyDiscriminator?
    private var quarterTarget: Double = 0
    private var accumulator: Double = 0
    private var quarterSum: Double = 0
    private var quarters: [UInt8] = []
    private var textBuffer = ""
    private var lastHeader: String?

    public init() {}

    public mutating func reset() {
        let rate = configuredRate
        self = SAMEDecoder()
        if rate > 0 { configure(rate: rate) }
    }

    private mutating func configure(rate: Double) {
        configuredRate = rate
        discriminator = FrequencyDiscriminator(taps: 95)
        quarterTarget = rate / Self.bitRate / 4
        accumulator = 0
        quarterSum = 0
        quarters.removeAll()
        textBuffer.removeAll()
        lastHeader = nil
    }

    public mutating func process(audio: [Float], sampleRate: Double) -> [SAMEMessage] {
        guard sampleRate > 8_000, !audio.isEmpty else { return [] }
        if abs(sampleRate - configuredRate) > 1 { configure(rate: sampleRate) }
        guard var disc = discriminator else { return [] }
        let frequency = disc.process(audio, sampleRate: sampleRate)
        discriminator = disc

        for value in frequency {
            accumulator += 1
            quarterSum += Double(value)
            if accumulator >= quarterTarget {
                let average = quarterSum / accumulator
                quarters.append(average > Self.thresholdHz ? 1 : 0)
                accumulator -= quarterTarget
                quarterSum = 0
            }
        }

        decodeBytes()
        return extractMessages()
    }

    /// UART framing on the quarter-bit stream: a start bit is a mark→space
    /// edge, data bits are sampled at their centres, and the stop bit must be
    /// a mark. Rejecting the stop bit keeps noise from filling the text.
    private mutating func decodeBytes() {
        var index = 1
        while index + 40 <= quarters.count {
            if quarters[index] == 0 && quarters[index - 1] == 1 {
                var byte: UInt8 = 0
                for k in 0..<8 where quarters[index + 6 + 4 * k] == 1 {
                    byte |= UInt8(1 << k)
                }
                if quarters[index + 38] == 1 {
                    append(byte)
                    index += 40
                    continue
                }
            }
            index += 1
        }
        if index > 1 { quarters.removeFirst(index - 1) }
        if quarters.count > 8_192 { quarters.removeFirst(quarters.count - 8_192) }
    }

    private mutating func append(_ byte: UInt8) {
        if byte >= 0x20 && byte <= 0x7E {
            textBuffer.append(Character(UnicodeScalar(byte)))
        } else {
            textBuffer.append("?")
        }
        if textBuffer.count > 512 {
            textBuffer.removeFirst(textBuffer.count - 512)
        }
    }

    private static let headerPattern =
        "ZCZC-[A-Z]{3}-[A-Z]{3}-[0-9]{6}(?:-[0-9]{6})*\\+[0-9]{4}-[0-9]{7}-[A-Z0-9/ -]{8}-"
    private static let headerRegex = try? NSRegularExpression(pattern: headerPattern)

    private mutating func extractMessages() -> [SAMEMessage] {
        guard let regex = Self.headerRegex, !textBuffer.isEmpty else { return [] }
        let full = NSRange(textBuffer.startIndex..<textBuffer.endIndex, in: textBuffer)
        var found: [SAMEMessage] = []
        for match in regex.matches(in: textBuffer, options: [], range: full) {
            guard let range = Range(match.range, in: textBuffer) else { continue }
            let header = String(textBuffer[range])
            guard header != lastHeader else { continue }
            guard let message = Self.parse(header) else { continue }
            lastHeader = header
            found.append(message)
        }
        return found
    }

    /// `ZCZC-ORG-EEE-PSSCCC-…-PSSCCC+TTTT-JJJHHMM-LLLLLLLL-`
    public static func parse(_ header: String) -> SAMEMessage? {
        var parts = header.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        while parts.last?.isEmpty == true { parts.removeLast() }
        guard parts.count >= 6, parts[0] == "ZCZC" else { return nil }
        let originator = parts[1]
        let eventCode = parts[2]

        var locations: [String] = []
        var purge = ""
        var index = 3
        while index < parts.count {
            let part = parts[index]
            if part.contains("+") {
                let split = part.split(separator: "+")
                if let location = split.first, !location.isEmpty {
                    locations.append(String(location))
                }
                if split.count > 1 { purge = String(split[1]) }
                index += 1
                break
            }
            locations.append(part)
            index += 1
        }
        guard index + 1 < parts.count else { return nil }

        let issued = parts[index]
        let callsign = parts[index + 1].trimmingCharacters(in: .whitespaces)
        guard issued.count == 7, issued.allSatisfy({ $0.isNumber }) else { return nil }

        return SAMEMessage(originator: originator,
                           eventCode: eventCode,
                           eventName: eventName(for: eventCode),
                           locations: locations,
                           purgeHours: purge.count == 4 ? Int(purge.prefix(2)) : nil,
                           purgeMinutes: purge.count == 4 ? Int(purge.suffix(2)) : nil,
                           julianDay: Int(issued.prefix(3)),
                           issuedHour: Int(issued.dropFirst(3).prefix(2)),
                           issuedMinute: Int(issued.suffix(2)),
                           callsign: callsign,
                           raw: header)
    }

    public static func eventName(for code: String) -> String {
        let names: [String: String] = [
            "EAN": "Emergency Action Notification",
            "EAT": "Emergency Action Termination",
            "NIC": "National Information Center",
            "NPT": "National Periodic Test",
            "RMT": "Required Monthly Test",
            "RWT": "Required Weekly Test",
            "ADR": "Administrative Message",
            "TOR": "Tornado Warning",
            "TOE": "Tornado Emergency",
            "SVR": "Severe Thunderstorm Warning",
            "SVA": "Severe Thunderstorm Watch",
            "FFW": "Flash Flood Warning",
            "FFS": "Flash Flood Statement",
            "FFA": "Flash Flood Watch",
            "FLW": "Flood Warning",
            "FLS": "Flood Statement",
            "FLA": "Flood Watch",
            "WSW": "Winter Storm Warning",
            "WSA": "Winter Storm Watch",
            "BZW": "Blizzard Warning",
            "BLZ": "Blizzard Warning",
            "HWW": "High Wind Warning",
            "HWA": "High Wind Watch",
            "HUW": "Hurricane Warning",
            "HUA": "Hurricane Watch",
            "TRW": "Tropical Storm Warning",
            "TSA": "Tsunami Watch",
            "TSW": "Tsunami Warning",
            "EQW": "Earthquake Warning",
            "FRW": "Fire Warning",
            "FZW": "Freeze Warning",
            "HMW": "Hazardous Materials Warning",
            "LEW": "Law Enforcement Warning",
            "SMW": "Special Marine Warning",
            "SPW": "Shelter in Place Warning",
            "VOW": "Volcano Warning",
            "CAE": "Child Abduction Emergency",
            "CDW": "Civil Danger Warning",
            "DSW": "Dust Storm Warning",
            "SSW": "Storm Surge Warning",
            "SSA": "Storm Surge Watch",
            "SQW": "Snow Squall Warning",
            "EWW": "Extreme Wind Warning"
        ]
        return names[code] ?? "Event \(code)"
    }

    public static func message(for item: SAMEMessage, frequency: Double) -> DecodedMessage {
        var fields: [String: String] = [
            "originator": item.originator,
            "event": item.eventCode,
            "callsign": item.callsign
        ]
        if !item.locations.isEmpty {
            fields["locations"] = item.locations.joined(separator: " ")
        }
        if let hours = item.purgeHours, let minutes = item.purgeMinutes {
            fields["purge"] = String(format: "%02d:%02d", hours, minutes)
        }
        if let day = item.julianDay, let hour = item.issuedHour, let minute = item.issuedMinute {
            fields["issued"] = String(format: "day %03d %02d:%02d UTC", day, hour, minute)
        }
        return DecodedMessage(decoder: .eas,
                              title: item.eventName,
                              detail: "\(item.originator) · \(item.callsign)",
                              frequency: frequency,
                              fields: fields)
    }
}
