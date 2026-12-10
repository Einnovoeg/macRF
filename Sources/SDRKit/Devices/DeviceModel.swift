import Foundation

public enum SampleFormat: String, Codable, Sendable {
    case u8
    case i16
    case f32

    public var displayName: String {
        switch self {
        case .u8: return "8-bit unsigned"
        case .i16: return "16-bit signed"
        case .f32: return "32-bit float"
        }
    }
}

public struct FrequencyRange: Codable, Sendable, Equatable, Hashable {
    public var lower: Double
    public var upper: Double
    public var label: String?

    public init(_ lower: Double, _ upper: Double, label: String? = nil) {
        self.lower = lower
        self.upper = upper
        self.label = label
    }

    public var span: Double { max(0, upper - lower) }

    public func contains(_ hz: Double) -> Bool {
        hz >= lower && hz <= upper
    }

    public func contains(_ range: FrequencyRange) -> Bool {
        range.lower >= lower && range.upper <= upper
    }

    public func overlaps(_ range: FrequencyRange) -> Bool {
        lower < range.upper && upper > range.lower
    }

    public var display: String {
        let lo = FrequencyRange.format(lower)
        let hi = FrequencyRange.format(upper)
        return "\(lo) – \(hi)"
    }

    public static func format(_ hz: Double) -> String {
        if hz >= 1e9 { return String(format: "%.4g GHz", hz / 1e9) }
        if hz >= 1e6 { return String(format: "%.4g MHz", hz / 1e6) }
        if hz >= 1e3 { return String(format: "%.4g kHz", hz / 1e3) }
        return String(format: "%.0f Hz", hz)
    }
}

/// What a radio can physically do. Values come from the vendor datasheet and
/// are replaced by live SoapySDR ranges when a device is opened.
public struct DeviceCapabilities: Codable, Sendable, Equatable {
    public var rxRanges: [FrequencyRange]
    public var txRanges: [FrequencyRange]
    public var minSampleRate: Double
    public var maxSampleRate: Double
    public var adcBits: Int
    public var rxChannels: Int
    public var txChannels: Int
    public var fullDuplex: Bool
    public var hasBiasTee: Bool
    public var gainRangeDB: ClosedRange<Double>
    public var antennas: [String]
    public var nativeFormat: SampleFormat
    public var notes: [String]

    public init(rxRanges: [FrequencyRange],
                txRanges: [FrequencyRange] = [],
                minSampleRate: Double = 200_000,
                maxSampleRate: Double,
                adcBits: Int,
                rxChannels: Int = 1,
                txChannels: Int = 0,
                fullDuplex: Bool = false,
                hasBiasTee: Bool = false,
                gainRangeDB: ClosedRange<Double> = 0...50,
                antennas: [String] = ["RX"],
                nativeFormat: SampleFormat,
                notes: [String] = []) {
        self.rxRanges = rxRanges
        self.txRanges = txRanges
        self.minSampleRate = minSampleRate
        self.maxSampleRate = maxSampleRate
        self.adcBits = adcBits
        self.rxChannels = rxChannels
        self.txChannels = txChannels
        self.fullDuplex = fullDuplex
        self.hasBiasTee = hasBiasTee
        self.gainRangeDB = gainRangeDB
        self.antennas = antennas
        self.nativeFormat = nativeFormat
        self.notes = notes
    }

    public var canTransmit: Bool { !txRanges.isEmpty && txChannels > 0 }
    public var isWideband: Bool { maxSampleRate >= 6_000_000 }
    public var isHighDefinition: Bool { adcBits >= 12 }

    /// False when nothing is known yet: no range and no usable rate. The UI
    /// must not present this as a radio that cannot tune; it simply has no
    /// published figures until SoapySDR reports them.
    public var isKnown: Bool { !rxRanges.isEmpty && maxSampleRate > 0 }

    public func canTune(_ hz: Double) -> Bool {
        rxRanges.contains { $0.contains(hz) }
    }

    public func covers(_ range: FrequencyRange) -> Bool {
        rxRanges.contains { $0.contains(range) }
    }

    /// Instantaneous bandwidth is bounded by the sample rate on every SDR here.
    public var maxBandwidth: Double { maxSampleRate }

    public var summary: String {
        guard isKnown else { return "capabilities unknown until opened" }
        return "\(adcBits)-bit · \(FrequencyRange.format(maxSampleRate)) max · \(canTransmit ? "TX" : "RX only")"
    }

