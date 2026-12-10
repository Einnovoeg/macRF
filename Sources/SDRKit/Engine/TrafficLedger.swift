import Foundation

/// Union of the traffic each radio is hearing.
///
/// Each source owns its own snapshot: a new update replaces only that source's
/// aircraft, so stopping or updating one radio never erases what the other is
/// hearing. When two radios see the same ICAO, the record with a position wins,
/// then the most recent one, and the result keeps the source that supplied it.
public struct TrafficLedger: Sendable {
    private var bySource: [String: [String: AircraftTrack]] = [:]

    public init() {}

    public mutating func ingest(_ tracks: [AircraftTrack], from source: String) {
        var stamped: [String: AircraftTrack] = [:]
        stamped.reserveCapacity(tracks.count)
        for var track in tracks {
            track.source = source
            stamped[track.icao] = track
        }
        bySource[source] = stamped
    }

    /// Drops one radio's tracks, leaving every other source untouched.
    public mutating func removeSource(_ source: String) {
        bySource.removeValue(forKey: source)
    }

    public var tracks: [AircraftTrack] {
        var best: [String: AircraftTrack] = [:]
        // Sorted so a tie between two radios resolves the same way every frame.
        for source in bySource.keys.sorted() {
            for (icao, track) in bySource[source] ?? [:] {
                if let current = best[icao] {
                    best[icao] = Self.preferred(current, track)
                } else {
                    best[icao] = track
                }
            }
        }
        return best.values.sorted { lhs, rhs in
            if lhs.lastSeen != rhs.lastSeen { return lhs.lastSeen > rhs.lastSeen }
            return lhs.icao < rhs.icao
        }
    }

    private static func preferred(_ a: AircraftTrack, _ b: AircraftTrack) -> AircraftTrack {
        let aHasPosition = a.coordinate != nil
        let bHasPosition = b.coordinate != nil
        if aHasPosition != bHasPosition { return bHasPosition ? b : a }
        return b.lastSeen >= a.lastSeen ? b : a
    }
}

/// The decoded-message log, tagged with the radio that produced each item.
///
/// Both receivers append here, so a second radio adds to the history instead of
/// replacing it, and every row can still say which radio heard it.
public struct MessageFeed: Sendable {
    public private(set) var messages: [DecodedMessage] = []
    private let capacity: Int

    public init(capacity: Int = 500) {
        self.capacity = max(capacity, 1)
    }

    public mutating func ingest(_ incoming: [DecodedMessage], from source: String) {
        guard !incoming.isEmpty else { return }
        var stamped = incoming
        for index in stamped.indices { stamped[index].source = source }
        // Each batch arrives oldest-first; the feed keeps newest-first.
        messages.insert(contentsOf: stamped.reversed(), at: 0)
        if messages.count > capacity {
            messages.removeLast(messages.count - capacity)
        }
    }
}
