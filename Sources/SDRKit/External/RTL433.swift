import Foundation

/// Licence-free ISM allocations that rtl_433's device profiles cover. The
/// frequency is the centre rtl_433 is tuned to; the sample rate is wide enough
/// for both an RTL-SDR and a HackRF-class radio (which cannot go below 2 MS/s).
public struct ISMBand: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let frequency: Double
    public let region: String
    public let detail: String

    public init(id: String, name: String, frequency: Double, region: String, detail: String) {
        self.id = id
        self.name = name
        self.frequency = frequency
        self.region = region
        self.detail = detail
    }

    public static let sampleRate: Double = 2_400_000

    public static let m433 = ISMBand(id: "433.92",
                                     name: "433.92 MHz",
                                     frequency: 433.92e6,
                                     region: "Worldwide",
                                     detail: "Weather stations, remotes, TPMS, doorbells")
    public static let m315 = ISMBand(id: "315",
                                     name: "315 MHz",
                                     frequency: 315e6,
                                     region: "North America, Japan",
                                     detail: "Garage doors, remotes, tyre sensors")
    public static let m868 = ISMBand(id: "868.3",
                                     name: "868.3 MHz",
                                     frequency: 868.3e6,
                                     region: "Europe",
                                     detail: "Short-range sensors, alarms, meters")
    public static let m915 = ISMBand(id: "915",
                                     name: "915 MHz",
                                     frequency: 915e6,
                                     region: "North America",
                                     detail: "902–928 MHz sensors and meters")

    public static let all: [ISMBand] = [m433, m315, m868, m915]

    /// The band an arbitrary tuning frequency sits closest to.
    public static func closest(to frequency: Double) -> ISMBand {
        all.min { abs($0.frequency - frequency) < abs($1.frequency - frequency) } ?? m433
    }
}

/// One decoded rtl_433 frame, reduced to the columns the device table shows.
/// Every value comes from the JSON rtl_433 printed; nothing is inferred.
public struct ISMDevice: Identifiable, Equatable, Sendable {
    public struct Field: Identifiable, Equatable, Sendable {
        public var id: String { name }
        public let name: String
        public let value: String

        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }

    /// Stable across repeats of the same physical device.
    public let id: String
    public let model: String
    public let deviceID: String
    public let channel: String
    public let frequency: Double?
    public let rssi: Double?
    public let snr: Double?
    public let modulation: String?
    /// rtl_433's own time string; for file input it is relative to the file.
    public let timeText: String
    public var firstSeen: Date
    public var lastSeen: Date
    public var hits: Int
    public var fields: [Field]
}

/// rtl_433's RTL-SDR input is addressed by device index (`-d 0`), not by the
/// USB serial that SoapySDR reports; a serial makes rtl_433 exit with status 2.
public enum RTL433DeviceArgument {
    public static func rtlsdrIndex(selectedID: String, deviceIDs: [String]) -> Int {
        deviceIDs.firstIndex(of: selectedID) ?? 0
    }

    /// What to pass to rtl_433's -d. RTL-SDRs use an index; other radios need a
    /// SoapySDR-enabled build, and `nil` means this binary cannot open the
    /// radio at all (the caller must report that instead of launching it).
    public static func deviceArgs(selectedID: String,
                                  driver: String,
                                  soapyID: String,
                                  soapySupported: Bool,
                                  rtlsdrIDs: [String]) -> String? {
        if driver.lowercased() == "rtlsdr" {
            return String(rtlsdrIndex(selectedID: selectedID, deviceIDs: rtlsdrIDs))
        }
        return soapySupported ? soapyID : nil
    }
}

/// Arguments for the rtl_433 sidecar. `-M level` makes rtl_433 include RSSI,
/// SNR and noise in its JSON; `-F json` is the only output macRF parses.
public enum RTL433Invocation {
    public static func arguments(deviceArgs: String, frequency: Double, sampleRate: Double) -> [String] {
        ["-d", deviceArgs,
         "-f", String(format: "%.0f", frequency),
         "-s", String(format: "%.0f", sampleRate),
         "-F", "json",
         "-M", "level"]
    }
}

public enum RTL433PlanningError: Error, Equatable, Sendable {
    /// The selected radio needs a backend the installed rtl_433 does not have.
    case unsupportedRadio(String)
}

public struct RTL433Plan: Equatable, Sendable {
    public var deviceArgs: String
    public var arguments: [String]

    public init(deviceArgs: String, arguments: [String]) {
        self.deviceArgs = deviceArgs
        self.arguments = arguments
    }
}

/// Turns the selected radio plus the installed backend into one concrete
/// rtl_433 invocation, or an explicit reason it cannot run. Unit-tested so a
/// second radio or a HackRF changes the `-d` form deterministically.
public enum RTL433Planner {
    public static func plan(device: DeviceDescriptor,
                            devices: [DeviceDescriptor],
                            soapySupported: Bool,
                            band: ISMBand) -> Result<RTL433Plan, RTL433PlanningError> {
        let rtlsdrIDs = devices
            .filter { $0.driver.lowercased() == "rtlsdr" }
            .map(\.id)
        guard let deviceArgs = RTL433DeviceArgument.deviceArgs(selectedID: device.id,
                                                               driver: device.driver,
                                                               soapyID: device.id,
                                                               soapySupported: soapySupported,
                                                               rtlsdrIDs: rtlsdrIDs) else {
            return .failure(.unsupportedRadio(
                "The installed rtl_433 was built without SoapySDR, so it cannot open \(device.displayName)."))
        }
        return .success(RTL433Plan(
            deviceArgs: deviceArgs,
            arguments: RTL433Invocation.arguments(deviceArgs: deviceArgs,
                                                  frequency: band.frequency,
                                                  sampleRate: ISMBand.sampleRate)))
    }
}

