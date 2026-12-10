import Foundation

/// A decoded ADS-B state vector for one aircraft.
public struct AircraftTrack: Identifiable, Equatable, Sendable {
    public var icao: String
    public var callsign: String
    public var latitude: Double?
    public var longitude: Double?
    public var altitudeFeet: Int?
    public var groundSpeedKt: Double?
    public var trackDeg: Double?
    public var verticalRateFPM: Double?
    public var squawk: String?
    public var category: String
    public var lastSeen: Date
    public var firstSeen: Date
    public var messageCount: Int
    public var distanceNM: Double?
    public var bearingDeg: Double?
    /// The radio that supplied this record, set by `TrafficLedger`.
    public internal(set) var source: String?

    public var id: String { icao }

    public var coordinate: GeoPoint? {
        guard let lat = latitude, let lon = longitude else { return nil }
        return GeoPoint(latitude: lat, longitude: lon)
    }

    public var displayName: String {
        callsign.isEmpty ? icao : callsign
    }
}

/// Thread-confined aircraft database. The pipeline owns it inside its worker
/// queue; the UI reads immutable snapshots.
public final class AircraftStore {
    private var tracks: [String: AircraftTrack] = [:]
    private var evenCPR: [String: (lat: UInt32, lon: UInt32, time: Date)] = [:]
    private var oddCPR: [String: (lat: UInt32, lon: UInt32, time: Date)] = [:]
    public var receiverLocation: GeoPoint?

    public init() {}

    public func reset() {
        tracks.removeAll()
        evenCPR.removeAll()
        oddCPR.removeAll()
    }

    /// Ingests a validated 112-bit extended squitter and returns an update
    /// suitable for the message feed, if anything useful was decoded.
    @discardableResult
    public func ingest(bits: [UInt8], now: Date = Date()) -> AircraftTrack? {
        guard bits.count == 112 else { return nil }
        let df = ModeS.downlinkFormat(bits)
        guard df == 17 || df == 18 else { return nil }
        guard ModeS.validateExtendedSquitter(bits) else { return nil }

        let icaoValue = ModeS.icaoAddress(bits)
        let icao = String(format: "%06X", icaoValue)
        let me = Array(bits[32..<88])
        let typeCode = Int(ModeS.value(me, 0..<5))
        guard typeCode > 0 else { return nil }

        var track = tracks[icao] ?? AircraftTrack(
            icao: icao,
            callsign: "",
            latitude: nil,
            longitude: nil,
            altitudeFeet: nil,
            groundSpeedKt: nil,
            trackDeg: nil,
            verticalRateFPM: nil,
            squawk: nil,
            category: "Aircraft",
            lastSeen: now,
            firstSeen: now,
            messageCount: 0,
            distanceNM: nil,
            bearingDeg: nil
        )

        var didUpdate = false
        track.lastSeen = now
        track.messageCount += 1

        if ModeS.isIdentification(typeCode) {
            let cs = ModeS.callsign(me)
            if !cs.isEmpty {
                track.callsign = cs
                didUpdate = true
                switch typeCode {
                case 4: track.category = "Aircraft (large)"
                case 3: track.category = "Aircraft (medium)"
                case 2: track.category = "Aircraft (small)"
                default: track.category = "Aircraft"
                }
            }
        } else if ModeS.isAirbornePosition(typeCode) {
            if let alt = ModeS.altitude(fromPositionME: me) {
                track.altitudeFeet = alt
                didUpdate = true
            }
            let odd = ModeS.value(me, 21..<22) == 1
            let latCPR = ModeS.value(me, 22..<39)
            let lonCPR = ModeS.value(me, 39..<56)
            if odd {
                oddCPR[icao] = (latCPR, lonCPR, now)
            } else {
                evenCPR[icao] = (latCPR, lonCPR, now)
            }

            if let even = evenCPR[icao], let oddFrame = oddCPR[icao] {
                let useOdd = oddFrame.time > even.time
                if abs(even.time.timeIntervalSince(oddFrame.time)) < 10,
                   let pos = CPR.global(latEven: even.lat, lonEven: even.lon,
                                        latOdd: oddFrame.lat, lonOdd: oddFrame.lon,
                                        useOdd: useOdd) {
                    track.latitude = pos.latitude
                    track.longitude = pos.longitude
                    didUpdate = true
                } else if track.latitude == nil, let ref = receiverLocation,
                          let pos = CPR.local(latCPR: latCPR,
                                              lonCPR: lonCPR, odd: odd, reference: ref) {
                    track.latitude = pos.latitude
                    track.longitude = pos.longitude
                    didUpdate = true
                }
            }
        } else if typeCode == 19 {
            if let v = ModeS.velocity(me: me) {
                track.groundSpeedKt = v.speedKt
                track.trackDeg = v.trackDeg
                if v.verticalFPM != 0 { track.verticalRateFPM = v.verticalFPM }
                didUpdate = true
            }
        } else if typeCode == 28 {
            let subtype = ModeS.value(me, 5..<8)
            if subtype == 1 {
                let identity = ModeS.value(me, 11..<24)
                let sq = ModeS.squawk(identity: identity)
                if sq != "0000" { track.squawk = sq }
                didUpdate = true
            }
        }

        if let coord = track.coordinate, let ref = receiverLocation {
            track.distanceNM = ref.distanceNM(to: coord)
            track.bearingDeg = ref.bearing(to: coord)
        }

        tracks[icao] = track
        return didUpdate ? track : nil
    }

    public func snapshot() -> [AircraftTrack] {
        tracks.values.sorted { ($0.distanceNM ?? .greatestFiniteMagnitude) < ($1.distanceNM ?? .greatestFiniteMagnitude) }
    }

    public var count: Int { tracks.count }

    /// Removes aircraft not heard within `maxAge` seconds.
    public func expire(olderThan maxAge: TimeInterval, now: Date = Date()) {
        for (key, t) in tracks where now.timeIntervalSince(t.lastSeen) > maxAge {
            tracks.removeValue(forKey: key)
            evenCPR.removeValue(forKey: key)
            oddCPR.removeValue(forKey: key)
        }
    }
}
