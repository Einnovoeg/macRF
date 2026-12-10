import Foundation

public enum Region: String, CaseIterable, Codable, Sendable, Identifiable {
    case unitedStates
    case canada
    case unitedKingdom
    case europe
    case japan
    case australia
    case worldwide

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .unitedStates: return "United States"
        case .canada: return "Canada"
        case .unitedKingdom: return "United Kingdom"
        case .europe: return "Europe (CEPT)"
        case .japan: return "Japan"
        case .australia: return "Australia"
        case .worldwide: return "Worldwide / ITU"
        }
    }

    /// Plain-language orientation, shown once in Settings. Not legal advice.
    public var licensingNote: String {
        switch self {
        case .unitedStates:
            return "Reception is generally lawful, but intercepting certain private communications (for example encrypted or cellular traffic) is restricted, and some bands are protected. Transmitting requires the appropriate FCC licence or a licence-free allocation."
        case .canada:
            return "Reception is broadly permitted, but privacy law restricts intercepting private communications. Transmitting requires an ISED licence or operation inside a licence-exempt band."
        case .unitedKingdom:
            return "Receiving is lawful, but the Wireless Telegraphy Act restricts disclosure of what you receive. Transmitting requires a licence (amateur, broadcast or business) or a licence-exempt allocation."
        case .europe:
            return "Rules vary by country under the CEPT framework. Reception is generally allowed; transmitting needs a national licence or a licence-exempt allocation. Do not disclose the contents of intercepted communications."
        case .japan:
            return "Reception is permitted, but the Radio Act requires a licence to transmit and restricts disclosure of received communications."
        case .australia:
            return "Reception is permitted; the Radiocommunications Act restricts disclosure and requires a licence to transmit outside licence-free bands."
        case .worldwide:
            return "Reception rules and transmit licensing differ everywhere. Check your national regulator before transmitting."
        }
    }
}

public enum ChannelCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case broadcastFM
    case amBroadcast
    case shortwave
    case aviation
    case marine
    case weather
    case amateur
    case satellites
    case landMobile
    case ism
    case pagers
    case television
    case time
    case gnss

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .broadcastFM: return "FM broadcast"
        case .amBroadcast: return "AM broadcast"
        case .shortwave: return "Shortwave & HF"
        case .aviation: return "Aviation"
        case .marine: return "Marine"
        case .weather: return "Weather"
        case .amateur: return "Amateur"
        case .satellites: return "Satellites"
        case .landMobile: return "Land mobile"
        case .ism: return "ISM & remotes"
        case .pagers: return "Paging"
        case .television: return "Television"
        case .time: return "Time signals"
        case .gnss: return "GNSS"
        }
    }

    public var symbolName: String {
        switch self {
        case .broadcastFM: return "radio"
        case .amBroadcast: return "dot.radiowaves.left.and.right"
        case .shortwave: return "antenna.radiowaves.left.and.right"
        case .aviation: return "airplane"
        case .marine: return "ferry"
        case .weather: return "cloud.sun"
        case .amateur: return "person.wave.2"
        case .satellites: return "satellite"
        case .landMobile: return "car"
        case .ism: return "sensor"
        case .pagers: return "pager"
        case .television: return "tv"
        case .time: return "clock"
        case .gnss: return "location"
        }
    }
}

public struct ChannelPreset: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var frequency: Double
    public var mode: DemodulationMode
    public var bandwidth: Double
    public var decoder: ReceiverFeature?
    public var region: Region
    public var category: ChannelCategory
    public var notes: String

    public init(id: String, name: String, frequency: Double,
                mode: DemodulationMode, bandwidth: Double,
                decoder: ReceiverFeature? = nil,
                region: Region, category: ChannelCategory, notes: String = "") {
        self.id = id
        self.name = name
        self.frequency = frequency
        self.mode = mode
        self.bandwidth = bandwidth
        self.decoder = decoder
        self.region = region
        self.category = category
        self.notes = notes
    }

    /// Sample rate that comfortably contains the channel.
    public var suggestedSampleRate: Double {
        let minimum = max(bandwidth * 1.25, 240_000)
        let common: [Double] = [240_000, 768_000, 1_024_000, 1_536_000, 2_000_000,
                                2_400_000, 3_200_000, 6_000_000, 8_000_000, 10_000_000,
                                20_000_000, 30_720_000]
        return common.first { $0 >= minimum } ?? minimum
    }
}

