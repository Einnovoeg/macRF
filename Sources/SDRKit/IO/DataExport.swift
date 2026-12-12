import Foundation

// MARK: - What can be exported

/// The three datasets macRF already keeps in memory.
public enum ExportDataset: String, CaseIterable, Sendable {
    case aircraft
    case messages
    case signalLog

    public var title: String {
        switch self {
        case .aircraft: return "Aircraft tracks"
        case .messages: return "Decoded messages"
        case .signalLog: return "Signal log"
        }
    }

    /// File name without an extension.
    public var fileStem: String {
        switch self {
        case .aircraft: return "macRF-aircraft"
        case .messages: return "macRF-messages"
        case .signalLog: return "macRF-signal-log"
        }
    }
}

/// The file shapes macRF writes.
public enum ExportFormat: String, CaseIterable, Sendable {
    case csv
    case json
    /// Only meaningful for aircraft: one GeoJSON Feature per aircraft that has
    /// a decoded position.
    case geoJSON

    public var fileExtension: String {
        switch self {
        case .csv: return "csv"
        case .json: return "json"
        case .geoJSON: return "geojson"
        }
    }

    public var title: String {
        switch self {
        case .csv: return "CSV"
        case .json: return "JSON"
        case .geoJSON: return "GeoJSON"
        }
    }

    /// GeoJSON describes positions, so it is offered for aircraft only.
    public func supports(_ dataset: ExportDataset) -> Bool {
        self != .geoJSON || dataset == .aircraft
    }
}

// MARK: - Writing the files

/// Turns the app's live lists into files.
///
/// Everything here is a pure function of the data passed in: no file system, no
/// clock, no formatting that depends on where the operator lives. Times are UTC
/// in ISO 8601, numbers use a dot as the decimal separator, and an empty list
/// still writes a valid file with its header (CSV) or an empty collection
/// (JSON/GeoJSON) instead of failing.
public enum DataExporter {

    // MARK: Entry point

    public static func data(dataset: ExportDataset,
                            format: ExportFormat,
                            aircraft: [AircraftTrack],
                            messages: [DecodedMessage],
                            signalLog: SignalLog) throws -> Data {
        guard format.supports(dataset) else {
            throw ExportError.unsupportedFormat
        }
        switch (dataset, format) {
        case (.aircraft, .csv):
            return Data(aircraftCSV(aircraft).utf8)
        case (.aircraft, .json):
            return try json(aircraftObjects(aircraft))
        case (.aircraft, .geoJSON):
            return try json(geoJSON(aircraft))
        case (.messages, .csv):
            return Data(messagesCSV(messages).utf8)
        case (.messages, .json):
            return try json(messageObjects(messages))
        case (.signalLog, .csv):
            return Data(signalLogCSV(signalLog).utf8)
        case (.signalLog, .json):
            return try json(signalLogObjects(signalLog))
        case (_, .geoJSON):
            throw ExportError.unsupportedFormat
        }
    }

    // MARK: CSV

