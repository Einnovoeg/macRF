import Foundation

/// Where a radio's capability figures came from. Unknown identities must stay
/// unknown: macRF does not invent a tuning range for hardware it cannot place.
public enum DeviceCapabilitySource: String, Codable, Sendable, Equatable {
    /// Derived from the published profile for this driver/family.
    case publishedProfile
    /// Replaced by ranges the radio reported when SoapySDR opened it.
    case soapyObserved
    /// No profile matched; only runtime query can say what it can do.
    case unknown
}

/// The public identity of an attached radio, independent of how it was found.
public struct DeviceIdentity: Sendable, Equatable {
    public var driver: String
    public var product: String
    public var serial: String?
    public var usbVIDPID: String?

    public init(driver: String, product: String, serial: String? = nil, usbVIDPID: String? = nil) {
        self.driver = driver
        self.product = product
        self.serial = serial
        self.usbVIDPID = usbVIDPID
    }
}

/// Maps a radio's identity to a published capability profile. Matching order is
/// driver, then USB VID:PID, then product-family keywords; anything unmatched
/// returns nil so the UI can say "capabilities unknown" instead of guessing.
public enum DeviceCapabilityResolver {
    private static let familyKeywords: [(needle: String, driver: String)] = [
        ("hackrf", "hackrf"),
        ("rad1o", "hackrf"),
        ("rtl-sdr", "rtlsdr"),
        ("rtl283", "rtlsdr"),
        ("rtl2832", "rtlsdr"),
        ("airspy", "airspy"),
        ("sdrplay", "sdrplay"),
        ("rsp1", "sdrplay"),
        ("rspdx", "sdrplay"),
        ("limesdr", "lime"),
        ("lime", "lime"),
        ("plutosdr", "plutosdr"),
        ("pluto", "plutosdr"),
        ("usrp", "uhd"),
        ("ettus", "uhd"),
        ("funcube", "fcdpp"),
        ("rx-888", "rx888"),
        ("rx888", "rx888")
    ]

    public static func profile(for identity: DeviceIdentity) -> DeviceProfile? {
        if let exact = DeviceCatalog.profile(forDriver: identity.driver) {
            return exact
        }
        if let id = identity.usbVIDPID?.lowercased(), !id.isEmpty,
           let byUSB = DeviceCatalog.profiles.first(where: { profile in
               profile.usbIDs.contains { $0.lowercased() == id }
           }) {
            return byUSB
        }
        let product = identity.product.lowercased()
        guard !product.isEmpty else { return nil }
        for (needle, driver) in familyKeywords where product.contains(needle) {
            return DeviceCatalog.profile(forDriver: driver)
        }
        return nil
    }

    public static func capabilities(for identity: DeviceIdentity) -> DeviceCapabilities? {
        profile(for: identity)?.capabilities
    }

    /// TX is only claimed when the matched profile has both a TX range and a
    /// TX channel; an unmatched radio returns nil, not false.
    public static func canTransmit(_ identity: DeviceIdentity) -> Bool? {
        capabilities(for: identity)?.canTransmit
    }
}
