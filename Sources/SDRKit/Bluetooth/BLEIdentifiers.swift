import Foundation

/// Human-readable names for Bluetooth SIG identifiers. Unknown values fall back
/// to their numeric form rather than inventing a label.
public enum BluetoothNames {
    private static let companies: [UInt16: String] = [
        0x0002: "Intel",
        0x0006: "Microsoft",
        0x0009: "Infineon Technologies",
        0x000A: "Cambridge Silicon Radio",
        0x000D: "Texas Instruments",
        0x000F: "Broadcom",
        0x001D: "Qualcomm",
        0x0025: "NXP Semiconductors",
        0x0030: "STMicroelectronics",
        0x003A: "Panasonic",
        0x0045: "Atheros Communications",
        0x0046: "MediaTek",
        0x004C: "Apple",
        0x0053: "Garmin",
        0x0059: "Nordic Semiconductor",
        0x005D: "Realtek Semiconductor",
        0x0075: "Samsung Electronics",
        0x0078: "Nike",
        0x00E0: "Google",
        0x0118: "Radius Networks",
        0x02E5: "Espressif Systems",
        0x0499: "Ruuvi Innovations",
        0x0A5C: "Broadcom",
        0x1D5A: "Xiaomi",
        0x2717: "Xiaomi",
        0xFFFF: "Bluetooth SIG test"
    ]

    private static let services: [String: String] = [
        "1800": "Generic Access",
        "1801": "Generic Attribute",
        "1802": "Immediate Alert",
        "1803": "Link Loss",
        "1804": "Tx Power",
        "1805": "Current Time",
        "1806": "Reference Time Update",
        "1807": "Next DST Change",
        "1808": "Glucose",
        "1809": "Health Thermometer",
        "180A": "Device Information",
        "180D": "Heart Rate",
        "180E": "Phone Alert Status",
        "180F": "Battery",
        "1810": "Blood Pressure",
        "1811": "Alert Notification",
        "1812": "Human Interface Device",
        "1813": "Scan Parameters",
        "1814": "Running Speed and Cadence",
        "1815": "Automation IO",
        "1816": "Cycling Speed and Cadence",
        "1818": "Cycling Power",
        "1819": "Location and Navigation",
        "181A": "Environmental Sensing",
        "181B": "Body Composition",
        "181C": "User Data",
        "181D": "Weight Scale",
        "181E": "Bond Management",
        "181F": "Continuous Glucose Monitoring",
        "1820": "Internet Protocol Support",
        "1821": "Indoor Positioning",
        "1822": "Pulse Oximeter",
        "1823": "HTTP Proxy",
        "1824": "Transport Discovery",
        "1825": "Object Transfer",
        "1826": "Fitness Machine",
        "1827": "Mesh Provisioning",
        "1828": "Mesh Proxy",
        "1829": "Reconnection Configuration",
        "183A": "Insulin Delivery",
        "183B": "Binary Sensor",
        "183C": "Emergency Configuration",
        "183D": "Authorization Control",
        "183E": "Physical Activity Monitor",
        "1843": "Audio Input Control",
        "1844": "Volume Control",
        "1845": "Volume Offset Control",
        "1846": "Coordinated Set Identification",
        "1847": "Device Time",
        "1848": "Media Control",
        "1849": "Generic Media Control",
        "184A": "Constant Tone Extension",
        "184B": "Telephone Bearer",
        "184C": "Generic Telephone Bearer",
        "184D": "Microphone Control",
        "184E": "Audio Stream Control",
        "184F": "Broadcast Audio Scan",
        "1850": "Published Audio Capabilities",
        "1851": "Basic Audio Announcement",
        "1852": "Broadcast Audio Announcement",
        "1853": "Common Audio",
        "1854": "Hearing Access",
        "1855": "Telephony and Media Audio",
        "1856": "Public Broadcast Announcement",
        "1857": "Electronic Shelf Label",
        "1858": "Gaming Audio",
        "1859": "Mesh Proxy Solicitation",
        "FE59": "Nordic Secure DFU",
        "FE9F": "Google",
        "FEAA": "Eddystone",
        "FD6F": "Exposure Notification"
    ]