    public static func aircraftCSV(_ tracks: [AircraftTrack]) -> String {
        let header = ["icao", "callsign", "category", "latitude", "longitude",
                      "altitude_ft", "ground_speed_kt", "track_deg", "vertical_rate_fpm",
                      "squawk", "distance_nm", "bearing_deg", "first_seen", "last_seen",
                      "messages", "source"]
        var rows = [header.map(csvField).joined(separator: ",")]
        rows.reserveCapacity(tracks.count + 1)
        for track in tracks {
            rows.append([
                track.icao,
                track.callsign,
                track.category,
                number(track.latitude),
                number(track.longitude),
                integer(track.altitudeFeet),
                number(track.groundSpeedKt),
                number(track.trackDeg),
                number(track.verticalRateFPM),
                track.squawk ?? "",
                number(track.distanceNM),
                number(track.bearingDeg),
                timestamp(track.firstSeen),
                timestamp(track.lastSeen),
                "\(track.messageCount)",
                track.source ?? ""
            ].map(csvField).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    public static func messagesCSV(_ messages: [DecodedMessage]) -> String {
        let header = ["time", "decoder", "title", "detail", "frequency_hz",
                      "latitude", "longitude", "fields", "source"]
        var rows = [header.map(csvField).joined(separator: ",")]
        rows.reserveCapacity(messages.count + 1)
        for message in messages {
            rows.append([
                timestamp(message.timestamp),
                message.decoder.rawValue,
                message.title,
                message.detail,
                String(format: "%.0f", message.frequency),
                number(message.position?.latitude),
                number(message.position?.longitude),
                // Decoder fields are a dictionary and do not share columns
                // between decoders, so they travel as one readable cell.
                message.fields.keys.sorted()
                    .map { "\($0)=\(message.fields[$0] ?? "")" }
                    .joined(separator: "; "),
                message.source ?? ""
            ].map(csvField).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    public static func signalLogCSV(_ log: SignalLog) -> String {
        let header = ["label", "frequency_hz", "mode", "peak_dbfs", "last_dbfs",
                      "first_heard", "last_heard", "hits"]
        var rows = [header.map(csvField).joined(separator: ",")]
        rows.reserveCapacity(log.hits.count + 1)
        for hit in log.hits {
            rows.append([
                hit.label,
                String(format: "%.0f", hit.frequency),
                hit.mode.rawValue,
                String(format: "%.1f", hit.peakDBFS),
                String(format: "%.1f", hit.lastDBFS),
                timestamp(hit.firstHeard),
                timestamp(hit.lastHeard),
                "\(hit.hits)"
            ].map(csvField).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    // MARK: GeoJSON

    /// A FeatureCollection with one Point per aircraft that has a position.
    /// Aircraft without a decoded position are left out rather than placed at
    /// 0,0, which would be a claim about the Gulf of Guinea that is not true.
    public static func geoJSON(_ tracks: [AircraftTrack]) -> [String: Any] {
        var features: [[String: Any]] = []
        for track in tracks {
            guard let latitude = track.latitude, let longitude = track.longitude else { continue }
            var properties: [String: Any] = [
                "icao": track.icao,
                "category": track.category,
                "last_seen": timestamp(track.lastSeen),
                "messages": track.messageCount
            ]
            if !track.callsign.isEmpty { properties["callsign"] = track.callsign }
            if let altitude = track.altitudeFeet { properties["altitude_ft"] = altitude }
            if let speed = track.groundSpeedKt { properties["ground_speed_kt"] = speed }
            if let heading = track.trackDeg { properties["track_deg"] = heading }
            if let vertical = track.verticalRateFPM { properties["vertical_rate_fpm"] = vertical }
            if let squawk = track.squawk { properties["squawk"] = squawk }
            if let distance = track.distanceNM { properties["distance_nm"] = distance }
            if let source = track.source { properties["source"] = source }
            features.append([
                "type": "Feature",
                "geometry": [
                    "type": "Point",
                    // GeoJSON is longitude first.
                    "coordinates": [longitude, latitude]
                ],
                "properties": properties
            ])
        }
        return ["type": "FeatureCollection", "features": features]
    }

    // MARK: JSON objects

    static func aircraftObjects(_ tracks: [AircraftTrack]) -> [[String: Any]] {
        tracks.map { track in
            var object: [String: Any] = [
                "icao": track.icao,
                "callsign": track.callsign,
                "category": track.category,
                "first_seen": timestamp(track.firstSeen),
                "last_seen": timestamp(track.lastSeen),
                "messages": track.messageCount
            ]
            object["latitude"] = track.latitude ?? NSNull()
            object["longitude"] = track.longitude ?? NSNull()
            object["altitude_ft"] = track.altitudeFeet ?? NSNull()
            object["ground_speed_kt"] = track.groundSpeedKt ?? NSNull()
            object["track_deg"] = track.trackDeg ?? NSNull()
            object["vertical_rate_fpm"] = track.verticalRateFPM ?? NSNull()
            object["squawk"] = track.squawk ?? NSNull()
            object["distance_nm"] = track.distanceNM ?? NSNull()
            object["bearing_deg"] = track.bearingDeg ?? NSNull()
            object["source"] = track.source ?? NSNull()
            return object
        }
    }

    static func messageObjects(_ messages: [DecodedMessage]) -> [[String: Any]] {
        messages.map { message in
            var object: [String: Any] = [
                "time": timestamp(message.timestamp),
                "decoder": message.decoder.rawValue,
                "title": message.title,
                "detail": message.detail,
                "frequency_hz": message.frequency,
                "fields": message.fields
            ]
            object["latitude"] = message.position?.latitude ?? NSNull()
            object["longitude"] = message.position?.longitude ?? NSNull()
            object["source"] = message.source ?? NSNull()
            return object
        }
    }

    static func signalLogObjects(_ log: SignalLog) -> [[String: Any]] {
        log.hits.map { hit in
            [
                "label": hit.label,
                "frequency_hz": hit.frequency,
                "mode": hit.mode.rawValue,
                "peak_dbfs": Double(hit.peakDBFS),
                "last_dbfs": Double(hit.lastDBFS),
                "first_heard": timestamp(hit.firstHeard),
                "last_heard": timestamp(hit.lastHeard),
                "hits": hit.hits
            ]
        }
    }

    // MARK: Formatting helpers

    /// UTC with a trailing Z, the form every spreadsheet and GIS tool reads.
    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func number(_ value: Double?) -> String {
        guard let value else { return "" }
        return String(format: "%.6f", value)
    }

    private static func integer(_ value: Int?) -> String {
        guard let value else { return "" }
        return "\(value)"
    }

    /// RFC 4180 quoting: a field is quoted when it holds a comma, a quote, or a
    /// line break, and an inner quote is doubled.
    static func csvField(_ value: String) -> String {
        let needsQuotes = value.contains(",") || value.contains("\"")
            || value.contains("\n") || value.contains("\r")
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func json(_ object: Any) throws -> Data {
        guard JSONSerialization.isValidJSONObject(object) else {
            throw ExportError.encodingFailed
        }
        return try JSONSerialization.data(withJSONObject: object,
                                          options: [.prettyPrinted, .sortedKeys])
    }
}

public enum ExportError: Error, LocalizedError, Equatable {
    case unsupportedFormat
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "GeoJSON describes aircraft positions only; choose CSV or JSON for this data."
        case .encodingFailed:
            return "The data could not be written as JSON."
        }
    }
}