public struct BandAllocation: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public var name: String
    public var range: FrequencyRange
    public var service: String
    public var mode: DemodulationMode
    public var note: String
}

/// The built-in channel library. Frequencies are receive targets; entries that
/// depend on a national allocation say so rather than pretending to be global.
public enum ChannelLibrary {
    public static let all: [ChannelPreset] = [
        // MARK: FM broadcast
        ChannelPreset(id: "fm-start", name: "FM broadcast band", frequency: 98.0e6,
                      mode: .wfm, bandwidth: 200_000, decoder: .rds,
                      region: .worldwide, category: .broadcastFM,
                      notes: "87.5–108 MHz. Stereo pilot and the 57 kHz RDS subcarrier live in the multiplex."),
        ChannelPreset(id: "fm-us-1001", name: "FM 100.1 (example)", frequency: 100.1e6,
                      mode: .wfm, bandwidth: 200_000, decoder: .audio,
                      region: .unitedStates, category: .broadcastFM,
                      notes: "Any 200 kHz step in the band works; this is a convenient start."),

        // MARK: AM
        ChannelPreset(id: "am-us-1000", name: "AM 1000 kHz", frequency: 1.000e6,
                      mode: .am, bandwidth: 10_000, region: .unitedStates,
                      category: .amBroadcast,
                      notes: "530–1710 kHz with 10 kHz spacing in the Americas."),
        ChannelPreset(id: "am-eu-1215", name: "AM 1215 kHz", frequency: 1.215e6,
                      mode: .am, bandwidth: 9_000, region: .europe,
                      category: .amBroadcast,
                      notes: "148.5–283.5 kHz longwave and 526.5–1606.5 kHz mediumwave in ITU Region 1."),

        // MARK: HF
        ChannelPreset(id: "wwv-5", name: "WWV 5 MHz time", frequency: 5.000e6,
                      mode: .am, bandwidth: 5_000, region: .worldwide, category: .time,
                      notes: "WWV/WWVH broadcast 2.5, 5, 10, 15, 20 and 25 MHz."),
        ChannelPreset(id: "wwv-10", name: "WWV 10 MHz time", frequency: 10.000e6,
                      mode: .am, bandwidth: 5_000, region: .worldwide, category: .time,
                      notes: "Voice announcements each minute; 100 Hz ticks."),
        ChannelPreset(id: "ft8-20m", name: "FT8 20 m", frequency: 14.074e6,
                      mode: .usb, bandwidth: 3_000, region: .worldwide, category: .amateur,
                      notes: "15-second slots; decode with an external WSJT-X style tool."),
        ChannelPreset(id: "ft8-40m", name: "FT8 40 m", frequency: 7.074e6,
                      mode: .usb, bandwidth: 3_000, region: .worldwide, category: .amateur,
                      notes: "Evening propagation on 40 m."),
        ChannelPreset(id: "navtex-518", name: "NAVTEX 518 kHz", frequency: 518e3,
                      mode: .usb, bandwidth: 1_000, region: .worldwide, category: .shortwave,
                      notes: "100 baud FSK navigation warnings; often decodable with multimon-ng."),
        ChannelPreset(id: "rtty-14083", name: "RTTY 14.083 MHz", frequency: 14.083e6,
                      mode: .usb, bandwidth: 2_400, region: .worldwide, category: .shortwave,
                      notes: "45.45 baud RTTY is common around the W1AW bulletin frequencies."),
        ChannelPreset(id: "sw-9620", name: "Shortwave 9.620 MHz", frequency: 9.620e6,
                      mode: .am, bandwidth: 8_000, region: .worldwide, category: .shortwave,
                      notes: "A typical 31 m broadcast channel; schedules change seasonally."),

        // MARK: Aviation
        ChannelPreset(id: "air-1215", name: "Airband guard 121.5", frequency: 121.5e6,
                      mode: .am, bandwidth: 25_000, region: .worldwide, category: .aviation,
                      notes: "International aeronautical emergency frequency. Receive only."),
        ChannelPreset(id: "air-12345", name: "Air-to-air 123.45", frequency: 123.45e6,
                      mode: .am, bandwidth: 25_000, region: .worldwide, category: .aviation,
                      notes: "Common informal air-to-air channel."),
        ChannelPreset(id: "acars-131725", name: "ACARS 131.725", frequency: 131.725e6,
                      mode: .am, bandwidth: 25_000,
                      region: .europe, category: .aviation,
                      notes: "Aircraft datalink; multimon-ng can decode ACARS from audio."),
        ChannelPreset(id: "adsb-1090", name: "ADS-B 1090 MHz", frequency: 1090e6,
                      mode: .am, bandwidth: 2_000_000, decoder: .adsb,
                      region: .worldwide, category: .aviation,
                      notes: "Mode S extended squitter. Needs 1.8 MHz+ of bandwidth."),
        ChannelPreset(id: "uat-978", name: "UAT 978 MHz", frequency: 978e6,
                      mode: .am, bandwidth: 1_200_000,
                      region: .unitedStates, category: .aviation,
                      notes: "US ADS-B UAT link; reception requires a 978 MHz-capable decoder."),

        // MARK: Marine
        ChannelPreset(id: "marine-16", name: "Marine Ch 16 distress", frequency: 156.800e6,
                      mode: .nfm, bandwidth: 12_500, region: .worldwide, category: .marine,
                      notes: "156.800 MHz is monitored for distress and calling."),
        ChannelPreset(id: "marine-70", name: "Marine Ch 70 DSC", frequency: 156.525e6,
                      mode: .nfm, bandwidth: 12_500, region: .worldwide, category: .marine,
                      notes: "Digital selective calling; not voice."),
        ChannelPreset(id: "ais-a", name: "AIS channel A", frequency: 161.975e6,
                      mode: .nfm, bandwidth: 25_000,
                      region: .worldwide, category: .marine,
                      notes: "AIS class A/B traffic. AIS-catcher or an AIS decoder is needed for the PHY."),
        ChannelPreset(id: "ais-b", name: "AIS channel B", frequency: 162.025e6,
                      mode: .nfm, bandwidth: 25_000,
                      region: .worldwide, category: .marine,
                      notes: "The second AIS channel, 161.975/162.025 MHz."),

        // MARK: Weather
        ChannelPreset(id: "wx-162550", name: "NOAA WX-1 162.550", frequency: 162.550e6,
                      mode: .nfm, bandwidth: 12_500, decoder: .eas,
                      region: .unitedStates, category: .weather,
                      notes: "Seven NOAA channels: 162.400, .425, .450, .475, .500, .525, .550. SAME headers carry event and county codes."),
        ChannelPreset(id: "wx-162475", name: "NOAA WX-4 162.475", frequency: 162.475e6,
                      mode: .nfm, bandwidth: 12_500, decoder: .eas,
                      region: .unitedStates, category: .weather,
                      notes: "Canadian Weatheradio shares this channel; both send SAME headers."),

        // MARK: Amateur
        ChannelPreset(id: "aprs-na", name: "APRS 144.390", frequency: 144.390e6,
                      mode: .nfm, bandwidth: 15_000, decoder: .aprs,
                      region: .unitedStates, category: .amateur,
                      notes: "North American APRS. Europe uses 144.800 MHz."),
        ChannelPreset(id: "aprs-eu", name: "APRS 144.800", frequency: 144.800e6,
                      mode: .nfm, bandwidth: 15_000, decoder: .aprs,
                      region: .europe, category: .amateur,
                      notes: "European APRS frequency."),
        ChannelPreset(id: "aprs-iss", name: "ISS APRS 145.825", frequency: 145.825e6,
                      mode: .nfm, bandwidth: 15_000, decoder: .aprs,
                      region: .worldwide, category: .satellites,
                      notes: "ISS digipeater downlink when the station is overhead."),
        ChannelPreset(id: "am-2m-call", name: "2 m SSB calling", frequency: 144.200e6,
                      mode: .usb, bandwidth: 2_400, region: .worldwide, category: .amateur,
                      notes: "SSB call frequency in ITU Region 2/3."),
        ChannelPreset(id: "am-70cm", name: "70 cm SSB calling", frequency: 432.100e6,
                      mode: .usb, bandwidth: 2_400, region: .worldwide, category: .amateur,
                      notes: "Weak-signal calling on 432.100 MHz."),
        ChannelPreset(id: "fm-simplex", name: "2 m FM simplex", frequency: 146.520e6,
                      mode: .nfm, bandwidth: 12_500, region: .unitedStates, category: .amateur,
                      notes: "National 2 m FM simplex calling frequency."),
        ChannelPreset(id: "pmr446", name: "PMR446 ch 1", frequency: 446.00625e6,
                      mode: .nfm, bandwidth: 12_500, region: .europe, category: .landMobile,
                      notes: "Licence-exempt European UHF handhelds."),
        ChannelPreset(id: "frs-1", name: "FRS ch 1", frequency: 462.5625e6,
                      mode: .nfm, bandwidth: 12_500, region: .unitedStates, category: .landMobile,
                      notes: "Licence-exempt US FRS/GMRS family radio channel."),
        ChannelPreset(id: "cb-19", name: "CB channel 19", frequency: 27.185e6,
                      mode: .am, bandwidth: 8_000, region: .unitedStates, category: .landMobile,
                      notes: "27.185 MHz AM; the highway channel in North America."),

        // MARK: ISM
        ChannelPreset(id: "ism-433", name: "ISM 433.92 MHz", frequency: 433.92e6,
                      mode: .am, bandwidth: 1_000_000,
                      region: .europe, category: .ism,
                      notes: "Europe's main ISM band: weather stations, remotes, sensors."),
        ChannelPreset(id: "ism-315", name: "ISM 315 MHz", frequency: 315e6,
                      mode: .am, bandwidth: 1_000_000,
                      region: .unitedStates, category: .ism,
                      notes: "North American garage doors, remotes and tyre sensors."),
        ChannelPreset(id: "ism-915", name: "ISM 915 MHz", frequency: 915e6,
                      mode: .am, bandwidth: 1_000_000,
                      region: .unitedStates, category: .ism,
                      notes: "North American 902–928 MHz ISM band."),
        ChannelPreset(id: "ism-868", name: "ISM 868.3 MHz", frequency: 868.3e6,
                      mode: .am, bandwidth: 1_000_000,
                      region: .europe, category: .ism,
                      notes: "European 863–870 MHz short-range devices."),
        ChannelPreset(id: "ook-remote", name: "Remote fingerprint 433.92", frequency: 433.92e6,
                      mode: .am, bandwidth: 2_000_000, decoder: .ook,
                      region: .worldwide, category: .ism,
                      notes: "Wideband view for the RF Remote Studio; press a button within range."),

        // MARK: Paging
        ChannelPreset(id: "pager-vhf", name: "Paging (VHF example)", frequency: 153.350e6,
                      mode: .nfm, bandwidth: 12_500, decoder: .pocsag,
                      region: .worldwide, category: .pagers,
                      notes: "Paging allocations vary by country; POCSAG is common on VHF and 900 MHz."),
        ChannelPreset(id: "pager-uhf", name: "Paging (UHF example)", frequency: 454.025e6,
                      mode: .nfm, bandwidth: 12_500, decoder: .pocsag,
                      region: .europe, category: .pagers,
                      notes: "Check your national allocation before assuming a paging channel."),

        // MARK: Satellites
        ChannelPreset(id: "apt-137100", name: "NOAA APT 137.100", frequency: 137.100e6,
                      mode: .nfm, bandwidth: 40_000,
                      region: .worldwide, category: .satellites,
                      notes: "NOAA 15/18/19 APT. Needs a 137 MHz turnstile or QFH antenna."),
        ChannelPreset(id: "lrpt-137900", name: "Meteor LRPT 137.900", frequency: 137.900e6,
                      mode: .nfm, bandwidth: 120_000,
                      region: .worldwide, category: .satellites,
                      notes: "Meteor-M LRPT is a digital image downlink; needs an LRPT decoder."),
        ChannelPreset(id: "iss-voice", name: "ISS voice 145.800", frequency: 145.800e6,
                      mode: .nfm, bandwidth: 12_500, region: .worldwide, category: .satellites,
                      notes: "ISS amateur radio downlink."),
        ChannelPreset(id: "goes-hrit", name: "GOES HRIT 1694.1", frequency: 1694.1e6,
                      mode: .nfm, bandwidth: 2_000_000, region: .worldwide, category: .satellites,
                      notes: "Geostationary weather imagery; needs a dish and an HRIT decoder."),
        ChannelPreset(id: "gps-l1", name: "GPS L1 1575.42", frequency: 1575.42e6,
                      mode: .am, bandwidth: 2_000_000,
                      region: .worldwide, category: .gnss,
                      notes: "Spread-spectrum; needs an active antenna, bias tee and a correlator such as gnss-sdr."),

        // MARK: Television
        ChannelPreset(id: "atsc-14", name: "ATSC ch 14 (473 MHz)", frequency: 473.0e6,
                      mode: .am, bandwidth: 6_000_000, region: .unitedStates, category: .television,
                      notes: "6 MHz ATSC 1.0/3.0 channel. Requires 6 MHz+ of SDR bandwidth."),
        ChannelPreset(id: "atsc-30", name: "ATSC ch 30 (569 MHz)", frequency: 569.0e6,
                      mode: .am, bandwidth: 6_000_000, region: .unitedStates, category: .television,
                      notes: "US UHF television channel 30."),
        ChannelPreset(id: "dvbt-21", name: "DVB-T ch 21 (474 MHz)", frequency: 474.0e6,
                      mode: .am, bandwidth: 8_000_000, region: .europe, category: .television,
                      notes: "8 MHz DVB-T/DVB-T2 multiplex."),
        ChannelPreset(id: "dvbt-39", name: "DVB-T ch 39 (618 MHz)", frequency: 618.0e6,
                      mode: .am, bandwidth: 8_000_000, region: .europe, category: .television,
                      notes: "8 MHz DVB-T multiplex; 7 MHz variants exist in some countries."),
        ChannelPreset(id: "isdb-t-22", name: "ISDB-T ch 22 (473.14 MHz)", frequency: 473.142857e6,
                      mode: .am, bandwidth: 6_000_000, region: .japan, category: .television,
                      notes: "6 MHz ISDB-T channel with 13 segments."),
        ChannelPreset(id: "dab-12b", name: "DAB+ block 12B (225.648 MHz)", frequency: 225.648e6,
                      mode: .am, bandwidth: 1_600_000,
                      region: .europe, category: .television,
                      notes: "Band III DAB ensemble, ~1.54 MHz wide; needs a DAB decoder such as welle.io."),

        // MARK: Land mobile
        ChannelPreset(id: "business-vhf", name: "VHF business band", frequency: 151.000e6,
                      mode: .nfm, bandwidth: 12_500, region: .unitedStates, category: .landMobile,
                      notes: "151–159 MHz business allocations; specific channels are licensed."),
        ChannelPreset(id: "tetra-390", name: "TETRA 390 MHz", frequency: 390.0e6,
                      mode: .nfm, bandwidth: 25_000, region: .europe, category: .landMobile,
                      notes: "TETRA is trunked and usually encrypted; reception of the control channel is possible but content is protected."),
        ChannelPreset(id: "rail-161", name: "Railway VHF 161.0", frequency: 161.0e6,
                      mode: .nfm, bandwidth: 12_500, region: .europe, category: .landMobile,
                      notes: "European railway GSM-R/analog allocations vary by country.")
    ]

