import Foundation

public struct AISPosition: Sendable, Equatable {
    public var mmsi: Int
    public var latitude: Double
    public var longitude: Double
    public var speedKnots: Double
    public var course: Double
    public var messageType: Int
    public var channel: String
}

/// Any AIS message whose payload macRF understands, reduced to the fields worth
/// showing. Position reports, static and voyage data, base stations, aids to
/// navigation and SAR aircraft all land here.
public struct AISReport: Sendable, Equatable {
    public var mmsi: Int
    public var messageType: Int
    public var channel: String
    public var name: String?
    public var callsign: String?
    public var destination: String?
    public var latitude: Double?
    public var longitude: Double?
    public var fields: [String: String]

    public init(mmsi: Int, messageType: Int, channel: String,
                name: String? = nil, callsign: String? = nil, destination: String? = nil,
                latitude: Double? = nil, longitude: Double? = nil,
                fields: [String: String] = [:]) {
        self.mmsi = mmsi
        self.messageType = messageType
        self.channel = channel
        self.name = name
        self.callsign = callsign
        self.destination = destination
        self.latitude = latitude
        self.longitude = longitude
        self.fields = fields
    }

    public var typeName: String {
        AISNMEA.typeName(messageType)
    }

    public var title: String {
        if let name, !name.isEmpty { return name }
        if let callsign, !callsign.isEmpty { return callsign }
        return "MMSI \(mmsi)"
    }
}

private struct AISBitField {
    let bits: [UInt8]

    func unsigned(_ range: Range<Int>) -> UInt32? {
        guard range.lowerBound >= 0, range.upperBound <= bits.count else { return nil }
        var value: UInt32 = 0
        for index in range { value = (value << 1) | UInt32(bits[index]) }
        return value
    }

    func signed(_ range: Range<Int>) -> Int32? {
        guard let raw = unsigned(range) else { return nil }
        let width = range.count
        let signBit = UInt32(1) << UInt32(width - 1)
        if raw & signBit != 0 {
            return Int32(raw) - Int32(1 << UInt32(width))
        }
        return Int32(raw)
    }

