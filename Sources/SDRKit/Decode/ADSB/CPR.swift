import Foundation

/// Compact Position Reporting (CPR) decoding for ADS-B airborne positions.
/// Implements both globally-unambiguous (even/odd pair) and locally-unambiguous
/// decoding relative to a reference position.
public enum CPR {
    public static let nz: Double = 15

    /// Number of longitude zones at a given latitude (ICAO CPR NL function).
    public static func nl(latitude: Double) -> Int {
        let lat = abs(latitude)
        if lat < 1e-9 { return 59 }
        if lat >= 87.0 { return lat > 87.0 ? 1 : 2 }
        let a = 1 - cos(.pi / (2 * nz))
        let b = cos(lat * .pi / 180)
        guard b > 1e-12 else { return 1 }
        let x = 1 - a / (b * b)
        if x < -1 { return 1 }
        if x > 1 { return 59 }
        return Int(floor(2 * .pi / acos(x)))
    }

    public struct Position: Equatable {
        public var latitude: Double
        public var longitude: Double
    }

    /// Global decode from a freshly-received even/odd pair.
    /// `latEven`/`latOdd` are the raw 17-bit CPR values.
    public static func global(latEven: UInt32, lonEven: UInt32,
                              latOdd: UInt32, lonOdd: UInt32,
                              useOdd: Bool) -> Position? {
        let latEvenD = Double(latEven) / 131072.0
        let latOddD = Double(latOdd) / 131072.0
        let lonEvenD = Double(lonEven) / 131072.0
        let lonOddD = Double(lonOdd) / 131072.0

        let j = floor(59 * latEvenD - 60 * latOddD + 0.5)
        var rlatEven = 6.0 * (mod(j, 60) + latEvenD)
        var rlatOdd = (360.0 / 59.0) * (mod(j, 59) + latOddD)

        if rlatEven >= 270 { rlatEven -= 360 }
        if rlatOdd >= 270 { rlatOdd -= 360 }

        guard nl(latitude: rlatEven) == nl(latitude: rlatOdd) else { return nil }
        let nlValue = Double(nl(latitude: useOdd ? rlatOdd : rlatEven))
        // The odd frame encodes longitude on a grid of NL-1 zones; using the
        // even zone count here shifts the result by a whole zone.
        let zoneCount = max(nlValue - (useOdd ? 1 : 0), 1)

        let m = floor(lonEvenD * (nlValue - 1) - lonOddD * nlValue + 0.5)
        let lon = (360.0 / zoneCount) * (mod(m, zoneCount) + (useOdd ? lonOddD : lonEvenD))

        let lat = useOdd ? rlatOdd : rlatEven
        var normalisedLon = lon
        if normalisedLon > 180 { normalisedLon -= 360 }
        return Position(latitude: lat, longitude: normalisedLon)
    }

    /// Local decode relative to a known reference (receiver or last position).
    public static func local(latCPR: UInt32, lonCPR: UInt32,
                             odd: Bool, reference: GeoPoint) -> Position? {
        let dLat = 360.0 / (odd ? 59.0 : 60.0)
        let j = floor(reference.latitude / dLat)
            + floor(0.5 + mod(reference.latitude, dLat) / dLat - Double(latCPR) / 131072.0)
        var lat = dLat * (j + Double(latCPR) / 131072.0)
        if lat >= 270 { lat -= 360 }
        let zoneCount = Double(nl(latitude: lat))
        guard zoneCount >= 1 else { return nil }
        let dLon = 360.0 / zoneCount
        let m = floor(reference.longitude / dLon)
            + floor(0.5 + mod(reference.longitude, dLon) / dLon - Double(lonCPR) / 131072.0)
        var lon = dLon * (m + Double(lonCPR) / 131072.0)
        if lon > 180 { lon -= 360 }
        guard nl(latitude: lat) == Int(zoneCount) else { return nil }
        return Position(latitude: lat, longitude: lon)
    }

    static func mod(_ a: Double, _ b: Double) -> Double {
        let r = a.truncatingRemainder(dividingBy: b)
        return r < 0 ? r + b : r
    }
}