    private static let characteristics: [String: String] = [
        "2A00": "Device Name",
        "2A01": "Appearance",
        "2A02": "Peripheral Privacy Flag",
        "2A03": "Reconnection Address",
        "2A04": "Peripheral Preferred Connection Parameters",
        "2A05": "Service Changed",
        "2A06": "Alert Level",
        "2A07": "TX Power Level",
        "2A08": "Date Time",
        "2A09": "Day of Week",
        "2A0A": "Day Date Time",
        "2A0C": "Exact Time 256",
        "2A0D": "DST Offset",
        "2A0E": "Time Zone",
        "2A0F": "Local Time Information",
        "2A11": "Time with DST",
        "2A12": "Time Accuracy",
        "2A13": "Time Source",
        "2A14": "Reference Time Information",
        "2A16": "Time Update Control Point",
        "2A17": "Time Update State",
        "2A18": "Glucose Measurement",
        "2A19": "Battery Level",
        "2A1C": "Temperature Measurement",
        "2A23": "System ID",
        "2A24": "Model Number String",
        "2A25": "Serial Number String",
        "2A26": "Firmware Revision String",
        "2A27": "Hardware Revision String",
        "2A28": "Software Revision String",
        "2A29": "Manufacturer Name String",
        "2A2B": "Current Time",
        "2A37": "Heart Rate Measurement",
        "2A38": "Body Sensor Location",
        "2A39": "Heart Rate Control Point",
        "2A49": "Blood Pressure Feature",
        "2A4A": "HID Information",
        "2A4B": "Report Map",
        "2A4D": "Report",
        "2A4E": "Protocol Mode",
        "2A50": "PnP ID",
        "2A53": "RSC Measurement",
        "2A5B": "CSC Measurement",
        "2A5D": "Sensor Location",
        "2A63": "Cycling Power Measurement",
        "2A67": "Location and Speed",
        "2A6C": "Elevation",
        "2A6D": "Pressure",
        "2A6E": "Temperature",
        "2A6F": "Humidity",
        "2A70": "True Wind Speed",
        "2A71": "True Wind Direction",
        "2A72": "Apparent Wind Speed",
        "2A73": "Apparent Wind Direction",
        "2A74": "Gust Factor",
        "2A75": "Pollen Concentration",
        "2A76": "UV Index",
        "2A77": "Irradiance",
        "2A78": "Rainfall",
        "2A79": "Wind Chill",
        "2A7A": "Heat Index",
        "2A7B": "Dew Point"
    ]

    private static let appearances: [UInt16: String] = [
        0x0000: "Unknown",
        0x0040: "Generic phone",
        0x0080: "Generic computer",
        0x00C0: "Generic watch",
        0x00C1: "Sports watch",
        0x0100: "Generic clock",
        0x0140: "Generic display",
        0x0180: "Generic remote control",
        0x01C0: "Generic eye-glasses",
        0x0200: "Generic tag",
        0x0240: "Generic keyring",
        0x0280: "Generic media player",
        0x02C0: "Generic barcode scanner",
        0x0300: "Generic thermometer",
        0x0340: "Generic heart rate sensor",
        0x0380: "Generic blood pressure monitor",
        0x03C0: "Generic HID",
        0x03C1: "HID keyboard",
        0x03C2: "HID mouse",
        0x03C3: "HID joystick",
        0x03C4: "HID gamepad",
        0x0400: "Generic glucose meter",
        0x0440: "Generic running/walking sensor",
        0x0480: "Generic cycling sensor",
        0x04C0: "Generic control device",
        0x0500: "Generic network device",
        0x0540: "Generic sensor",
        0x0580: "Generic light fixture",
        0x05C0: "Generic fan",
        0x0600: "Generic HVAC",
        0x0640: "Generic air conditioning",
        0x0680: "Generic humidifier",
        0x06C0: "Generic heating",
        0x0700: "Generic access control",
        0x0740: "Generic motorized device",
        0x0780: "Generic power device",
        0x07C0: "Generic light source",
        0x0800: "Generic window covering",
        0x0840: "Generic audio sink",
        0x0880: "Generic audio source",
        0x08C0: "Generic motorized vehicle",
        0x0900: "Generic domestic appliance",
        0x0940: "Generic wearable",
        0x0980: "Generic sensor",
        0x09C0: "Generic light fixture"
    ]

