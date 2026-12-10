import SwiftUI
import AppKit
import SDRKit

// MARK: - Radios

struct DevicesView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CONNECTED RADIOS")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .tracking(1.6)
                            .foregroundStyle(Palette.muted)
                        Text("Capabilities come from the device description and are replaced by live SoapySDR ranges when a radio opens.")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    if !model.devices.isEmpty {
                        Picker("Active radio", selection: Binding(
                            get: { model.selectedDeviceID ?? "" },
                            set: { if !$0.isEmpty { model.selectDevice($0) } }
                        )) {
                            ForEach(model.devices) { device in
                                Text(device.displayName).tag(device.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 230)
                        .help("Radio that drives the tuner, waterfall and ISM decoder")
                    }
                    if let result = model.radioTestResult {
                        Text(result)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.accent)
                    }
                    Button("Test stream") { model.testSelectedRadio() }
                        .controlSize(.small)
                        .disabled(model.devices.isEmpty || model.isRunning)
                        .help("Open the selected radio and pull one second of IQ")
                    Button("Rescan") { model.refreshDevices() }
                        .controlSize(.small)
                }

                ForEach(model.devices) { device in
                    DeviceCard(device: device,
                               selected: model.selectedDeviceID == device.id,
                               secondary: model.secondaryDeviceID == device.id)
                    .onTapGesture { model.selectDevice(device.id) }
                }

                if let device = model.selectedDevice {
                    let readiness = model.rtl433Readiness(for: device)
                    Panel("ISM decoder readiness", subtitle: device.displayName) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: readiness.ready ? "checkmark.seal" : "exclamationmark.triangle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(readiness.ready ? Palette.accent : Palette.amber)
                                Text(readiness.title)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                Button("Open ISM devices") { model.select(.ism) }
                                    .controlSize(.small)
                            }
                            Text(readiness.detail)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if let command = readiness.command {
                                Text(command)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.accent)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }

                if !model.usbSDRs.isEmpty {
                    Panel("Attached over USB", subtitle: "\(model.usbSDRs.count) device(s)") {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(model.usbSDRs) { device in
                                HStack(spacing: 10) {
                                    Image(systemName: "cable.connector")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Palette.accent)
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(device.name)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(Palette.text)
                                        Text("\(device.vendor.displayName) · \(device.idString)")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(Palette.muted)
                                    }
                                    Spacer()
                                    if model.hasSoapyDriver(device.vendor) {
                                        Text("SoapySDR driver loaded")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(Palette.accent)
                                    } else {
                                        Text("brew install \(device.vendor.soapyModule)")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(Palette.amber)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                            Text("macRF talks to radios through SoapySDR. A device listed here without a loaded driver only needs its SoapySDR module; install it and press Rescan.")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Panel("SoapySDR", subtitle: model.soapyAvailable ? "runtime loaded" : "not installed") {
                    VStack(alignment: .leading, spacing: 7) {
                        if model.soapyAvailable {
                            Text(model.devices.isEmpty
                                 ? (model.usbSDRs.isEmpty
                                    ? "The runtime is loaded but no device enumerated. Connect a radio over USB and press Rescan."
                                    : "USB hardware is attached but no SoapySDR driver enumerated it. Install the module shown above, then press Rescan.")
                                 : "\(model.devices.count) device(s) enumerated with live ranges. Select one to make it the primary receiver.")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("macRF drives radios through SoapySDR; without it there is nothing to open.")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.muted)
                            Text("brew install soapysdr soapyhackrf   # or soapyrtlsdr, soapyairspy, soapysdrplay3")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Palette.accent)
                                .textSelection(.enabled)
                        }
                        if !model.soapyError.isEmpty {
                            Text(model.soapyError)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.amber)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Supported through SoapySDR: HackRF, RTL-SDR, Airspy, SDRplay, LimeSDR, PlutoSDR, USRP, Funcube and network radios.")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                    }
                }

                Panel("Second radio") {
                    HStack(spacing: 12) {
                        Picker("", selection: Binding(
                            get: { model.secondaryDeviceID ?? "" },
                            set: { model.secondaryDeviceID = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("None").tag("")
                            ForEach(model.devices) { device in
                                Text(device.displayName).tag(device.id)
                            }
                        }
                        .frame(width: 240)

                        Button(model.secondaryRunning ? "Stop ADS-B" : "Run ADS-B") {
                            model.toggleSecondary()
                        }
                        .controlSize(.small)

                        if model.secondaryRunning {
                            Text("Second radio is decoding 1090 MHz while the primary keeps its own task.")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.accent)
                        }
                        Spacer()
                    }
                }
            }
            .padding(16)
        }
    }
}

struct DeviceCard: View {
    var device: DeviceDescriptor
    var selected: Bool
    var secondary: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(device.displayName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.text)
                        if selected {
                            Text("PRIMARY")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Palette.accent.opacity(0.16))
                                .foregroundStyle(Palette.accent)
                                .clipShape(Capsule())
                        }
                        if secondary {
                            Text("SECOND RADIO")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Palette.blue.opacity(0.16))
                                .foregroundStyle(Palette.blue)
                                .clipShape(Capsule())
                        }
                    }
                    Text(device.detailLine)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                    Text("\(device.manufacturer) · \(device.product)\(device.usbVIDPID.map { " · USB \($0)" } ?? "")")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted.opacity(0.8))
                }
                Spacer()
                Text(device.capabilities.summary)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }

            HStack(spacing: 18) {
                StatPill(label: "RX range", value: rxText)
                StatPill(label: "Max rate", value: rateText)
                StatPill(label: "TX", value: txText,
                         tint: device.capabilities.canTransmit ? Palette.amber : Palette.muted)
                StatPill(label: "Gain", value: gainText)
                StatPill(label: "Duplex", value: device.capabilities.fullDuplex ? "full" : "half")
            }

            Text("Capabilities \(capabilitySourceText)")
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(Palette.muted.opacity(0.8))

            FlowChips(features: [.adsb, .aprs, .pocsag, .ais, .ism, .ook, .apt, .tv, .dab, .gps, .hf, .transmit],
                      capabilities: device.capabilities)
        }
        .padding(14)
        .background(Palette.panel)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(selected ? Palette.accent.opacity(0.6) : Palette.stroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var rxText: String {
        guard device.capabilities.isKnown else { return "not published" }
        return device.capabilities.rxRanges.map(\.display).joined(separator: " · ")
    }

    private var rateText: String {
        guard device.capabilities.isKnown else { return "unknown" }
        return Format.bandwidth(device.capabilities.maxSampleRate)
    }

    private var txText: String {
        guard device.capabilitySource != .unknown else { return "unknown" }
        return device.capabilities.canTransmit ? "yes" : "no"
    }

    private var gainText: String {
        let range = device.capabilities.gainRangeDB
        guard device.capabilitySource != .unknown, range.upperBound > range.lowerBound else {
            return "unknown"
        }
        return String(format: "%.0f–%.0f dB", range.lowerBound, range.upperBound)
    }

    private var capabilitySourceText: String {
        switch device.capabilitySource {
        case .publishedProfile: return "inferred from the published \(device.driver) profile"
        case .soapyObserved: return "reported by SoapySDR when this radio opened"
        case .unknown: return "unknown — no published profile matched; open the radio to query it"
        }
    }
}