    /// Capabilities exactly as SoapySDR reported them. A figure the driver did
    /// not report stays zero, which `isKnown` reads as unknown: nothing is
    /// replaced by a plausible-looking default.
    public static func observed(rxRanges: [FrequencyRange],
                                txRanges: [FrequencyRange],
                                minSampleRate: Double,
                                maxSampleRate: Double,
                                txChannels: Int,
                                fullDuplex: Bool,
                                gainRangeDB: ClosedRange<Double>,
                                antennas: [String]) -> DeviceCapabilities {
        DeviceCapabilities(rxRanges: rxRanges,
                           txRanges: txRanges,
                           minSampleRate: max(minSampleRate, 0),
                           maxSampleRate: max(maxSampleRate, 0),
                           adcBits: 0,
                           txChannels: txChannels,
                           fullDuplex: fullDuplex,
                           gainRangeDB: gainRangeDB,
                           antennas: antennas,
                           nativeFormat: .f32)
    }

    /// Blends runtime truth from SoapySDR over the catalogue figures. An
    /// unreported figure (zero) never overwrites a published one.
    public func merged(with observed: DeviceCapabilities?) -> DeviceCapabilities {
        guard let observed else { return self }
        var out = self
        if !observed.rxRanges.isEmpty { out.rxRanges = observed.rxRanges }
        if !observed.txRanges.isEmpty { out.txRanges = observed.txRanges }
        if observed.maxSampleRate > 0 { out.maxSampleRate = observed.maxSampleRate }
        if observed.minSampleRate > 0 { out.minSampleRate = observed.minSampleRate }
        if observed.adcBits > 0 { out.adcBits = observed.adcBits }
        if observed.rxChannels > 0 { out.rxChannels = observed.rxChannels }
        out.txChannels = max(out.txChannels, observed.txChannels)
        out.fullDuplex = out.fullDuplex || observed.fullDuplex
        if !observed.antennas.isEmpty { out.antennas = observed.antennas }
        if observed.gainRangeDB.upperBound > observed.gainRangeDB.lowerBound {
            out.gainRangeDB = observed.gainRangeDB
        }
        return out
    }
}

public struct DeviceDescriptor: Identifiable, Codable, Sendable, Equatable {
    public var id: String              // SoapySDR make arguments, stable across launches
    public var driver: String          // rtlsdr, hackrf, airspy, sdrplay, lime, uhd, plutosdr…
    public var model: String
    public var manufacturer: String
    public var product: String
    public var serial: String?
    public var connection: String      // USB 3.0, USB 2.0, network
    public var capabilities: DeviceCapabilities
    public var usbVIDPID: String?
    /// Where `capabilities` came from, so the UI can label inference honestly.
    public var capabilitySource: DeviceCapabilitySource

    public init(id: String, driver: String, model: String, manufacturer: String,
                product: String, serial: String?, connection: String,
                capabilities: DeviceCapabilities,
                usbVIDPID: String? = nil,
                capabilitySource: DeviceCapabilitySource = .publishedProfile) {
        self.id = id
        self.driver = driver
        self.model = model
        self.manufacturer = manufacturer
        self.product = product
        self.serial = serial
        self.connection = connection
        self.capabilities = capabilities
        self.usbVIDPID = usbVIDPID
        self.capabilitySource = capabilitySource
    }

    public var displayName: String {
        if model.isEmpty { return driver.uppercased() }
        return model
    }

    public var detailLine: String {
        let serialPart = serial.map { " · SN \($0)" } ?? ""
        return "\(driver) · \(connection)\(serialPart)"
    }
}

/// Catalogue of well-known receivers. Runtime query results always win; this
/// table exists so the UI can explain a device before it is opened.
public struct DeviceProfile: Sendable {
    public var driver: String
    public var model: String
    public var manufacturer: String
    public var capabilities: DeviceCapabilities
    public var usbIDs: [String]
    public var notes: [String]
}

