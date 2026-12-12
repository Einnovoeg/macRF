import Foundation

// MARK: - Rule kinds

/// The small set of things macRF can watch for.
///
/// Each kind is fed by a decoder that already runs: ADS-B tracks, SAME/EAS
/// headers, POCSAG pages and the rtl_433 device table. A rule never invents an
/// event: if the decoder produced nothing, the rule has nothing to match.
public enum AlertRuleKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case aircraft
    case eas
    case pager
    case ism

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .aircraft: return "Aircraft"
        case .eas: return "EAS / SAME alert"
        case .pager: return "Pager keyword"
        case .ism: return "New ISM device"
        }
    }

    public var symbolName: String {
        switch self {
        case .aircraft: return "airplane"
        case .eas: return "exclamationmark.triangle"
        case .pager: return "pager"
        case .ism: return "sensor"
        }
    }

    public var matchLabel: String {
        switch self {
        case .aircraft: return "ICAO or callsign"
        case .eas: return "County or event code"
        case .pager: return "Keyword"
        case .ism: return "Model contains"
        }
    }

    public var matchHint: String {
        switch self {
        case .aircraft:
            return "Hex ICAO such as 406B90, or a callsign such as BAW123. Separate several with commas."
        case .eas:
            return "County code such as 048453, or an event code such as TOR. Leave empty to alert on every header you hear."
        case .pager:
            return "Word or phrase that must appear in the page. Separate several with commas; any one matches."
        case .ism:
            return "Part of the rtl_433 model name, such as Acurite or Nexus. Leave empty to alert on any device not seen in the last 24 hours."
        }
    }

    /// Aircraft and pager rules need a term: with an empty match they would fire
    /// on every packet instead of on something the operator asked about.
    public var needsMatch: Bool {
        switch self {
        case .aircraft, .pager: return true
        case .eas, .ism: return false
        }
    }

    /// How long the same match stays quiet after it fires. This stops a rule
    /// from filling the log with one aircraft's position updates, one page
    /// repeated by the transmitter, or a SAME header sent three times.
    public var quietPeriod: TimeInterval {
        switch self {
        case .aircraft: return 600
        case .eas: return 1_800
        case .pager: return 300
        case .ism: return 86_400
        }
    }
}

// MARK: - A rule

/// One thing to watch for. The meaning of `match` depends on `kind`, so the
/// same small struct covers all four rule types without optional fields that
/// belong to another type.
public struct AlertRule: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var kind: AlertRuleKind
    /// Comma-separated terms interpreted by `kind`.
    public var match: String
    public var isEnabled: Bool
    /// Also show a macOS notification. The in-app log is written either way, so
    /// a missing permission never hides an alert.
    public var notify: Bool

    public init(id: UUID = UUID(),
                kind: AlertRuleKind,
                match: String = "",
                isEnabled: Bool = true,
                notify: Bool = true) {
        self.id = id
        self.kind = kind
        self.match = match
        self.isEnabled = isEnabled
        self.notify = notify
    }

    public var terms: [String] {
        match.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public var isUsable: Bool {
        !kind.needsMatch || !terms.isEmpty
    }

    /// A label derived from the kind and terms, so the list reads correctly even
    /// when several rules share a kind.
    public var summary: String {
        let base = kind.title
        guard !terms.isEmpty else { return "\(base) · any" }
        return "\(base) · \(terms.joined(separator: ", "))"
    }
}

// MARK: - A fired alert

/// One rule that matched something. The event carries the text that was on the
/// air and the rule that asked for it; it does not carry a conclusion the
/// decoder did not produce.
public struct AlertEvent: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let ruleID: UUID
    public let ruleName: String
    public let kind: AlertRuleKind
    public let timestamp: Date
    public let title: String
    public let detail: String
    public let frequency: Double?
    public let source: String?

    public init(id: UUID = UUID(),
                ruleID: UUID,
                ruleName: String,
                kind: AlertRuleKind,
                timestamp: Date = Date(),
                title: String,
                detail: String,
                frequency: Double? = nil,
                source: String? = nil) {
        self.id = id
        self.ruleID = ruleID
        self.ruleName = ruleName
        self.kind = kind
        self.timestamp = timestamp
        self.title = title
        self.detail = detail
        self.frequency = frequency
        self.source = source
    }
}

// MARK: - Persisted state

/// Rules and the recent alert log, stored together as one blob.
public struct AlertSettings: Codable, Sendable, Equatable {
    public var rules: [AlertRule]
    public var events: [AlertEvent]
    public var notificationsRequested: Bool

