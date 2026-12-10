import SwiftUI
import AppKit
import SDRKit

struct BluetoothView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        BluetoothDashboard(bluetooth: model.bluetooth,
                           tune: { model.tuneBluetooth(channel: $0) })
            .onAppear { model.bluetooth.activate() }
    }
}

struct BluetoothDashboard: View {
    @ObservedObject var bluetooth: BluetoothModel
    var tune: (BLEChannel) -> Void

    @State private var tool: BluetoothTool = .channels

    var body: some View {
        HStack(spacing: 14) {
            leftColumn
                .frame(width: 334)
            middleColumn
                .frame(maxWidth: .infinity)
            rightColumn
                .frame(width: 372)
        }
        .padding(16)
        .background(Palette.background)
    }

    // MARK: - Left column

    private var leftColumn: some View {
        VStack(spacing: 12) {
            Panel("Bluetooth LE", subtitle: "\(bluetooth.devices.count) nearby") {
                VStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(stateColor)
                            .frame(width: 6, height: 6)
                        Text(bluetooth.stateLabel)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                        Spacer()
                        Button(bluetooth.isScanning ? "Stop" : "Scan") {
                            bluetooth.toggleScan()
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }

                    TextField("Filter name, UUID, service", text: $bluetooth.filter)
                        .textFieldStyle(.plain)
                        .font(.system(size: 9, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(Palette.panelRaised)
                        .clipShape(RoundedRectangle(cornerRadius: 5))

                    Divider().overlay(Palette.stroke)

                    if bluetooth.visibleDevices.isEmpty {
                        VStack(spacing: 7) {
                            Image(systemName: "wave.3.right")
                                .font(.system(size: 22))
                                .foregroundStyle(Palette.muted.opacity(0.4))
                            Text(bluetooth.isScanning
                                 ? "Listening for advertisements…"
                                 : "Scan to discover BLE devices, beacons and sensors.")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(bluetooth.visibleDevices) { device in
                                    Button {
                                        bluetooth.select(device.id)
                                    } label: {
                                        BLEDeviceRow(device: device,
                                                     selected: bluetooth.selectedID == device.id)
                                    }
                                    .buttonStyle(.plain)
                                    Divider().overlay(Palette.stroke.opacity(0.35))
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)

            Panel("Classic Bluetooth", subtitle: "\(bluetooth.classicDevices.count) devices") {
                VStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Button(bluetooth.classicScanning ? "Stop inquiry" : "Inquire") {
                            if bluetooth.classicScanning {
                                bluetooth.stopClassicInquiry()
                            } else {
                                bluetooth.startClassicInquiry()
                            }
                        }
                        .controlSize(.small)
                        Button("Paired") { bluetooth.refreshPairedDevices() }
                            .controlSize(.small)
                        Spacer()
                    }

                    if bluetooth.classicDevices.isEmpty {
                        Text("Classic inquiry finds headsets, keyboards, speakers and hands-free units. Paired devices are listed without an inquiry.")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(bluetooth.classicDevices) { device in
                                    ClassicDeviceRow(device: device,
                                                     connect: { bluetooth.connectClassic(device.address) },
                                                     disconnect: { bluetooth.disconnectClassic(device.address) })
                                    Divider().overlay(Palette.stroke.opacity(0.35))
                                }
                            }
                        }
                    }
                }
            }
            .frame(height: 228)
        }
    }

    private var stateColor: Color {
        switch bluetooth.managerState {
        case .poweredOn: return Palette.accent
        case .unauthorized, .unsupported: return Palette.danger
        default: return Palette.amber
        }
    }

    // MARK: - Middle column

    private var middleColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let device = bluetooth.selectedDevice {
                    deviceSummary(device)
                    signalPanel(device)
                    advertisementPanel(device)
                    gattPanel(device)
                    logPanel
                } else {
                    Panel("Bluetooth inspector") {
                        VStack(spacing: 10) {
                            Image(systemName: "wave.3.right")
                                .font(.system(size: 30))
                                .foregroundStyle(Palette.muted.opacity(0.35))
                            Text("Select a nearby device to inspect its advertisements, beacon frames and GATT services.")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .multilineTextAlignment(.center)
                            if bluetooth.managerState == .poweredOff {
                                Text("Turn Bluetooth on in Control Centre, then press Scan.")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.amber)
                            }
                            if bluetooth.managerState == .unauthorized {
                                Button("Open Bluetooth privacy settings") {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .controlSize(.small)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }

                    Panel("What this scans") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("BLE advertisements carry local names, service UUIDs, manufacturer data, TX power and beacon frames. macRF decodes all of it and keeps a live RSSI history.")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.muted)
                            Text("GATT browsing reads services and characteristics after you explicitly connect. Connection is never automatic.")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
        }
    }

    private func deviceSummary(_ device: BLEDevice) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(device.name)
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(Palette.text)
                                .lineLimit(1)
                            if device.advertisement.isBeacon {
                                BTBadge(text: "BEACON", color: Palette.magenta)
                            }
                            if device.isConnected {
                                BTBadge(text: "LINKED", color: Palette.accent)
                            }
                        }
                        Text(device.identifier)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .textSelection(.enabled)
                        HStack(spacing: 12) {
                            if let tx = device.effectiveTXPower {
                                Text("TX @ 1 m \(tx) dBm")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                            }
                            if let appearance = device.advertisement.appearanceName {
                                Text(appearance)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                            }
                            if let company = device.advertisement.companyName {
                                Text(company)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(device.rssi) dBm")
                            .font(.system(size: 22, weight: .medium, design: .monospaced))
                            .foregroundStyle(signalColor(device.rssi))
                        if let distance = device.distance {
                            Text(String(format: "≈ %.1f m", distance))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Palette.text.opacity(0.8))
                        } else {
                            Text("TX power unknown")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                        }
                        if let zone = device.proximity {
                            Text(zone.guidance)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button(device.isConnected ? "Disconnect" : "Connect") {
                        if device.isConnected {
                            bluetooth.disconnect()
                        } else {
                            bluetooth.connect(device.id)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Read RSSI") { bluetooth.readRSSI() }
                        .controlSize(.small)
                        .disabled(!device.isConnected)

                    Button("Copy UUID") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(device.identifier, forType: .string)
                    }
                    .controlSize(.small)

                    Spacer()

                    Text(Format.relativeTime(device.lastSeen))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
            }
        }
    }

