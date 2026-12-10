import Foundation
import CoreWLAN
import CoreLocation

enum WiFiBand: String, CaseIterable, Identifiable, Hashable, Sendable {
    case ghz2 = "2.4 GHz"
    case ghz5 = "5 GHz"
    case ghz6 = "6 GHz"
    case other = "Other"

    var id: String { rawValue }

    var order: Int {
        switch self {
        case .ghz2: return 0
        case .ghz5: return 1
        case .ghz6: return 2
        case .other: return 3
        }
    }

    var representativeFrequency: Double {
        switch self {
        case .ghz2: return 2_437_000_000
        case .ghz5: return 5_180_000_000
        case .ghz6: return 5_955_000_000
        case .other: return 0
        }
    }
}

struct WiFiChannel: Identifiable, Hashable, Sendable {
    var band: WiFiBand
    var number: Int
    var centerFrequency: Double
    var widthMHz: Int = 20

    var id: String { "\(band.rawValue)-\(number)" }
}

/// Pure channel arithmetic, kept outside CoreWLAN so it can be tested without
/// a Wi-Fi interface.
enum WiFiChannelPlan {
    static func centerFrequency(band: WiFiBand, channel: Int) -> Double? {
        switch band {
        case .ghz2:
            guard (1...14).contains(channel) else { return nil }
            return channel == 14 ? 2_484_000_000 : 2_412_000_000 + Double(channel - 1) * 5_000_000
        case .ghz5:
            guard (36...64).contains(channel)
                    || (100...144).contains(channel)
                    || (149...165).contains(channel) else { return nil }
            return 5_000_000_000 + Double(channel) * 5_000_000
        case .ghz6:
            guard (1...233).contains(channel) else { return nil }
            return 5_950_000_000 + Double(channel) * 5_000_000
        case .other:
            return nil
        }
    }

    static func tuningWidth(channelWidthMHz: Int, maxSampleRate: Double) -> Double {
        guard maxSampleRate > 0 else { return 0 }
        return min(max(Double(channelWidthMHz) * 1_000_000, 1_000_000), maxSampleRate)
    }

    static func channels(for band: WiFiBand) -> [WiFiChannel] {
        switch band {
        case .ghz2:
            return (1...14).compactMap { number in
                centerFrequency(band: band, channel: number).map {
                    WiFiChannel(band: band, number: number, centerFrequency: $0)
                }
            }
        case .ghz5:
            let numbers = Array(stride(from: 36, through: 64, by: 4))
                + Array(stride(from: 100, through: 144, by: 4))
                + Array(stride(from: 149, through: 165, by: 4))
            return numbers.compactMap { number in
                centerFrequency(band: band, channel: number).map {
                    WiFiChannel(band: band, number: number, centerFrequency: $0)
                }
            }
        case .ghz6:
            return stride(from: 1, through: 233, by: 4).compactMap { number in
                centerFrequency(band: band, channel: number).map {
                    WiFiChannel(band: band, number: number, centerFrequency: $0)
                }
            }
        case .other:
            return []
        }
    }
}

struct WiFiNetwork: Identifiable, Sendable, Equatable {
    var ssid: String?
    var bssid: String?
    var rssi: Int
    var band: WiFiBand
    var channelNumber: Int
    var channelWidthMHz: Int
    var centerFrequency: Double
    var security: String
    var isOpen: Bool
    var countryCode: String?
    var lastSeen: Date

    var id: String {
        if let bssid { return bssid }
        return "\(ssid ?? "network")-\(channelNumber)-\(rssi)"
    }

    var name: String {
        if let ssid, !ssid.isEmpty { return ssid }
        return "Name unavailable"
    }

    var bssidLabel: String {
        bssid ?? "BSSID unavailable"
    }

    var channelLabel: String {
        guard channelNumber > 0 else { return "channel unknown" }
        return "ch \(channelNumber) · \(channelWidthMHz) MHz"
    }
}