    public init(rules: [AlertRule] = [],
                events: [AlertEvent] = [],
                notificationsRequested: Bool = false) {
        self.rules = rules
        self.events = events
        self.notificationsRequested = notificationsRequested
    }

    public static func decoded(from data: Data) -> AlertSettings {
        (try? JSONDecoder().decode(AlertSettings.self, from: data)) ?? AlertSettings()
    }

    public func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }
}

// MARK: - The engine

/// Evaluates the rules against what the decoders produced.
///
/// The engine is a value type with no I/O, so a test can drive it with hand-made
/// messages and no radio. It remembers the last time each rule fired for each
/// match, which is what makes "tell me when this aircraft appears" mean once,
/// not once per position update.
public struct AlertEngine: Sendable {
    public private(set) var rules: [AlertRule]

    /// Last fire time per rule and match key.
    private var fired: [UUID: [String: Date]] = [:]

    /// Upper bound per rule. A 24-hour "new device" rule on a busy band can
    /// otherwise remember thousands of keys.
    static let maxKeysPerRule = 200

    public init(rules: [AlertRule] = []) {
        self.rules = rules
    }

    /// Replaces the rules and forgets memory that no longer applies.
    ///
    /// Memory is kept only for a rule that still exists with the same kind and
    /// the same match text. A deleted rule leaves nothing behind, and an edited
    /// rule starts clean instead of staying quiet on the old match.
    public mutating func setRules(_ newRules: [AlertRule]) {
        var previous: [UUID: AlertRule] = [:]
        for rule in rules { previous[rule.id] = rule }
        var kept: [UUID: [String: Date]] = [:]
        for (id, memory) in fired {
            guard let old = previous[id],
                  let new = newRules.first(where: { $0.id == id }),
                  old.kind == new.kind,
                  old.match == new.match else { continue }
            kept[id] = memory
        }
        fired = kept
        rules = newRules
    }

    // MARK: Entry points

    /// Feeds newly decoded messages. Only EAS and pager rules read messages;
    /// the other two kinds are fed by their own entry points below.
    public mutating func evaluate(messages: [DecodedMessage],
                                  source: String?,
                                  now: Date = Date()) -> [AlertEvent] {
        guard !messages.isEmpty else { return [] }
        var out: [AlertEvent] = []
        for message in messages {
            for rule in rules where rule.isEnabled && rule.isUsable {
                switch rule.kind {
                case .eas:
                    guard message.decoder == .eas, matchesEAS(rule, message) else { continue }
                    let locations = message.fields["locations"] ?? ""
                    let key = "\(message.fields["event"] ?? message.title)|\(locations)"
                    if let event = fire(rule,
                                        key: key,
                                        now: now,
                                        title: message.title,
                                        detail: locationDetail(message),
                                        frequency: message.frequency,
                                        source: message.source ?? source) {
                        out.append(event)
                    }
                case .pager:
                    guard message.decoder == .pocsag else { continue }
                    let text = message.detail + " " + message.fields.values.joined(separator: " ")
                    guard matchesAny(rule.terms, in: text) else { continue }
                    let key = String(text.prefix(80)).lowercased()
                    if let event = fire(rule,
                                        key: key,
                                        now: now,
                                        title: message.title,
                                        detail: message.detail,
                                        frequency: message.frequency,
                                        source: message.source ?? source) {
                        out.append(event)
                    }
                case .aircraft, .ism:
                    continue
                }
            }
        }
        return out
    }

    /// Feeds the current aircraft snapshot. A track is remembered by its ICAO
    /// address, so one rule fires once per aircraft per quiet period.
    public mutating func evaluate(aircraft: [AircraftTrack],
                                  now: Date = Date()) -> [AlertEvent] {
        guard !aircraft.isEmpty else { return [] }
        var out: [AlertEvent] = []
        for track in aircraft {
            for rule in rules where rule.isEnabled && rule.isUsable && rule.kind == .aircraft {
                guard matchesAircraft(rule, track) else { continue }
                // ADS-B is the only source of these tracks, and the track does
                // not carry the frequency it arrived on, so none is claimed.
                if let event = fire(rule,
                                    key: track.icao,
                                    now: now,
                                    title: track.displayName,
                                    detail: aircraftDetail(track),
                                    frequency: nil,
                                    source: track.source) {
                    out.append(event)
                }
            }
        }
        return out
    }

    /// Feeds one decoded ISM device. A device is remembered by the identity
    /// rtl_433 printed, so "new device" means new.
    public mutating func evaluate(ism device: ISMDevice,
                                  now: Date = Date()) -> [AlertEvent] {
        var out: [AlertEvent] = []
        for rule in rules where rule.isEnabled && rule.isUsable && rule.kind == .ism {
            if !rule.terms.isEmpty, !matchesAny(rule.terms, in: device.model) { continue }
            if let event = fire(rule,
                                key: device.id,
                                now: now,
                                title: device.model,
                                detail: ismDetail(device),
                                frequency: device.frequency,
                                source: nil) {
                out.append(event)
            }
        }
        return out
    }