    public static func channels(in category: ChannelCategory) -> [ChannelPreset] {
        all.filter { $0.category == category }
    }

    public static func channels(for region: Region) -> [ChannelPreset] {
        all.filter { $0.region == region || $0.region == .worldwide }
    }

    public static func search(_ query: String) -> [ChannelPreset] {
        let q = query.lowercased()
        return all.filter {
            $0.name.lowercased().contains(q)
                || $0.notes.lowercased().contains(q)
                || $0.category.title.lowercased().contains(q)
        }
    }

    /// Frequency bands drawn behind the waterfall.
    public static let allocations: [BandAllocation] = [
        BandAllocation(name: "FM broadcast", range: FrequencyRange(87.5e6, 108e6),
                       service: "WFM stereo + RDS", mode: .wfm,
                       note: "200 kHz spacing in the Americas, 100 kHz in much of Europe."),
        BandAllocation(name: "Airband", range: FrequencyRange(108e6, 137e6),
                       service: "AM voice / navigation", mode: .am,
                       note: "8.33 kHz channel spacing above 8 km in Europe."),
        BandAllocation(name: "Amateur 2 m", range: FrequencyRange(144e6, 148e6),
                       service: "NFM / SSB / APRS", mode: .nfm,
                       note: "144.39 MHz APRS in North America, 144.80 MHz in Europe."),
        BandAllocation(name: "Marine VHF", range: FrequencyRange(156e6, 163e6),
                       service: "NFM / AIS", mode: .nfm,
                       note: "Channel 16 at 156.800 MHz."),
        BandAllocation(name: "Weather radio", range: FrequencyRange(162.4e6, 162.55e6),
                       service: "NFM with SAME", mode: .nfm,
                       note: "Seven NOAA channels in North America."),
        BandAllocation(name: "DAB Band III", range: FrequencyRange(174e6, 240e6),
                       service: "DAB/DAB+", mode: .am,
                       note: "Ensembles are ~1.54 MHz wide."),
        BandAllocation(name: "ISM 433", range: FrequencyRange(433.05e6, 434.79e6),
                       service: "OOK/FSK telemetry", mode: .am,
                       note: "Weather stations, remotes and sensors."),
        BandAllocation(name: "US ISM 915", range: FrequencyRange(902e6, 928e6),
                       service: "OOK/FSK telemetry", mode: .am,
                       note: "North American licence-free band."),
        BandAllocation(name: "ADS-B", range: FrequencyRange(1085e6, 1095e6),
                       service: "Mode S / UAT", mode: .am,
                       note: "1090 MHz extended squitter; 978 MHz UAT in the US."),
        BandAllocation(name: "GNSS L1", range: FrequencyRange(1575.0e6, 1575.9e6),
                       service: "Spread spectrum", mode: .am,
                       note: "1575.42 MHz; active antenna and bias tee recommended.")
    ]

    public static func allocations(overlapping range: FrequencyRange) -> [BandAllocation] {
        allocations.filter { $0.range.lower <= range.upper && $0.range.upper >= range.lower }
    }
}
