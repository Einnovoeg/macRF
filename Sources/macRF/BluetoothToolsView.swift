import SwiftUI
import SDRKit

enum BluetoothTool: String, CaseIterable, Identifiable {
    case channels
    case decoder
    case address
    case range

    var id: String { rawValue }

    var title: String {
        switch self {
        case .channels: return "Channels"
        case .decoder: return "Decoder"
        case .address: return "Address"
        case .range: return "Range"
        }
    }
}

// MARK: - Channel map and SDR tuning

struct BLEChannelToolView: View {
    var tune: (BLEChannel) -> Void

    @State private var selected: BLEChannel?

    private let columns = Array(repeating: GridItem(.fixed(37), spacing: 3), count: 7)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                Text("ADVERTISING CHANNELS")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.muted)

                ForEach(BLEChannelPlan.advertisingChannels) { channel in
                    HStack(spacing: 8) {
                        Text("\(channel.index)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(Palette.magenta)
                            .frame(width: 24, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Format.frequency(channel.frequency))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(Palette.text)
                            Text("Primary advertising · 1 Msym/s GFSK")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button("Tune") {
                            selected = channel
                            tune(channel)
                        }
                        .controlSize(.mini)
                    }
                    .padding(7)
                    .background(selected?.index == channel.index ? Palette.panelRaised : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                Divider().overlay(Palette.stroke)

                Text("DATA CHANNELS")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.muted)

                LazyVGrid(columns: columns, spacing: 3) {
                    ForEach(BLEChannelPlan.dataChannels) { channel in
                        Button {
                            selected = channel
                            tune(channel)
                        } label: {
                            Text("\(channel.index)")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(selected?.index == channel.index
                                                 ? Palette.background : Palette.text.opacity(0.8))
                                .frame(width: 37, height: 24)
                                .background(selected?.index == channel.index
                                            ? Palette.accent : Palette.panelRaised)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help("\(channel.label) · \(Format.frequency(channel.frequency))")
                    }
                }

                if let selected {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(selected.label) · \(Format.frequency(selected.frequency))")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.accent)
                        Text(selected.kind == .advertising
                             ? "Advertising occurs on channels 37–39; a scanner listens on all three."
                             : "Data channels are used after a connection is established and hop every connection event.")
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.background.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }

                Text("Tuning the SDR here shows channel occupancy and interference. Over-the-air BLE packet capture needs a sniffer with the right firmware; CoreBluetooth gives macRF the decoded advertisements instead.")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)

                Text("Channel plan: 37 = 2402 MHz, 38 = 2426 MHz, 39 = 2480 MHz. Data channels skip those frequencies.")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Raw advertisement / PDU decoder

struct BLEDecoderToolView: View {
    @State private var input = ""
    @State private var advertisement: BLEAdvertisement?
    @State private var pdu: BLEAdvertisingPDU?
    @State private var errorText: String?

    private static let iBeaconSample = "0201060B09576176656C656E677468020AC5"
        + "1AFF4C000215E2C56DB5DFFB48D2B060D0F5A71096E000010002C5"
    private static let eddystoneSample = "0E16AAFE10C5036578616D706C6507"
    private static let pduSample = "0009665544332211020106"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Paste advertising data or a de-whitened link-layer PDU as hex.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TextEditor(text: $input)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.text)
                    .frame(height: 92)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Palette.panelRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                HStack(spacing: 6) {
                    Button("Decode AD") { decodeAdvertisement() }
                        .controlSize(.mini)
                    Button("Decode PDU") { decodePDU() }
                        .controlSize(.mini)
                    Menu("Samples") {
                        Button("iBeacon") { load(Self.iBeaconSample) }
                        Button("Eddystone-URL") { load(Self.eddystoneSample) }
                        Button("ADV_IND PDU") { load(Self.pduSample) }
                    }
                    .controlSize(.mini)
                    .frame(width: 80)
                }

                if let errorText {
                    Text(errorText)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let advertisement {
                    decodedAdvertisement(advertisement)
                }

                if let pdu {
                    decodedPDU(pdu)
                }
            }
        }
    }

    private func load(_ value: String) {
        input = value
        decodeAdvertisement()
    }

    private func decodeAdvertisement() {
        pdu = nil
        guard let data = BLEHex.data(from: input), !data.isEmpty else {
            advertisement = nil
            errorText = "Enter an even number of hex digits."
            return
        }
        advertisement = BLEAdvertisementParser.parse(data)
        errorText = nil
    }

    private func decodePDU() {
        advertisement = nil
        guard let data = BLEHex.data(from: input), !data.isEmpty else {
            pdu = nil
            errorText = "Enter an even number of hex digits."
            return
        }
        guard let parsed = BLEAdvertisingPDU.parse(data) else {
            pdu = nil
            errorText = "This is not a complete PDU. The length byte must match the payload."
            return
        }
        pdu = parsed
        errorText = nil
        if !parsed.advertisingData.isEmpty {
            advertisement = BLEAdvertisementParser.parse(parsed.advertisingData)
        }
    }

    private func decodedAdvertisement(_ advertisement: BLEAdvertisement) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("AD STRUCTURES")
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.muted)
            BLEInfoRow(label: "Local name", value: advertisement.localName ?? "—")
            BLEInfoRow(label: "Flags", value: advertisement.flags?.labels.joined(separator: ", ") ?? "—")
            BLEInfoRow(label: "TX power", value: advertisement.txPower.map { "\($0) dBm" } ?? "—")
            BLEInfoRow(label: "Appearance", value: advertisement.appearanceName ?? "—")
            BLEInfoRow(label: "Services",
                       value: advertisement.serviceUUIDs.isEmpty
                        ? "—"
                        : advertisement.serviceUUIDs.map { BluetoothNames.serviceLabel($0) }.joined(separator: ", "))
            if let company = advertisement.companyName {
                BLEInfoRow(label: "Company", value: company)
            }
            if let beacon = advertisement.beacon {
                BeaconDetailView(beacon: beacon)
            }
            ForEach(Array(advertisement.records.enumerated()), id: \.offset) { _, record in
                HStack(alignment: .top, spacing: 7) {
                    Text(record.name)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 128, alignment: .leading)
                    Text(record.hex)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(Palette.text.opacity(0.8))
                        .textSelection(.enabled)
                }
            }
        }
        .padding(8)
        .background(Palette.background.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func decodedPDU(_ pdu: BLEAdvertisingPDU) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("LINK-LAYER PDU")
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.muted)
            BLEInfoRow(label: "Type", value: pdu.typeName)
            BLEInfoRow(label: "Payload length", value: "\(pdu.payloadLength) bytes")
            BLEInfoRow(label: "Advertiser",
                       value: pdu.advertiserAddress.map {
                           "\($0) · \(pdu.advertiserAddressKind?.rawValue ?? "address")"
                       } ?? "—")
            BLEInfoRow(label: "Target", value: pdu.targetAddress ?? "—")
            BLEInfoRow(label: "Tx address", value: pdu.txAddressRandom ? "Random" : "Public")
            BLEInfoRow(label: "CRC", value: pdu.crc.map { BLEHex.string($0) } ?? "not included")
            if !pdu.advertisingData.isEmpty {
                BLEInfoRow(label: "Advertising data", value: BLEHex.string(pdu.advertisingData))
            }
            if let control = pdu.controlData, !control.isEmpty {
                BLEInfoRow(label: "Control data", value: BLEHex.string(control))
            }
        }
        .padding(8)
        .background(Palette.background.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Address analyser

struct BLEAddressToolView: View {
    @State private var input = "C1:22:33:44:55:66"
    @State private var declaredPublic = false

    private var address: BLEAddress? {
        BLEAddress(string: input)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text("Classify a 48-bit Bluetooth address.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)

                TextField("AA:BB:CC:DD:EE:FF", text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                    .background(Palette.panelRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                Toggle("Link layer says this is a public address", isOn: $declaredPublic)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 9, design: .monospaced))

                if let address {
                    let kind = address.kind(declaredPublic: declaredPublic)
                    VStack(alignment: .leading, spacing: 5) {
                        BLEInfoRow(label: "Normalised", value: address.string)
                        BLEInfoRow(label: "Kind", value: kind.rawValue)
                        BLEInfoRow(label: "Top bits", value: address.topBits)
                        BLEInfoRow(label: "Prefix", value: address.prefix)
                        Text(kind.detail)
                            .font(.system(size: 9))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .background(Palette.background.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Text("Enter 12 hex digits, with or without separators.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.danger)
                }

                Text("Random addresses are private by design. A resolvable private address can only be linked across rotations with the peer's identity resolving key, which macRF does not have.")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Range estimator

struct BLERangeToolView: View {
    @State private var rssi = -67.0
    @State private var txPower = -59.0
    @State private var exponent = 2.0

    private var distance: Double {
        BLEProximity.distance(rssi: Int(rssi),
                              txPower: Int(txPower),
                              pathLossExponent: exponent)
    }

    private var zone: BLEProximity.Zone {
        BLEProximity.zone(distance: distance)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                LabeledSlider(title: "Measured RSSI",
                              value: $rssi,
                              range: -100 ... -20,
                              format: { String(format: "%.0f dBm", $0) })
                LabeledSlider(title: "TX power at 1 m",
                              value: $txPower,
                              range: -100 ... -20,
                              format: { String(format: "%.0f dBm", $0) })
                LabeledSlider(title: "Path loss exponent",
                              value: $exponent,
                              range: 1.5 ... 4.0,
                              format: { String(format: "%.1f", $0) })

                HStack(spacing: 18) {
                    StatPill(label: "Distance", value: String(format: "≈ %.1f m", distance),
                             tint: Palette.accent)
                    StatPill(label: "Zone", value: zone.rawValue)
                    Spacer()
                }

                BluetoothProximityMeter(distance: distance)

                Text("Free space is n = 2. Offices and homes are usually 2.5–3.5 because walls, bodies and furniture absorb 2.4 GHz energy. The estimate is useful for a zone, not for a tape measure.")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