    /// Six-bit ASCII: values below 32 map to '@'…'_' and the rest are literal.
    func text(_ range: Range<Int>) -> String {
        var scalars = String.UnicodeScalarView()
        var index = range.lowerBound
        while index + 6 <= range.upperBound, index + 6 <= bits.count {
            var value = 0
            for offset in 0..<6 { value = (value << 1) | Int(bits[index + offset]) }
            index += 6
            let code = value < 32 ? value + 64 : value
            if let scalar = UnicodeScalar(UInt32(code)) {
                scalars.append(scalar)
            }
        }
        return String(scalars)
            .replacingOccurrences(of: "@", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

/// Decodes AIS AIVDM sentences. The physical layer (GMSK at 9600 baud) is
/// provided by an external receiver such as AIS-catcher; the payload format is
/// decoded here so contacts can be plotted without third-party libraries.
public enum AISNMEA {
    public static func decode(_ sentence: String) -> AISPosition? {
        guard let parsed = sentenceParts(sentence) else { return nil }
        guard var bits = payloadBits(parsed.payload) else { return nil }
        if parsed.fill > 0 && parsed.fill < bits.count { bits.removeLast(parsed.fill) }
        let field = AISBitField(bits: bits)

        let type = Int(field.unsigned(0..<6) ?? 0)
        let mmsi = Int(field.unsigned(8..<38) ?? 0)

        var latRange: Range<Int>
        var lonRange: Range<Int>
        var sogRange: Range<Int>
        var cogRange: Range<Int>
        switch type {
        case 1, 2, 3:
            lonRange = 61..<89
            latRange = 89..<116
            sogRange = 50..<60
            cogRange = 116..<128
        case 18, 19:
            sogRange = 46..<56
            lonRange = 57..<85
            latRange = 85..<112
            cogRange = 112..<124
        default:
            return nil
        }
        let required = max(latRange.upperBound, lonRange.upperBound,
                           sogRange.upperBound, cogRange.upperBound)
        guard bits.count >= required else { return nil }

        let latitude = Double(field.signed(latRange) ?? 0) / 600_000.0
        let longitude = Double(field.signed(lonRange) ?? 0) / 600_000.0
        guard abs(latitude) <= 90, abs(longitude) <= 180,
              !(latitude == 91 && longitude == 181) else { return nil }

        return AISPosition(mmsi: mmsi,
                           latitude: latitude,
                           longitude: longitude,
                           speedKnots: Double(field.unsigned(sogRange) ?? 0) / 10.0,
                           course: Double(field.unsigned(cogRange) ?? 0) / 10.0,
                           messageType: type,
                           channel: parsed.channel)
    }

    /// Decodes a complete (possibly reassembled) payload. Types macRF does not
    /// understand return nil rather than a half-filled report.
    public static func report(payload: String,
                              fill: Int = 0,
                              channel: String = "") -> AISReport? {
        guard var bits = payloadBits(payload) else { return nil }
        if fill > 0 && fill < bits.count { bits.removeLast(fill) }
        let field = AISBitField(bits: bits)
        guard let typeValue = field.unsigned(0..<6),
              let mmsiValue = field.unsigned(8..<38) else { return nil }
        let type = Int(typeValue)
        let mmsi = Int(mmsiValue)
        var report = AISReport(mmsi: mmsi, messageType: type, channel: channel)

        func coordinate(_ latitudeRange: Range<Int>, _ longitudeRange: Range<Int>) -> Bool {
            guard let lat = field.signed(latitudeRange),
                  let lon = field.signed(longitudeRange) else { return false }
            let latitude = Double(lat) / 600_000.0
            let longitude = Double(lon) / 600_000.0
            guard abs(latitude) <= 90, abs(longitude) <= 180,
                  !(latitude == 91 && longitude == 181) else { return false }
            report.latitude = latitude
            report.longitude = longitude
            report.fields["latitude"] = String(format: "%.5f", latitude)
            report.fields["longitude"] = String(format: "%.5f", longitude)
            return true
        }

        switch type {
        case 1, 2, 3:
            if let status = field.unsigned(38..<42) {
                report.fields["status"] = navigationStatus(Int(status))
            }
            if let speed = field.unsigned(50..<60) {
                report.fields["speed"] = String(format: "%.1f kt", Double(speed) / 10)
            }
            if let course = field.unsigned(116..<128) {
                report.fields["course"] = String(format: "%.1f°", Double(course) / 10)
            }
            if let heading = field.unsigned(128..<137), heading < 511 {
                report.fields["heading"] = "\(heading)°"
            }
            guard coordinate(89..<116, 61..<89) else { return nil }
        case 4:
            if let year = field.unsigned(38..<52), year > 0 {
                report.fields["date"] = String(format: "%04d-%02d-%02d",
                                               year,
                                               field.unsigned(52..<56) ?? 0,
                                               field.unsigned(56..<61) ?? 0)
            }
            if let hour = field.unsigned(61..<66), let minute = field.unsigned(66..<72),
               hour < 24, minute < 60 {
                report.fields["time"] = String(format: "%02d:%02d UTC", hour, minute)
            }
            guard coordinate(107..<134, 79..<107) else { return nil }
        case 5:
            if let imo = field.unsigned(40..<70) { report.fields["IMO"] = "\(imo)" }
            let callsign = field.text(70..<112)
            if !callsign.isEmpty { report.callsign = callsign; report.fields["callsign"] = callsign }
            let name = field.text(112..<232)
            if !name.isEmpty { report.name = name; report.fields["name"] = name }
            if let shipType = field.unsigned(232..<240) {
                report.fields["ship type"] = shipTypeName(Int(shipType))
            }
            if let draught = field.unsigned(294..<302) {
                report.fields["draught"] = String(format: "%.1f m", Double(draught) / 10)
            }
            if let etaMonth = field.unsigned(274..<278),
               let etaDay = field.unsigned(278..<283),
               let etaHour = field.unsigned(283..<288),
               let etaMinute = field.unsigned(288..<294) {
                report.fields["ETA"] = String(format: "%02d-%02d %02d:%02d",
                                              etaMonth, etaDay, etaHour, etaMinute)
            }
            let destination = field.text(302..<422)
            if !destination.isEmpty {
                report.destination = destination
                report.fields["destination"] = destination
            }
        case 9:
            if let altitude = field.unsigned(38..<50), altitude < 4_095 {
                report.fields["altitude"] = "\(altitude) ft"
            }
            if let speed = field.unsigned(50..<60) {
                report.fields["speed"] = String(format: "%.0f kt", Double(speed))
            }
            if let course = field.unsigned(116..<128) {
                report.fields["course"] = String(format: "%.1f°", Double(course) / 10)
            }
            guard coordinate(89..<116, 61..<89) else { return nil }
        case 18:
            if let speed = field.unsigned(46..<56) {
                report.fields["speed"] = String(format: "%.1f kt", Double(speed) / 10)
            }
            if let course = field.unsigned(112..<124) {
                report.fields["course"] = String(format: "%.1f°", Double(course) / 10)
            }
            guard coordinate(85..<112, 57..<85) else { return nil }
        case 19:
            let name = field.text(143..<263)
            if !name.isEmpty { report.name = name; report.fields["name"] = name }
            if let speed = field.unsigned(46..<56) {
                report.fields["speed"] = String(format: "%.1f kt", Double(speed) / 10)
            }
            if let course = field.unsigned(112..<124) {
                report.fields["course"] = String(format: "%.1f°", Double(course) / 10)
            }
            guard coordinate(85..<112, 57..<85) else { return nil }
        case 21:
            if let aidType = field.unsigned(38..<43) {
                report.fields["aid type"] = aidTypeName(Int(aidType))
            }
            let name = field.text(43..<163)
            if !name.isEmpty { report.name = name; report.fields["name"] = name }
            guard coordinate(192..<219, 164..<192) else { return nil }
        case 24:
            guard let part = field.unsigned(38..<40) else { return nil }
            if part == 0 {
                let name = field.text(40..<160)
                if !name.isEmpty { report.name = name; report.fields["name"] = name }
            } else {
                if let shipType = field.unsigned(40..<48) {
                    report.fields["ship type"] = shipTypeName(Int(shipType))
                }
                let callsign = field.text(90..<132)
                if !callsign.isEmpty {
                    report.callsign = callsign
                    report.fields["callsign"] = callsign
                }
                let vendor = field.text(48..<90)
                if !vendor.isEmpty { report.fields["vendor"] = vendor }
            }
        case 27:
            guard let lon = field.signed(44..<62), let lat = field.signed(62..<79) else { return nil }
            let latitude = Double(lat) / 600.0
            let longitude = Double(lon) / 600.0
            guard abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
            report.latitude = latitude
            report.longitude = longitude
            report.fields["latitude"] = String(format: "%.5f", latitude)
            report.fields["longitude"] = String(format: "%.5f", longitude)
            if let speed = field.unsigned(79..<85) {
                report.fields["speed"] = "\(speed) kt"
            }
        default:
            return nil
        }
        return report
    }

    public static func message(from position: AISPosition, frequency: Double) -> DecodedMessage {
        var fields: [String: String] = [
            "MMSI": String(position.mmsi),
            "class": position.messageType == 18 || position.messageType == 19 ? "B" : "A",
            "channel": position.channel
        ]
        fields["speed"] = String(format: "%.1f kt", position.speedKnots)
        fields["course"] = String(format: "%.1f°", position.course)
        fields["latitude"] = String(format: "%.5f", position.latitude)
        fields["longitude"] = String(format: "%.5f", position.longitude)
        return DecodedMessage(decoder: .ais,
                              title: "MMSI \(position.mmsi)",
                              detail: String(format: "%.1f kt · %.0f°", position.speedKnots, position.course),
                              frequency: frequency,
                              fields: fields,
                              position: GeoPoint(latitude: position.latitude,
                                                 longitude: position.longitude))
    }

    public static func message(from report: AISReport, frequency: Double) -> DecodedMessage {
        var fields = report.fields
        fields["MMSI"] = "\(report.mmsi)"
        fields["type"] = "\(report.messageType) · \(report.typeName)"
        if !report.channel.isEmpty { fields["channel"] = report.channel }
        var detail = report.typeName
        if let latitude = report.latitude, let longitude = report.longitude {
            detail = String(format: "%.4f, %.4f", latitude, longitude)
        } else if let destination = report.destination, !destination.isEmpty {
            detail = destination
        }
        let point: GeoPoint? = {
            guard let latitude = report.latitude, let longitude = report.longitude else { return nil }
            return GeoPoint(latitude: latitude, longitude: longitude)
        }()
        return DecodedMessage(decoder: .ais,
                              title: report.title,
                              detail: detail,
                              frequency: frequency,
                              fields: fields,
                              position: point)
    }

    // MARK: - Helpers

    struct ParsedSentence {
        var total: Int
        var number: Int
        var sequence: String
        var channel: String
        var payload: String
        var fill: Int
    }

    static func sentenceParts(_ line: String) -> ParsedSentence? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("!AIVDM") || trimmed.hasPrefix("!AIVDO") else { return nil }
        let parts = trimmed.components(separatedBy: ",")
        guard parts.count >= 7 else { return nil }
        guard let total = Int(parts[1]), let number = Int(parts[2]),
              total >= 1, number >= 1, number <= total else { return nil }
        var fillText = parts[6]
        if let star = fillText.firstIndex(of: "*") {
            fillText = String(fillText[fillText.startIndex..<star])
        }
        return ParsedSentence(total: total,
                              number: number,
                              sequence: parts[3],
                              channel: parts[4],
                              payload: parts[5],
                              fill: Int(fillText) ?? 0)
    }

    static func payloadBits(_ payload: String) -> [UInt8]? {
        guard !payload.isEmpty else { return nil }
        var bits: [UInt8] = []
        bits.reserveCapacity(payload.count * 6)
        for byte in payload.utf8 {
            var value = Int(byte) - 48
            if value > 40 { value -= 8 }
            guard value >= 0 && value < 64 else { return nil }
            for k in stride(from: 5, through: 0, by: -1) {
                bits.append(UInt8((value >> k) & 1))
            }
        }
        return bits
    }

    public static func typeName(_ type: Int) -> String {
        let names: [Int: String] = [
            1: "Position report (class A)",
            2: "Position report (class A)",
            3: "Position report (class A)",
            4: "Base station report",
            5: "Static and voyage data",
            9: "SAR aircraft position",
            18: "Position report (class B)",
            19: "Extended class B position",
            21: "Aid to navigation",
            24: "Static data report",
            27: "Long-range position report"
        ]
        return names[type] ?? "AIS type \(type)"
    }

    static func navigationStatus(_ code: Int) -> String {
        let names = ["Under way using engine", "At anchor", "Not under command",
                     "Restricted manoeuvrability", "Constrained by draught",
                     "Moored", "Aground", "Engaged in fishing",
                     "Under way sailing", "Reserved", "Reserved", "Towing astern",
                     "Pushing ahead", "Reserved", "AIS-SART", "Undefined"]
        return names.indices.contains(code) ? names[code] : "Undefined"
    }

    static func shipTypeName(_ code: Int) -> String {
        switch code {
        case 30: return "Fishing"
        case 31, 32: return "Towing"
        case 33: return "Dredging"
        case 34: return "Diving operations"
        case 35: return "Military operations"
        case 36: return "Sailing"
        case 37: return "Pleasure craft"
        case 40...49: return "High-speed craft"
        case 50: return "Pilot vessel"
        case 51: return "Search and rescue"
        case 52: return "Tug"
        case 53: return "Port tender"
        case 55: return "Law enforcement"
        case 58: return "Medical transport"
        case 60...69: return "Passenger"
        case 70...79: return "Cargo"
        case 80...89: return "Tanker"
        case 90...99: return "Other"
        default: return "Type \(code)"
        }
    }

    static func aidTypeName(_ code: Int) -> String {
        let names = ["Default", "Reference point", "RACON", "Fixed structure",
                     "Spare", "Light without sectors", "Light with sectors",
                     "Leading light front", "Leading light rear", "Beacon cardinal N",
                     "Beacon cardinal E", "Beacon cardinal S", "Beacon cardinal W",
                     "Beacon port hand", "Beacon starboard hand",
                     "Beacon preferred channel port", "Beacon preferred channel starboard",
                     "Beacon isolated danger", "Beacon safe water",
                     "Beacon special mark", "Cardinal mark N", "Cardinal mark E",
                     "Cardinal mark S", "Cardinal mark W", "Port hand mark",
                     "Starboard hand mark", "Preferred channel port",
                     "Preferred channel starboard", "Isolated danger", "Safe water",
                     "Special mark", "Light vessel"]
        return names.indices.contains(code) ? names[code] : "Aid \(code)"
    }
}

/// Reassembles multi-sentence AIVDM payloads (static and voyage data spans two
/// fragments) and turns each complete message into a feed item. One instance
/// per helper process, because fragments arrive across separate lines.
public final class AISSentenceParser {
    private var pending: [String: [Int: String]] = [:]
    private var totals: [String: Int] = [:]
    private var fills: [String: Int] = [:]

    public init() {}

    public func message(fromLine line: String, frequency: Double) -> DecodedMessage? {
        guard let sentence = AISNMEA.sentenceParts(line) else { return nil }
        let payload: String
        let fill: Int
        if sentence.total <= 1 {
            payload = sentence.payload
            fill = sentence.fill
        } else {
            let key = "\(sentence.channel)-\(sentence.sequence)-\(sentence.total)"
            pending[key, default: [:]][sentence.number] = sentence.payload
            totals[key] = sentence.total
            if sentence.number == sentence.total { fills[key] = sentence.fill }
            guard let parts = pending[key], parts.count == sentence.total,
                  let total = totals[key], let lastFill = fills[key] else {
                if pending.count > 32 { pending.removeAll(); totals.removeAll(); fills.removeAll() }
                return nil
            }
            var joined = ""
            for index in 1...total {
                guard let part = parts[index] else { return nil }
                joined += part
            }
            pending[key] = nil
            totals[key] = nil
            fills[key] = nil
            payload = joined
            fill = lastFill
        }
        guard let report = AISNMEA.report(payload: payload, fill: fill, channel: sentence.channel) else {
            return nil
        }
        return AISNMEA.message(from: report, frequency: frequency)
    }
}