    /// Normalises a short (16/32-bit) or full Bluetooth base UUID into a lookup
    /// key. Non-base 128-bit UUIDs are returned unchanged.
    public static func key(_ uuid: String) -> String {
        let upper = uuid.uppercased()
        let base = "-0000-1000-8000-00805F9B34FB"
        guard upper.hasSuffix(base) else { return upper }
        let head = String(upper.dropLast(base.count))
        if head.count == 8 && head.hasPrefix("0000") {
            return String(head.suffix(4))
        }
        if head.count == 8 {
            return head
        }
        return upper
    }

    public static func company(_ id: UInt16) -> String? {
        companies[id]
    }

    public static func service(_ uuid: String) -> String? {
        services[key(uuid)]
    }

    public static func characteristic(_ uuid: String) -> String? {
        characteristics[key(uuid)]
    }

    public static func appearance(_ code: UInt16) -> String? {
        appearances[code]
    }

    public static func serviceLabel(_ uuid: String) -> String {
        service(uuid) ?? uuid
    }

    public static func characteristicLabel(_ uuid: String) -> String {
        characteristic(uuid) ?? uuid
    }

    /// Number of identifiers in each table, useful for diagnostics and tests.
    public static var catalogueCounts: (companies: Int, services: Int, characteristics: Int) {
        (companies.count, services.count, characteristics.count)
    }
}

/// Decodes the payloads of the handful of GATT characteristics whose formats are
/// both common and unambiguous. Anything else is shown as hex by the UI.
public enum BLEGATT {
    public static func decodeValue(uuid: String, data: Data) -> String? {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else { return nil }
        switch BluetoothNames.key(uuid) {
        case "2A00", "2A24", "2A25", "2A26", "2A27", "2A28", "2A29":
            guard BLEHex.isPrintable(data) else { return nil }
            return String(decoding: bytes, as: UTF8.self)
        case "2A19":
            guard let first = bytes.first else { return nil }
            let level = min(first, 100)
            return "\(level) %"
        case "2A6E":
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: UInt16(bytes[0]) | (UInt16(bytes[1]) << 8))
            return String(format: "%.2f °C", Double(raw) / 100.0)
        case "2A6F":
            guard bytes.count >= 2 else { return nil }
            let raw = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
            return String(format: "%.2f %%RH", Double(raw) / 100.0)
        case "2A6D":
            guard bytes.count >= 4 else { return nil }
            let raw = UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
            return String(format: "%.2f hPa", Double(raw) / 1000.0)
        case "2A6C":
            guard bytes.count >= 4 else { return nil }
            let raw = Int32(bitPattern: UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24))
            return String(format: "%.2f m", Double(raw) / 100.0)
        case "2A76":
            guard let first = bytes.first else { return nil }
            return String(format: "%.1f", Double(first) / 10.0)
        case "2A37":
            return heartRate(bytes)
        case "2A07":
            guard let first = bytes.first else { return nil }
            return "\(Int(Int8(bitPattern: first))) dBm"
        default:
            return nil
        }
    }

    private static func heartRate(_ bytes: [UInt8]) -> String? {
        guard bytes.count >= 2 else { return nil }
        let flags = bytes[0]
        var value: Int
        if flags & 0x01 != 0 {
            guard bytes.count >= 3 else { return nil }
            value = Int(bytes[1]) | (Int(bytes[2]) << 8)
        } else {
            value = Int(bytes[1])
        }
        var parts = ["\(value) bpm"]
        if flags & 0x08 != 0, bytes.count >= (flags & 0x01 != 0 ? 5 : 4) {
            let offset = (flags & 0x01 != 0) ? 3 : 2
            let energy = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            parts.append("\(energy) kJ")
        }
        return parts.joined(separator: " · ")
    }
}