/// Translates rtl_433's JSON output into the unified feed and into the
/// structured rows of the ISM device table.
public enum RTL433Parser {
    /// Metadata that becomes its own column and must not repeat in `fields`.
    private static let columnKeys: Set<String> = [
        "model", "id", "channel", "freq", "freq1", "freq2",
        "rssi", "snr", "noise", "mod", "time"
    ]

    /// Display order for the fields an operator looks at first; everything
    /// else follows alphabetically so the table is stable between frames.
    private static let preferredOrder: [String] = [
        "type", "temperature_C", "humidity", "pressure_kPa", "pressure_hPa",
        "wind_avg_km_h", "wind_dir_deg", "rain_mm", "battery_ok", "battery_mV",
        "status", "code", "state", "mic", "protocol", "length", "flags"
    ]

    public static func device(fromJSONLine line: String) -> ISMDevice? {
        guard let object = jsonObject(line), let model = object["model"] as? String else {
            return nil
        }

        let identifier = identifier(in: object)
        let channel = stringValue(object["channel"])
        let wheel = stringValue(object["wheel"])

        // rtl_433 emits `freq` for most devices and `freq1`/`freq2` for FSK
        // ones such as TPMS; both are in MHz.
        let frequencyMHz = numberValue(object["freq"]) ?? numberValue(object["freq1"])
        let frequency = frequencyMHz.map { $0 * 1_000_000 }

        var fields: [ISMDevice.Field] = []
        for key in orderedFieldKeys(in: object) {
            guard let value = object[key], !columnKeys.contains(key) else { continue }
            fields.append(.init(name: key, value: describe(value)))
        }

        // Labelled parts keep a channel value and a wheel number from
        // colliding, and an absent channel from shifting the key.
        var keyParts = ["model=\(model)", "id=\(identifier)"]
        if !channel.isEmpty { keyParts.append("channel=\(channel)") }
        if !wheel.isEmpty { keyParts.append("wheel=\(wheel)") }
        return ISMDevice(id: keyParts.joined(separator: "|"),
                         model: model,
                         deviceID: identifier,
                         channel: channel,
                         frequency: frequency,
                         rssi: numberValue(object["rssi"]),
                         snr: numberValue(object["snr"]),
                         modulation: stringValue(object["mod"]),
                         timeText: stringValue(object["time"]),
                         firstSeen: Date(),
                         lastSeen: Date(),
                         hits: 1,
                         fields: fields)
    }

    public static func message(fromJSONLine line: String, frequency: Double) -> DecodedMessage? {
        guard let object = jsonObject(line), let model = object["model"] as? String else {
            return nil
        }

        var fields: [String: String] = [:]
        for (key, value) in object where key != "model" {
            fields[key] = describe(value)
        }

        let identifier = identifier(in: object)
        let title = identifier.isEmpty ? model : "\(model) · \(identifier)"

        var detailParts: [String] = []
        if let temperature = numberValue(object["temperature_C"]) {
            detailParts.append(String(format: "%.1f °C", temperature))
        }
        if let humidity = numberValue(object["humidity"]) {
            detailParts.append(String(format: "%.0f %%RH", humidity))
        }
        if let pressure = numberValue(object["pressure_hPa"]) {
            detailParts.append(String(format: "%.1f hPa", pressure))
        }
        if let pressure = numberValue(object["pressure_kPa"]) {
            detailParts.append(String(format: "%.1f kPa", pressure))
        }
        if let wind = numberValue(object["wind_avg_km_h"]) {
            detailParts.append(String(format: "%.1f km/h", wind))
        }
        if let battery = numberValue(object["battery_ok"]) {
            detailParts.append(battery > 0 ? "battery ok" : "battery low")
        }
        if let millivolts = numberValue(object["battery_mV"]) {
            detailParts.append(String(format: "%.0f mV", millivolts))
        }
        if let rssi = numberValue(object["rssi"]) {
            detailParts.append(String(format: "%.1f dB", rssi))
        }
        if detailParts.isEmpty, let code = object["code"] as? String {
            detailParts.append(code)
        }
        if detailParts.isEmpty, let state = object["state"] as? String {
            detailParts.append(state)
        }

        return DecodedMessage(decoder: .ism,
                              title: title,
                              detail: detailParts.joined(separator: " · "),
                              frequency: frequency,
                              fields: fields)
    }

    // MARK: - Helpers

    private static func jsonObject(_ line: String) -> [String: Any]? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private static func identifier(in object: [String: Any]) -> String {
        if let number = object["id"] as? NSNumber { return number.stringValue }
        if let string = object["id"] as? String { return string }
        if let channel = object["channel"] as? String { return channel }
        if let channel = object["channel"] as? NSNumber { return channel.stringValue }
        return ""
    }

    private static func numberValue(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private static func stringValue(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func orderedFieldKeys(in object: [String: Any]) -> [String] {
        let keys = object.keys.filter { !columnKeys.contains($0) }
        let preferred = preferredOrder.filter { keys.contains($0) }
        let rest = keys.filter { !preferredOrder.contains($0) }.sorted()
        return preferred + rest
    }

    private static func describe(_ value: Any) -> String {
        if let number = value as? NSNumber { return number.stringValue }
        if let string = value as? String { return string }
        if let array = value as? [Any] { return array.map { describe($0) }.joined(separator: ",") }
        if let dictionary = value as? [String: Any] {
            return dictionary.map { "\($0.key)=\(describe($0.value))" }.sorted().joined(separator: ",")
        }
        return "\(value)"
    }
}
