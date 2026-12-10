import Foundation

/// The decoder families that can produce entries in the unified message feed.
public enum DecoderKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case adsb
    case aprs
    case pocsag
    case rds
    case ism          // rtl_433 style ISM devices (weather stations, remotes, sensors)
    case ook          // raw OOK burst fingerprint from the remote studio
    case ais
    case eas          // NOAA weather radio SAME/EAS
    case tv           // broadcast television transport stream
    case apt          // NOAA/Meteor weather satellite images
    case sstv
    case hfdata       // RTTY, NAVTEX, WEFAX

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .adsb: return "ADS-B"
        case .aprs: return "APRS"
        case .pocsag: return "POCSAG"
        case .rds: return "RDS"
        case .ism: return "ISM / rtl_433"
        case .ook: return "RF remotes"
        case .ais: return "AIS"
        case .eas: return "EAS / SAME"
        case .tv: return "Broadcast TV"
        case .apt: return "Weather APT"
        case .sstv: return "SSTV"
        case .hfdata: return "HF data"
        }
    }

    public var symbolName: String {
        switch self {
        case .adsb: return "airplane"
        case .aprs: return "location.circle"
        case .pocsag: return "pager"
        case .rds: return "radio"
        case .ism: return "sensor"
        case .ook: return "dot.radiowaves.left.and.right"
        case .ais: return "ferry"
        case .eas: return "exclamationmark.triangle"
        case .tv: return "tv"
        case .apt: return "cloud.sun"
        case .sstv: return "photo"
        case .hfdata: return "waveform.path"
        }
    }
}

/// A single decoded item. Every decoder funnels into this shape so the feed,
/// the map and the inspector can treat data uniformly.
public struct DecodedMessage: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let decoder: DecoderKind
    public let title: String
    public let detail: String
    public let frequency: Double
    public let fields: [String: String]
    public let position: GeoPoint?
    /// The radio that produced this item, filled in by the feed that ingests
    /// it. Nil until then, so nothing claims a source it did not come from.
    /// Settable only inside SDRKit, so a UI or helper cannot stamp its own.
    public internal(set) var source: String?

    public init(id: UUID = UUID(),
                timestamp: Date = Date(),
                decoder: DecoderKind,
                title: String,
                detail: String,
                frequency: Double,
                fields: [String: String] = [:],
                position: GeoPoint? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.decoder = decoder
        self.title = title
        self.detail = detail
        self.frequency = frequency
        self.fields = fields
        self.position = position
        self.source = nil
    }
}