    // MARK: Firing

    private mutating func fire(_ rule: AlertRule,
                               key: String,
                               now: Date,
                               title: String,
                               detail: String,
                               frequency: Double?,
                               source: String?) -> AlertEvent? {
        if let last = fired[rule.id]?[key],
           now.timeIntervalSince(last) < rule.kind.quietPeriod {
            return nil
        }
        var memory = fired[rule.id] ?? [:]
        memory[key] = now
        if memory.count > Self.maxKeysPerRule {
            // Oldest first, so a busy rule keeps recent matches and drops the
            // ones that are long past their quiet period anyway.
            let excess = memory.count - Self.maxKeysPerRule
            for entry in memory.sorted(by: { $0.value < $1.value }).prefix(excess) {
                memory.removeValue(forKey: entry.key)
            }
        }
        fired[rule.id] = memory
        return AlertEvent(ruleID: rule.id,
                          ruleName: rule.summary,
                          kind: rule.kind,
                          timestamp: now,
                          title: title,
                          detail: detail,
                          frequency: frequency,
                          source: source)
    }

    // MARK: Matching

    private func matchesAny(_ terms: [String], in text: String) -> Bool {
        guard !terms.isEmpty else { return false }
        let haystack = text.lowercased()
        return terms.contains { haystack.contains($0.lowercased()) }
    }

    /// A term matches the ICAO address exactly, or appears in the callsign. A
    /// short callsign fragment is allowed, because the operator often knows only
    /// part of it.
    private func matchesAircraft(_ rule: AlertRule, _ track: AircraftTrack) -> Bool {
        let address = track.icao.uppercased()
        let callsign = track.callsign.uppercased()
        return rule.terms.contains { term in
            let needle = term.uppercased()
            if address == needle { return true }
            return !callsign.isEmpty && callsign.contains(needle)
        }
    }

    /// A term of letters is an event code and must equal the header's code. Any
    /// other term is a county code and matches the start of a PSSCCC location,
    /// so "048" matches every county in that part of Texas and "048453" matches
    /// one county.
    private func matchesEAS(_ rule: AlertRule, _ message: DecodedMessage) -> Bool {
        guard !rule.terms.isEmpty else { return true }
        let event = (message.fields["event"] ?? "").uppercased()
        let locations = (message.fields["locations"] ?? "")
            .uppercased()
            .split(separator: " ")
            .map(String.init)
        return rule.terms.contains { term in
            let needle = term.uppercased()
            if needle.allSatisfy({ $0.isLetter }) {
                return event == needle
            }
            return locations.contains { $0.hasPrefix(needle) }
        }
    }

    // MARK: Event text

    /// The SAME header carries its counties as a code string; the log shows them
    /// with the event code so the row is readable without the feed.
    private func locationDetail(_ message: DecodedMessage) -> String {
        var parts = [message.detail]
        if let event = message.fields["event"], !event.isEmpty {
            parts.append("code \(event)")
        }
        if let locations = message.fields["locations"], !locations.isEmpty {
            parts.append("counties \(locations)")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Only the values the track actually has are printed: an aircraft with no
    /// position does not get a distance.
    private func aircraftDetail(_ track: AircraftTrack) -> String {
        var parts = ["ICAO \(track.icao)"]
        if !track.callsign.isEmpty { parts.append(track.callsign) }
        if let altitude = track.altitudeFeet {
            parts.append("\(altitude) ft")
        }
        if let speed = track.groundSpeedKt {
            parts.append(String(format: "%.0f kt", speed))
        }
        if let distance = track.distanceNM {
            parts.append(String(format: "%.1f NM", distance))
        }
        if let bearing = track.bearingDeg {
            parts.append(String(format: "%.0f°", bearing))
        }
        return parts.joined(separator: " · ")
    }

    private func ismDetail(_ device: ISMDevice) -> String {
        var parts = [device.model]
        if !device.deviceID.isEmpty { parts.append("id \(device.deviceID)") }
        if !device.channel.isEmpty { parts.append("ch \(device.channel)") }
        if let frequency = device.frequency {
            parts.append(String(format: "%.3f MHz", frequency / 1e6))
        }
        if let rssi = device.rssi {
            parts.append(String(format: "%.0f dB", rssi))
        }
        return parts.joined(separator: " · ")
    }
}