    private func signalPanel(_ device: BLEDevice) -> some View {
        Panel("Signal", subtitle: "\(device.history.samples.count) samples") {
            VStack(alignment: .leading, spacing: 10) {
                SignalHistoryChart(history: device.history)
                    .frame(height: 86)
                HStack(spacing: 20) {
                    StatPill(label: "Median", value: "\(device.history.median ?? device.rssi) dBm")
                    StatPill(label: "Peak", value: "\(device.history.maximum ?? device.rssi) dBm")
                    StatPill(label: "Floor", value: "\(device.history.minimum ?? device.rssi) dBm")
                    if let trend = device.history.trend {
                        StatPill(label: "Trend",
                                 value: String(format: "%+.1f dB/sample", trend),
                                 tint: trend > 0.4 ? Palette.accent : (trend < -0.4 ? Palette.amber : Palette.text))
                    }
                    Spacer()
                }
                BluetoothProximityMeter(distance: device.distance)
            }
        }
    }

    private func advertisementPanel(_ device: BLEDevice) -> some View {
        let advertisement = device.advertisement
        return Panel("Advertisement", subtitle: "\(advertisement.records.count) AD structures") {
            VStack(alignment: .leading, spacing: 7) {
                BLEInfoRow(label: "Local name", value: advertisement.localName ?? "—")
                BLEInfoRow(label: "Flags", value: advertisement.flags?.labels.joined(separator: ", ") ?? "—")
                BLEInfoRow(label: "TX power", value: advertisement.txPower.map { "\($0) dBm" } ?? "—")
                BLEInfoRow(label: "Appearance",
                           value: advertisement.appearance.map {
                               String(format: "0x%04X", $0) + (advertisement.appearanceName.map { " · \($0)" } ?? "")
                           } ?? "—")
                BLEInfoRow(label: "Connectable", value: device.connectable ? "Yes" : "No")

                if let companyID = advertisement.companyID {
                    BLEInfoRow(label: "Company",
                               value: advertisement.companyName ?? String(format: "0x%04X", companyID))
                }
                if let payload = advertisement.manufacturerPayload, !payload.isEmpty {
                    BLEInfoRow(label: "Manufacturer data", value: BLEHex.string(payload))
                }

                if !advertisement.serviceUUIDs.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("SERVICES")
                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 4)],
                                  alignment: .leading, spacing: 4) {
                            ForEach(advertisement.serviceUUIDs, id: \.self) { uuid in
                                Text(BluetoothNames.service(uuid).map { "\($0) · \(uuid)" } ?? uuid)
                                    .font(.system(size: 8, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(Palette.panelRaised)
                                    .clipShape(Capsule())
                                    .foregroundStyle(Palette.text.opacity(0.85))
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                if !advertisement.serviceData.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("SERVICE DATA")
                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                        ForEach(Array(advertisement.serviceData.keys).sorted(), id: \.self) { key in
                            let data = advertisement.serviceData[key] ?? Data()
                            BLEInfoRow(label: BluetoothNames.service(key) ?? key,
                                       value: BLEHex.string(data))
                        }
                    }
                }

                if let beacon = advertisement.beacon {
                    BeaconDetailView(beacon: beacon)
                }

                DisclosureGroup("Raw advertising data") {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(BLEHex.string(advertisement.rawData))
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Palette.accent)
                            .textSelection(.enabled)
                        ForEach(Array(advertisement.records.enumerated()), id: \.offset) { _, record in
                            HStack(alignment: .top, spacing: 8) {
                                Text(record.name)
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                    .frame(width: 170, alignment: .leading)
                                Text(record.hex)
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Palette.text.opacity(0.8))
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.muted)
            }
        }
    }

    private func gattPanel(_ device: BLEDevice) -> some View {
        Panel("GATT services", subtitle: bluetooth.connectedID == device.id
              ? "\(bluetooth.services.count) discovered" : "not connected") {
            if bluetooth.connectedID != device.id {
                Text("Connect to browse services, read characteristic values and subscribe to notifications.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else if bluetooth.services.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "hourglass")
                        .foregroundStyle(Palette.amber)
                    Text("Discovering services…")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
                .padding(.vertical, 8)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(bluetooth.services) { service in
                        GATTServiceView(service: service,
                                        read: { bluetooth.read($0) },
                                        setNotify: { bluetooth.setNotify($0, enabled: $1) })
                    }
                }
            }
        }
    }

    private var logPanel: some View {
        Panel("Session", subtitle: "\(bluetooth.log.count) events") {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(bluetooth.log.prefix(6).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Right column

    private var rightColumn: some View {
        VStack(spacing: 12) {
            Panel("Bluetooth tools") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("", selection: $tool) {
                        ForEach(BluetoothTool.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)

                    Divider().overlay(Palette.stroke)

                    switch tool {
                    case .channels:
                        BLEChannelToolView(tune: tune)
                    case .decoder:
                        BLEDecoderToolView()
                    case .address:
                        BLEAddressToolView()
                    case .range:
                        BLERangeToolView()
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxHeight: .infinity)

            Panel("Notes") {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Classic inquiry uses the system Bluetooth controller and may interrupt audio briefly.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                    Text("BLE addresses are hidden by macOS; a per-host UUID identifies a peripheral instead.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 372)
        }
    }

    private func signalColor(_ rssi: Int) -> Color {
        if rssi > -60 { return Palette.accent }
        if rssi > -78 { return Palette.amber }
        return Palette.danger
    }
}

// MARK: - List rows

struct BLEDeviceRow: View {
    var device: BLEDevice
    var selected: Bool

    var body: some View {
        HStack(spacing: 9) {
            BluetoothSignalBars(rssi: device.rssi)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(device.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    if device.advertisement.isBeacon {
                        BTBadge(text: "BCN", color: Palette.magenta)
                    }
                    if device.isConnected {
                        BTBadge(text: "LINK", color: Palette.accent)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(device.rssi)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.text.opacity(0.85))
                Text(Format.relativeTime(device.lastSeen))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.7))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(selected ? Palette.panelRaised : Color.clear)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        var parts: [String] = [String(device.identifier.prefix(8))]
        if let company = device.advertisement.companyName { parts.append(company) }
        if let service = device.advertisement.serviceUUIDs.first {
            parts.append(BluetoothNames.service(service) ?? service)
        }
        return parts.joined(separator: " · ")
    }
}

struct ClassicDeviceRow: View {
    var device: ClassicDeviceInfo
    var connect: () -> Void
    var disconnect: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: device.isConnected ? "link.circle.fill" : "dot.radiowaves.right")
                .font(.system(size: 11))
                .foregroundStyle(device.isConnected ? Palette.accent : Palette.muted)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text("\(device.address)\(device.isPaired ? " · paired" : "")\(device.rssi.map { " · \($0) dBm" } ?? "")")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(device.isConnected ? "Close" : "Open") {
                device.isConnected ? disconnect() : connect()
            }
            .controlSize(.mini)
        }
        .padding(.vertical, 5)
    }
}

// MARK: - Beacon detail

struct BeaconDetailView: View {
    var beacon: BLEBeacon

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("BEACON FRAME")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.magenta)
                Spacer()
                Text(beacon.kind.title)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.magenta)
            }
            if let uuid = beacon.proximityUUID { BLEInfoRow(label: "UUID", value: uuid) }
            if let major = beacon.major { BLEInfoRow(label: "Major", value: "\(major)") }
            if let minor = beacon.minor { BLEInfoRow(label: "Minor", value: "\(minor)") }
            if let measured = beacon.measuredPower { BLEInfoRow(label: "Measured power", value: "\(measured) dBm") }
            if let url = beacon.url { BLEInfoRow(label: "URL", value: url) }
            if let namespace = beacon.namespace { BLEInfoRow(label: "Namespace", value: namespace) }
            if let instance = beacon.instance { BLEInfoRow(label: "Instance", value: instance) }
            if let battery = beacon.batteryMillivolts { BLEInfoRow(label: "Battery", value: "\(battery) mV") }
            if let temperature = beacon.temperatureCelsius {
                BLEInfoRow(label: "Temperature", value: String(format: "%.2f °C", temperature))
            }
            if let count = beacon.advertisementCount { BLEInfoRow(label: "Advertisements", value: "\(count)") }
            if let seconds = beacon.secondsSinceBoot { BLEInfoRow(label: "Uptime", value: "\(seconds) s") }
            if let identifier = beacon.identifier { BLEInfoRow(label: "Identifier", value: identifier) }
        }
        .padding(9)
        .background(Palette.panelRaised.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }
}

