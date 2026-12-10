import SwiftUI
import AppKit
import SDRKit

struct WiFiView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var wifi: WiFiModel
    @State private var chartBand: WiFiBand = .ghz2

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                if let hint = model.wifi.locationHint {
                    locationNotice(hint)
                }

                HStack(alignment: .top, spacing: 14) {
                    surveySummary
                    sdrCoverage
                }

                channelOccupancy
                accessPointList

                Text("This is macOS CoreWLAN's access-point survey, not a monitor-mode capture. macRF does not inject frames or capture handshakes. Network names and BSSIDs require Location access; tuning an SDR to one of these channels shows RF energy only.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
        .onAppear { wifi.activate() }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("WI-FI SURVEY")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(Palette.muted)
                Text("CoreWLAN survey of 2.4, 5 and 6 GHz access points heard by the Mac.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            if model.wifi.scanning {
                ProgressView()
                    .controlSize(.small)
                    .padding(.trailing, 4)
            }
            Button(model.wifi.scanning ? "Scanning…" : "Scan Wi-Fi") {
                model.wifi.scan()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(model.wifi.scanning)
        }
    }

    private func locationNotice(_ hint: String) -> some View {
        Panel {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "location.slash")
                    .foregroundStyle(Palette.amber)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hint)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.text.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("CoreWLAN needs this permission for SSID and BSSID values. macRF does not request or store a location.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
                Spacer()
                if model.wifi.locationStatus == .notDetermined {
                    Button("Allow") { model.wifi.requestLocationAccess() }
                        .controlSize(.small)
                } else {
                    Button("Open Settings") { openLocationSettings() }
                        .controlSize(.small)
                }
            }
        }
    }

    private var surveySummary: some View {
        Panel("Survey", subtitle: model.wifi.interfaceName) {
            HStack(spacing: 22) {
                StatPill(label: "Access points", value: "\(model.wifi.networks.count)")
                StatPill(label: "2.4 GHz", value: "\(model.wifi.count(for: .ghz2))", tint: Palette.accent)
                StatPill(label: "5 GHz", value: "\(model.wifi.count(for: .ghz5))", tint: Palette.blue)
                StatPill(label: "6 GHz", value: "\(model.wifi.count(for: .ghz6))", tint: Palette.magenta)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.wifi.interfacePowered ? "interface on" : "interface off")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(model.wifi.interfacePowered ? Palette.accent : Palette.amber)
                    Text(model.wifi.lastScan.map { "scanned \(Format.relativeTime($0))" } ?? "not scanned")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
            }
            if let ssid = model.wifi.currentSSID {
                Text("Connected to \(ssid)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            if let error = model.wifi.lastError {
                Text(error)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var sdrCoverage: some View {
        Panel("SDR coverage", subtitle: model.selectedDevice?.displayName ?? "no radio selected") {
            if let device = model.selectedDevice {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 16) {
                        coveragePill(.ghz2, capabilities: device.capabilities)
                        coveragePill(.ghz5, capabilities: device.capabilities)
                        coveragePill(.ghz6, capabilities: device.capabilities)
                    }
                    Text(device.capabilities.isKnown
                         ? "Sample-rate ceiling \(Format.bandwidth(device.capabilities.maxSampleRate)); each SDR view is a slice no wider than that."
                         : "Capabilities are unknown until the radio is opened. macRF will not claim a band it cannot verify.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("The Mac's Wi-Fi scan works without an SDR. SDR tuning shows RF energy, not decoded 802.11 traffic.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("No SDR selected. The Wi-Fi survey still works through the Mac's own Wi-Fi interface.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 390)
    }

    private func coveragePill(_ band: WiFiBand, capabilities: DeviceCapabilities) -> some View {
        let covered = capabilities.isKnown && capabilities.canTune(band.representativeFrequency)
        return VStack(spacing: 4) {
            HStack(spacing: 5) {
                Circle()
                    .fill(covered ? Palette.accent : Palette.muted.opacity(0.35))
                    .frame(width: 5, height: 5)
                Text(band.rawValue)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(covered ? Palette.text : Palette.muted)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Palette.panelRaised)
            .clipShape(Capsule())
            .help(covered ? "This radio can tune this band" : "This radio cannot tune this band")

            if covered {
                Button("Tune SDR") { model.tuneWiFi(band: band) }
                    .controlSize(.mini)
                    .help("Tune a representative channel in \(band.rawValue) for an RF energy view")
            }
        }
    }

    private var channelOccupancy: some View {
        Panel("Channel occupancy", subtitle: "\(model.wifi.count(for: chartBand)) AP(s) · 20 MHz grid") {
            Picker("Band", selection: $chartBand) {
                ForEach([WiFiBand.ghz2, .ghz5, .ghz6], id: \.self) { band in
                    Text(band.rawValue).tag(band)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 280)

            let channels = WiFiChannelPlan.channels(for: chartBand)
            let counts = channels.map { channel in
                model.wifi.networks.filter {
                    $0.band == chartBand && $0.channelNumber == channel.number
                }.count
            }
            let maximum = max(counts.max() ?? 0, 1)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                    let count = counts[index]
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(count == 0 ? Palette.stroke : Palette.accent.opacity(0.85))
                            .frame(height: max(3, CGFloat(count) / CGFloat(maximum) * 78))
                        if shouldLabel(channel.number, band: chartBand, index: index) {
                            Text("\(channel.number)")
                                .font(.system(size: 7, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                        } else {
                            Text(" ").font(.system(size: 7, design: .monospaced))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .help("Channel \(channel.number) · \(Format.frequency(channel.centerFrequency)) · \(count) AP(s)")
                }
            }
            .frame(height: 98, alignment: .bottom)
            .padding(.top, 6)

            if counts.allSatisfy({ $0 == 0 }) {
                Text("No access points on this band yet. Scan again, or choose another band.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    private var accessPointList: some View {
        Panel("Access points", subtitle: "\(model.wifi.visibleNetworks.count) shown") {
            HStack(spacing: 8) {
                Picker("Band", selection: Binding(get: { model.wifi.bandFilter },
                                                  set: { model.wifi.bandFilter = $0 })) {
                    Text("All bands").tag(WiFiBand?.none)
                    ForEach(WiFiBand.allCases, id: \.self) { band in
                        Text(band.rawValue).tag(Optional(band))
                    }
                }
                .frame(width: 145)
                .controlSize(.small)

                TextField("Filter SSID, BSSID or security",
                          text: Binding(get: { model.wifi.query },
                                        set: { model.wifi.query = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 9, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(Palette.panelRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                Spacer()
            }

            if model.wifi.visibleNetworks.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 22))
                        .foregroundStyle(Palette.muted.opacity(0.4))
                    Text(model.wifi.scanning ? "Scanning for access points…" : "No access points match. Press Scan Wi-Fi.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                VStack(spacing: 0) {
                    ForEach(model.wifi.visibleNetworks) { network in
                        accessPointRow(network)
                        Divider().overlay(Palette.stroke.opacity(0.4))
                    }
                }
            }
        }
    }

    private func accessPointRow(_ network: WiFiNetwork) -> some View {
        HStack(spacing: 10) {
            Image(systemName: network.isOpen ? "wifi" : "lock.shield")
                .font(.system(size: 11))
                .foregroundStyle(network.isOpen ? Palette.amber : Palette.accent)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(network.name)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.text)
                Text(network.bssidLabel)
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(network.band.rawValue) · \(network.channelLabel)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.text.opacity(0.85))
                Text("\(network.rssi) dBm · \(network.security)")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            .frame(minWidth: 170, alignment: .trailing)

            if model.canTuneWiFi(network) {
                Button("Tune SDR") { model.tuneWiFi(network) }
                    .controlSize(.small)
                    .help("Tune the selected radio to this channel for an RF energy view")
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.muted.opacity(0.45))
                    .help("The selected radio cannot tune this band")
            }
        }
        .padding(.vertical, 5)
    }

    private func shouldLabel(_ channel: Int, band: WiFiBand, index: Int) -> Bool {
        switch band {
        case .ghz2: return true
        case .ghz5: return index % 4 == 0 || channel == 165
        case .ghz6: return index % 8 == 0
        case .other: return false
        }
    }

    private func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }
}
