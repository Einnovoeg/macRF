import Foundation

/// How an RFID/NFC band couples to a reader. LF and HF tags use the magnetic
/// near field; UHF and microwave tags use radiated far-field signals.
public enum RFIDCoupling: String, CaseIterable, Codable, Sendable, Identifiable {
    case nearField
    case farField

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .nearField: return "Near field"
        case .farField: return "Far field"
        }
    }

    public var explanation: String {
        switch self {
        case .nearField:
            return "Magnetic induction. A loop or probe must be close to the reader/tag; a whip antenna usually hears nothing useful."
        case .farField:
            return "Radiated signal. A normal SDR antenna can observe reader and tag bursts when the radio covers the band."
        }
    }
}

/// One receivable RFID/NFC family. These are observation targets, not tag
/// decoders: macRF can tune and record IQ, while the protocol layer needs a
/// reader or a dedicated decoder.
public struct RFIDFamily: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var frequency: Double
    public var bandwidth: Double
    public var coupling: RFIDCoupling
    public var region: Region
    public var examples: String
    public var notes: String

    public init(id: String,
                name: String,
                frequency: Double,
                bandwidth: Double,
                coupling: RFIDCoupling,
                region: Region,
                examples: String,
                notes: String) {
        self.id = id
        self.name = name
        self.frequency = frequency
        self.bandwidth = bandwidth
        self.coupling = coupling
        self.region = region
        self.examples = examples
        self.notes = notes
    }

    public var frequencyLabel: String { FrequencyRange.format(frequency) }
}

/// Common RFID and NFC allocations. Frequencies are observation centres, not
/// claims that a particular tag standard occupies the whole listed span.
public enum RFIDCatalog {
    public static let all: [RFIDFamily] = [
        RFIDFamily(
            id: "rfid-lf-125",
            name: "LF RFID",
            frequency: 125_000,
            bandwidth: 20_000,
            coupling: .nearField,
            region: .worldwide,
            examples: "EM4100, HID Prox, EM4305",
            notes: "Needs an LF-capable receiver with a coil or probe. Most RTL/HackRF-class SDRs cannot tune this band, and a normal antenna is not a substitute for a coil."),
        RFIDFamily(
            id: "rfid-lf-134",
            name: "LF RFID animal tags",
            frequency: 134_200,
            bandwidth: 20_000,
            coupling: .nearField,
            region: .worldwide,
            examples: "FDX-B animal tags, ISO 11784/11785",
            notes: "Near-field magnetic channel. Use a dedicated LF reader/coil; an SDR needs direct LF coverage and a suitable probe."),
        RFIDFamily(
            id: "rfid-hf-1356",
            name: "HF RFID / NFC",
            frequency: 13_560_000,
            bandwidth: 200_000,
            coupling: .nearField,
            region: .worldwide,
            examples: "ISO 14443A/B, ISO 15693, FeliCa, NFC tags",
            notes: "A shielded loop/probe and an HF-capable SDR are required. A phone, Proxmark or dedicated NFC reader is the practical tool for card protocols."),
        RFIDFamily(
            id: "rfid-uhf-eu",
            name: "UHF RFID (EU)",
            frequency: 866_500_000,
            bandwidth: 2_000_000,
            coupling: .farField,
            region: .europe,
            examples: "EPC Gen2 / ISO 18000-6C",
            notes: "European UHF RFID. An RTL-SDR or HackRF can observe reader/tag bursts; macRF does not decode EPC Gen2."),
        RFIDFamily(
            id: "rfid-uhf-us",
            name: "UHF RFID (US)",
            frequency: 915_000_000,
            bandwidth: 2_000_000,
            coupling: .farField,
            region: .unitedStates,
            examples: "EPC Gen2 / ISO 18000-6C",
            notes: "North American UHF RFID. Far-field observation is possible with a 915 MHz-capable SDR; a protocol decoder is not bundled."),
        RFIDFamily(
            id: "rfid-active-433",
            name: "Active RFID (433 MHz)",
            frequency: 433_920_000,
            bandwidth: 1_000_000,
            coupling: .farField,
            region: .worldwide,
            examples: "Active tags, asset trackers, some access systems",
            notes: "Often OOK/FSK telemetry. The RF Remote Studio can fingerprint a burst; the tag identity is not decoded here."),
        RFIDFamily(
            id: "rfid-active-24",
            name: "Active RFID (2.4 GHz)",
            frequency: 2_440_000_000,
            bandwidth: 2_000_000,
            coupling: .farField,
            region: .worldwide,
            examples: "Active tags, RTLS, some toll/asset systems",
            notes: "Requires a 2.4 GHz-capable radio such as a HackRF or ESP-SDR. Observation only; no RTLS or tag protocol is decoded."),
        RFIDFamily(
            id: "rfid-uhf-5800",
            name: "Microwave RFID",
            frequency: 5_800_000_000,
            bandwidth: 2_000_000,
            coupling: .farField,
            region: .worldwide,
            examples: "Some tolling and vehicle identification systems",
            notes: "Requires a 5.8 GHz-capable radio. Regional allocations and protocols vary; observation only.")
    ]

    public static func family(id: String) -> RFIDFamily? {
        all.first { $0.id == id }
    }

    public static func families(for region: Region) -> [RFIDFamily] {
        all.filter { $0.region == region || $0.region == .worldwide }
    }
}