// MARK: - GATT

struct GATTServiceView: View {
    var service: BLEServiceInfo
    var read: (String) -> Void
    var setNotify: (String, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 9))
                    .foregroundStyle(Palette.accent)
                Text(service.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.text)
                Text(service.uuid)
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                Spacer()
                Text("\(service.characteristics.count)")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            if service.characteristics.isEmpty {
                Text("No characteristics reported yet.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 16)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(service.characteristics) { characteristic in
                        GATTCharacteristicRow(characteristic: characteristic,
                                              read: { read(characteristic.id) },
                                              toggleNotify: {
                                                  setNotify(characteristic.id, !characteristic.isNotifying)
                                              })
                    }
                }
                .padding(.leading, 16)
            }
        }
        .padding(9)
        .background(Palette.background.opacity(0.4))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.stroke.opacity(0.7), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }
}

struct GATTCharacteristicRow: View {
    var characteristic: BLECharacteristicInfo
    var read: () -> Void
    var toggleNotify: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(characteristic.label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.text)
                Text(characteristic.uuid)
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                Spacer()
            }

            HStack(spacing: 3) {
                if characteristic.isReadable { BTPropertyTag(text: "READ") }
                if characteristic.isWritable { BTPropertyTag(text: "WRITE") }
                if characteristic.isNotifiable {
                    BTPropertyTag(text: characteristic.isNotifying ? "NOTIFY ON" : "NOTIFY",
                                  color: characteristic.isNotifying ? Palette.accent : Palette.muted)
                }
            }

            if let value = characteristic.value, !value.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    if let decoded = BLEGATT.decodeValue(uuid: characteristic.uuid, data: value) {
                        Text(decoded)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.accent)
                    }
                    Text(BLEHex.string(value))
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .textSelection(.enabled)
                    if BLEHex.isPrintable(value) {
                        Text("\"\(BLEHex.ascii(value))\"")
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Palette.text.opacity(0.75))
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.panelRaised.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 5))
            }

            HStack(spacing: 6) {
                Button("Read") { read() }
                    .controlSize(.mini)
                    .disabled(!characteristic.isReadable)
                Button(characteristic.isNotifying ? "Unsubscribe" : "Notify") { toggleNotify() }
                    .controlSize(.mini)
                    .disabled(!characteristic.isNotifiable)
            }
        }
        .padding(7)
        .background(Palette.panelRaised.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Small shared views

struct BLEInfoRow: View {
    var label: String
    var value: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(Palette.muted)
                .frame(width: 108, alignment: .leading)
            Text(value)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.text.opacity(0.85))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

struct BTBadge: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 7, weight: .bold, design: .monospaced))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

