import Foundation

/// SDR families macRF can drive through SoapySDR, recognised by their USB IDs.
/// This is what lets the app say "your dongle is attached but its SoapySDR
/// module is missing" instead of a misleading "no radio connected".
public enum SDRUSBVendor: String, CaseIterable, Sendable, Codable {
    case rtlSDR
    case hackRF
    case airspy
    case sdrplay
    case lime
    case pluto
    case usrp
    case funcube

    public var displayName: String {
        switch self {
        case .rtlSDR: return "RTL-SDR"
        case .hackRF: return "HackRF"
        case .airspy: return "Airspy"
        case .sdrplay: return "SDRplay"
        case .lime: return "LimeSDR"
        case .pluto: return "PlutoSDR"
        case .usrp: return "USRP"
        case .funcube: return "Funcube Dongle"
        }
    }

    /// The Homebrew formula that provides this radio's SoapySDR module.
    public var soapyModule: String {
        switch self {
        case .rtlSDR: return "soapyrtlsdr"
        case .hackRF: return "soapyhackrf"
        case .airspy: return "soapyairspy"
        case .sdrplay: return "soapysdrplay3"
        case .lime: return "soapylms7"
        case .pluto: return "soapyplutosdr"
        case .usrp: return "soapyuhd"
        case .funcube: return "soapyfcdproplus"
        }
    }

    /// The SoapySDR driver key reported by that module.
    public var soapyDriver: String {
        switch self {
        case .rtlSDR: return "rtlsdr"
        case .hackRF: return "hackrf"
        case .airspy: return "airspy"
        case .sdrplay: return "sdrplay"
        case .lime: return "lms7"
        case .pluto: return "plutosdr"
        case .usrp: return "uhd"
        case .funcube: return "fcdproplus"
        }
    }
}

public enum SDRUSBCatalog {
    /// USB IDs of common SDR receivers. Unknown hardware returns nil so the app
    /// stays quiet about devices it does not understand.
    public static func vendor(vendorID: Int, productID: Int) -> SDRUSBVendor? {
        switch (vendorID, productID) {
        // Realtek RTL2832U / RTL2838 DVB-T dongles used as SDRs.
        case (0x0bda, 0x2831), (0x0bda, 0x2832), (0x0bda, 0x2838), (0x0bda, 0x2840):
            return .rtlSDR
        // Great Scott Gadgets HackRF One and rad1o.
        case (0x1d50, 0x6089), (0x1d50, 0x604b):
            return .hackRF
        // Airspy R2 / Mini and Airspy HF+.
        case (0x1d50, 0x60a1), (0x03eb, 0x800c):
            return .airspy
        // SDRplay RSP family.
        case (0x1df7, 0x2500), (0x1df7, 0x3000), (0x1df7, 0x3050), (0x1df7, 0x3060):
            return .sdrplay
        // LimeSDR USB and FTDI-attached Lime boards.
        case (0x1d50, 0x6108), (0x0403, 0x601f):
            return .lime
        // Analog Devices ADALM-PLUTO.
        case (0x0456, 0xb673):
            return .pluto
        // Ettus USRP B200/B210.
        case (0x2500, 0x0020), (0x2500, 0x0021):
            return .usrp
        // Funcube Dongle Pro+.
        case (0x04d8, 0xfb56), (0x04d8, 0xfb31):
            return .funcube
        default:
            return nil
        }
    }
}