/// Reads the Mac's Wi-Fi interface through CoreWLAN. It asks macOS for nearby
/// access points and never puts the interface into monitor mode or captures raw
/// frames.
@MainActor
final class WiFiModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var networks: [WiFiNetwork] = []
    @Published private(set) var scanning = false
    @Published private(set) var interfaceName = "Wi-Fi"
    @Published private(set) var interfacePowered = false
    @Published private(set) var currentSSID: String?
    @Published private(set) var lastScan: Date?
    @Published private(set) var locationStatus: CLAuthorizationStatus = .notDetermined
    @Published var lastError: String?
    @Published var bandFilter: WiFiBand?
    @Published var query = ""

    private let locationManager = CLLocationManager()
    private var activated = false
    private var scanGeneration = UUID()

    override init() {
        super.init()
        locationManager.delegate = self
        locationStatus = locationManager.authorizationStatus
    }

    var namesAvailable: Bool {
        locationStatus == .authorizedAlways
    }

    var locationHint: String? {
        switch locationStatus {
        case .notDetermined:
            return "macOS hides Wi-Fi names and BSSIDs until macRF has Location access. Grant it, then scan again."
        case .denied:
            return "Location access is off. macOS hides Wi-Fi names and BSSIDs. Enable it for macRF, then scan again."
        case .restricted:
            return "Location access is restricted by this Mac; network names and BSSIDs will stay unavailable."
        default:
            return nil
        }
    }

    var visibleNetworks: [WiFiNetwork] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return networks.filter { network in
            if let bandFilter, network.band != bandFilter { return false }
            guard !needle.isEmpty else { return true }
            return network.name.lowercased().contains(needle)
                || network.bssidLabel.lowercased().contains(needle)
                || network.security.lowercased().contains(needle)
                || network.band.rawValue.lowercased().contains(needle)
        }
    }

    func count(for band: WiFiBand) -> Int {
        networks.filter { $0.band == band }.count
    }

    func activate() {
        guard !activated else { return }
        activated = true
        locationStatus = locationManager.authorizationStatus
        let client = CWWiFiClient.shared()
        if let interface = client.interface() {
            interfaceName = interface.interfaceName ?? "Wi-Fi"
            interfacePowered = interface.powerOn()
            currentSSID = interface.ssid()
        }
    }

    func requestLocationAccess() {
        guard locationStatus == .notDetermined else { return }
        locationManager.requestWhenInUseAuthorization()
    }

    func scan() {
        activate()
        guard !scanning else { return }
        if locationStatus == .notDetermined {
            requestLocationAccess()
        }
        let generation = UUID()
        scanGeneration = generation
        scanning = true
        lastError = nil

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let client = CWWiFiClient.shared()
            guard let interface = client.interface() else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.scanGeneration == generation else { return }
                    self.scanning = false
                    self.lastError = "This Mac has no Wi-Fi interface. Connect one, or use an SDR that covers the band."
                }
                return
            }
            let powered = interface.powerOn()
            let current = interface.ssid()
            let interfaceName = interface.interfaceName ?? "Wi-Fi"
            do {
                let found = try interface.scanForNetworks(withName: nil, includeHidden: true)
                let mapped = found.compactMap(WiFiNetwork.init(network:))
                    .sorted { lhs, rhs in
                        if lhs.band.order != rhs.band.order { return lhs.band.order < rhs.band.order }
                        if lhs.channelNumber != rhs.channelNumber { return lhs.channelNumber < rhs.channelNumber }
                        return lhs.rssi > rhs.rssi
                    }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.scanGeneration == generation else { return }
                    self.scanning = false
                    self.interfaceName = interfaceName
                    self.interfacePowered = powered
                    self.currentSSID = current
                    self.networks = mapped
                    self.lastScan = Date()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.scanGeneration == generation else { return }
                    self.scanning = false
                    self.interfacePowered = powered
                    self.lastError = "Wi-Fi scan failed: \(error.localizedDescription)"
                }
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.locationStatus = status
            if status == .authorizedAlways {
                // A first scan can complete before the user answers the
                // permission sheet; refresh once access is granted so names
                // and BSSIDs are filled in without another manual click.
                self.scan()
            }
        }
    }
}

private extension WiFiNetwork {
    init?(network: CWNetwork) {
        let channel = network.wlanChannel
        let band: WiFiBand
        switch channel?.channelBand {
        case .band2GHz: band = .ghz2
        case .band5GHz: band = .ghz5
        case .band6GHz: band = .ghz6
        default: band = .other
        }
        let number = channel?.channelNumber ?? 0
        let width = channel.map { WiFiModel.widthMHz($0.channelWidth) } ?? 20
        guard let center = WiFiChannelPlan.centerFrequency(band: band, channel: number) else {
            return nil
        }
        let open = network.supportsSecurity(.none)
        self.init(ssid: network.ssid,
                  bssid: network.bssid,
                  rssi: network.rssiValue,
                  band: band,
                  channelNumber: number,
                  channelWidthMHz: width,
                  centerFrequency: center,
                  security: WiFiModel.securityLabel(for: network),
                  isOpen: open,
                  countryCode: network.countryCode,
                  lastSeen: Date())
    }
}

extension WiFiModel {
    nonisolated fileprivate static func widthMHz(_ width: CWChannelWidth) -> Int {
        switch width {
        case .width20MHz: return 20
        case .width40MHz: return 40
        case .width80MHz: return 80
        case .width160MHz: return 160
        default: return 20
        }
    }

    nonisolated     fileprivate static func securityLabel(for network: CWNetwork) -> String {
        if network.supportsSecurity(.none) { return "Open" }
        if network.supportsSecurity(.OWE) { return "OWE" }
        if network.supportsSecurity(.wpa3Transition) { return "WPA2/WPA3" }
        if network.supportsSecurity(.wpa3Enterprise) { return "WPA3 Enterprise" }
        if network.supportsSecurity(.wpa3Personal) { return "WPA3" }
        if network.supportsSecurity(.wpa2Enterprise) { return "WPA2 Enterprise" }
        if network.supportsSecurity(.wpa2Personal) { return "WPA2" }
        if network.supportsSecurity(.wpaPersonal) { return "WPA" }
        if network.supportsSecurity(.WEP) { return "WEP" }
        return "Protected"
    }
}