struct BTPropertyTag: View {
    var text: String
    var color: Color = Palette.muted

    var body: some View {
        Text(text)
            .font(.system(size: 7, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Palette.panelRaised)
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

struct BluetoothSignalBars: View {
    var rssi: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(rssi > threshold(index) ? color : Palette.stroke)
                    .frame(width: 3, height: CGFloat(5 + index * 3))
            }
        }
        .frame(width: 20, alignment: .leading)
    }

    private func threshold(_ index: Int) -> Int {
        [-92, -82, -70, -58][index]
    }

    private var color: Color {
        if rssi > -60 { return Palette.accent }
        if rssi > -78 { return Palette.amber }
        return Palette.danger
    }
}

struct SignalHistoryChart: View {
    var history: RSSIHistory

    var body: some View {
        Canvas { context, size in
            guard history.samples.count > 1 else {
                let text = Text("Signal history builds as advertisements arrive")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(Palette.muted)
                context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }

            var grid = Path()
            for row in 0...3 {
                let y = size.height * CGFloat(row) / 3
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(Palette.stroke.opacity(0.45)), lineWidth: 0.5)

            var path = Path()
            let samples = history.samples
            for (index, sample) in samples.enumerated() {
                let x = CGFloat(index) / CGFloat(max(samples.count - 1, 1)) * size.width
                let normalized = min(max((Double(sample) + 100.0) / 70.0, 0.0), 1.0)
                let y = size.height - CGFloat(normalized) * size.height
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }

            var fill = path
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            context.fill(fill, with: .linearGradient(
                Gradient(colors: [Palette.blue.opacity(0.28), Palette.blue.opacity(0.02)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            ))
            context.stroke(path, with: .color(Palette.blue), lineWidth: 1.2)
        }
        .background(Palette.background.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct BluetoothProximityMeter: View {
    var distance: Double?

    private var zone: BLEProximity.Zone? {
        distance.map { BLEProximity.zone(distance: $0) }
    }

    private var activeSegments: Int {
        switch zone {
        case .immediate: return 20
        case .near: return 14
        case .far: return 8
        case .distant: return 3
        case .none: return 0
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                ForEach(0..<20, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(index < activeSegments ? tint : Palette.stroke)
                        .frame(height: 7)
                }
            }
            HStack {
                Text("0.5 m")
                Spacer()
                Text("2 m")
                Spacer()
                Text("10 m+")
            }
            .font(.system(size: 7, design: .monospaced))
            .foregroundStyle(Palette.muted.opacity(0.7))
        }
    }

    private var tint: Color {
        switch zone {
        case .immediate: return Palette.accent
        case .near: return Palette.blue
        case .far: return Palette.amber
        default: return Palette.danger
        }
    }
}