public enum DeviceCatalog {
    public static let profiles: [DeviceProfile] = [
        DeviceProfile(
            driver: "rtlsdr",
            model: "RTL-SDR (RTL2832U + R820T2)",
            manufacturer: "Realtek / NooElec / RTL-SDR Blog",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(24e6, 1766e6, label: "VHF/UHF"),
                           FrequencyRange(500e3, 24e6, label: "HF via direct sampling")],
                maxSampleRate: 3.2e6,
                adcBits: 8,
                gainRangeDB: 0...49,
                nativeFormat: .u8,
                notes: ["2.4 Msps is the reliable ceiling on most USB 2.0 hosts",
                        "HF reception needs direct sampling or an upconverter",
                        "Bias tee on RTL-SDR Blog V3 units"]),
            usbIDs: ["0bda:2838", "0bda:2832"],
            notes: ["The most common entry-level SDR; RX only, 8-bit."]),
        DeviceProfile(
            driver: "hackrf",
            model: "HackRF One",
            manufacturer: "Great Scott Gadgets",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(1e6, 6e9)],
                txRanges: [FrequencyRange(1e6, 6e9)],
                maxSampleRate: 20e6,
                adcBits: 8,
                txChannels: 1,
                fullDuplex: false,
                hasBiasTee: true,
                gainRangeDB: 0...62,
                nativeFormat: .i16,
                notes: ["Half duplex: receive and transmit cannot overlap",
                        "20 MHz bandwidth captures a whole 6/7/8 MHz TV channel",
                        "8-bit ADC limits dynamic range on weak signals"]),
            usbIDs: ["1d50:6089"],
            notes: ["Wide tuning range and transmit capability at low cost."]),
        DeviceProfile(
            driver: "airspy",
            model: "Airspy R2 / Mini",
            manufacturer: "Airspy",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(24e6, 1800e6)],
                maxSampleRate: 10e6,
                adcBits: 12,
                gainRangeDB: 0...45,
                nativeFormat: .i16,
                notes: ["Mini tops out at 6 Msps, R2 at 10 Msps",
                        "12-bit ADC gives a much quieter waterfall than 8-bit dongles"]),
            usbIDs: ["1d50:60a1"],
            notes: ["High-dynamic-range VHF/UHF receiver."]),
        DeviceProfile(
            driver: "airspyhf",
            model: "Airspy HF+ Discovery",
            manufacturer: "Airspy",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(500e3, 31e6, label: "HF"),
                           FrequencyRange(60e6, 260e6, label: "VHF")],
                maxSampleRate: 768e3,
                adcBits: 16,
                gainRangeDB: 0...48,
                nativeFormat: .f32,
                notes: ["Excellent HF dynamic range",
                        "Not usable for ADS-B or wideband TV"]),
            usbIDs: ["03eb:800c"],
            notes: ["HF specialist."]),
        DeviceProfile(
            driver: "sdrplay",
            model: "SDRplay RSP1A / RSPdx",
            manufacturer: "SDRplay",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(1e3, 2e9)],
                maxSampleRate: 10e6,
                adcBits: 14,
                hasBiasTee: true,
                gainRangeDB: 0...47,
                nativeFormat: .i16,
                notes: ["14-bit ADC with switchable band filters",
                        "Up to 10 MHz bandwidth covers ATSC/DVB-T channels"]),
            usbIDs: ["1df7:2500", "1df7:3030"],
            notes: ["Wide coverage receiver with strong filtering."]),
        DeviceProfile(
            driver: "lime",
            model: "LimeSDR Mini / LimeSDR-USB",
            manufacturer: "Lime Microsystems",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(10e6, 3.5e9)],
                txRanges: [FrequencyRange(10e6, 3.5e9)],
                maxSampleRate: 30.72e6,
                adcBits: 12,
                rxChannels: 2,
                txChannels: 2,
                fullDuplex: true,
                gainRangeDB: 0...73,
                nativeFormat: .i16,
                notes: ["Full duplex 2x2 MIMO",
                        "30.72 Msps is enough for two 8 MHz TV channels at once"]),
            usbIDs: ["0403:601f"],
            notes: ["Flexible full-duplex transceiver."]),
        DeviceProfile(
            driver: "plutosdr",
            model: "ADALM-PLUTO",
            manufacturer: "Analog Devices",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(325e6, 3.8e9)],
                txRanges: [FrequencyRange(325e6, 3.8e9)],
                maxSampleRate: 61.44e6,
                adcBits: 12,
                txChannels: 1,
                fullDuplex: true,
                gainRangeDB: 0...70,
                nativeFormat: .i16,
                notes: ["61.44 Msps with a 12-bit ADC",
                        "Needs a USB host with stable power"]),
            usbIDs: ["0456:b673"],
            notes: ["Low-cost full-duplex SDR."]),
        DeviceProfile(
            driver: "uhd",
            model: "Ettus USRP B200/B210",
            manufacturer: "Ettus Research",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(70e6, 6e9)],
                txRanges: [FrequencyRange(70e6, 6e9)],
                maxSampleRate: 56e6,
                adcBits: 12,
                rxChannels: 2,
                txChannels: 2,
                fullDuplex: true,
                gainRangeDB: 0...76,
                nativeFormat: .i16,
                notes: ["B210 is 2x2, B200 is 1x1",
                        "High sustained throughput; USB 3 required"]),
            usbIDs: ["2500:0020", "2500:0021"],
            notes: ["Lab-grade transceiver."]),
        DeviceProfile(
            driver: "fcdpp",
            model: "Funcube Dongle Pro+",
            manufacturer: "AMSAT-UK",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(150e3, 240e6)],
                maxSampleRate: 192e3,
                adcBits: 16,
                gainRangeDB: 0...30,
                nativeFormat: .f32,
                notes: ["192 kHz bandwidth: good for HF/VHF narrowband, not for ADS-B"]),
            usbIDs: ["04d8:fb56"],
            notes: ["Small HF/VHF receiver."]),
        DeviceProfile(
            driver: "rx888",
            model: "RX888 / RX-888 MKII",
            manufacturer: "IK1XPV / community",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(50e3, 1700e6)],
                maxSampleRate: 130e6,
                adcBits: 16,
                nativeFormat: .i16,
                notes: ["Very wide instantaneous bandwidth",
                        "HF coverage depends on the front-end variant"]),
            usbIDs: ["04b4:00f3"],
            notes: ["Wideband direct-sampling receiver."]),
        DeviceProfile(
            driver: "espsdr",
            model: "ESP-SDR (ESP32-S31)",
            manufacturer: "ESPARGOS / community",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(2.15e9, 2.8e9, label: "2.4 GHz ISM"),
                           FrequencyRange(4.8e9, 6.0e9, label: "5 GHz (ESP32-C5)")],
                minSampleRate: 4e6,
                maxSampleRate: 40e6,
                adcBits: 8,
                gainRangeDB: 0...0,
                nativeFormat: .f32,
                notes: ["Receive-only raw IQ from the ESP32 modem",
                        "20 MSa/s over high-speed USB; 40 MSa/s over Gigabit Ethernet",
                        "5 GHz tuning depends on the ESP32-C5; other chips cover 2.15–2.8 GHz",
                        "SoapyESPSDR currently documents Linux; macOS needs a compatible driver build"]),
            usbIDs: ["303a:4531"],
            notes: ["ESP-SDR is reachable when a macOS-compatible SoapyESPSDR plugin is installed; it is not bundled."]),
        DeviceProfile(
            driver: "remote",
            model: "SoapyRemote device",
            manufacturer: "SoapyRemote",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(1e3, 6e9)],
                maxSampleRate: 20e6,
                adcBits: 0,
                nativeFormat: .f32,
                notes: ["Capabilities are queried from the remote server",
                        "Network jitter limits usable bandwidth"]),
            usbIDs: [],
            notes: ["Share an SDR over the network."]),
        DeviceProfile(
            driver: "rtl_tcp",
            model: "rtl_tcp server",
            manufacturer: "osmocom",
            capabilities: DeviceCapabilities(
                rxRanges: [FrequencyRange(24e6, 1766e6)],
                maxSampleRate: 2.4e6,
                adcBits: 8,
                nativeFormat: .u8,
                notes: ["Bandwidth limited by the network link and the server's dongle"]),
            usbIDs: [],
            notes: ["Remote RTL-SDR over TCP."])
    ]

    public static func profile(forDriver driver: String) -> DeviceProfile? {
        profiles.first { $0.driver.lowercased() == driver.lowercased() }
    }

    public static func profile(matching product: String, driver: String) -> DeviceProfile? {
        if let exact = profile(forDriver: driver) { return exact }
        let needle = product.lowercased()
        return profiles.first { needle.contains($0.model.lowercased().split(separator: " ").first ?? "") }
    }

}

public extension DeviceCapabilities {
    /// What the UI uses while no radio is selected. Nothing is tunable, so the
    /// capability engine reports every feature as unavailable instead of
    /// offering controls that cannot work.
    static var none: DeviceCapabilities {
        DeviceCapabilities(rxRanges: [],
                           minSampleRate: 0,
                           maxSampleRate: 0,
                           adcBits: 0,
                           nativeFormat: .f32)
    }
}
