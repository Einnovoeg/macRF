import SwiftUI
import SDRKit

/// rtl_433 device decoding. The table is filled only by JSON the helper
/// process prints; with no binary, no radio or no frames it says so instead of
/// showing sample devices.
struct ISMView: View {
    @EnvironmentObject private var model: AppModel
    @State private var expanded: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                controls
                statusPanel
                HStack(alignment: .top, spacing: 14) {
                    Panel("Decoded devices",
                          subtitle: "\(model.ismDevices.count) device(s) · \(model.ismFrameCount) frame(s)") {
                        deviceTable
                    }
                    .frame(maxWidth: .infinity)
                    howItRuns
                        .frame(width: 340)
                }
            }
            .padding(16)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("ISM DEVICES")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(Palette.muted)
                Text("rtl_433 decodes weather stations, remotes, tyre sensors, doorbells and meters.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.8))
            }

            Spacer()

            Picker("Band", selection: Binding(
                get: { model.ismBand },
                set: { model.selectISMBand($0) }
            )) {
                ForEach(ISMBand.all) { band in
                    Text(band.name).tag(band)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 400)

            Button(model.ismRunning ? "Stop rtl_433" : "Run rtl_433") {
                model.ismRunning ? model.stopISM() : model.runISM()
            }
            .buttonStyle(.borderedProminent)
            .tint(model.ismRunning ? Palette.amber : Palette.accent)
            .controlSize(.small)
            .disabled(!model.ismRunning && model.selectedDevice == nil)

            Button("Clear") { model.clearISM() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.ismDevices.isEmpty && model.ismLog.isEmpty)
        }
    }

    private var statusPanel: some View {
        Panel("Status") {
            HStack(alignment: .top, spacing: 30) {
                StatPill(label: "Band",
                         value: model.ismBand.name,
                         tint: Palette.accent)
                StatPill(label: "Radio",
                         value: model.selectedDevice?.displayName ?? "none",
                         tint: model.selectedDevice == nil ? Palette.muted : Palette.text)
                StatPill(label: "rtl_433",
                         value: model.rtl433Installed ? "installed" : "missing",
                         tint: model.rtl433Installed ? Palette.text : Palette.danger)
                StatPill(label: "Inputs",
                         value: inputsSummary,
                         tint: Palette.text)
                StatPill(label: "State",
                         value: stateLabel,
                         tint: stateTint)
                Spacer()
            }
        }
    }

    private var stateLabel: String {
        if model.ismRunning { return "decoding" }
        if model.ismError != nil { return "error" }
        if !model.rtl433Installed { return "no helper" }
        return "idle"
    }

    private var stateTint: Color {
        if model.ismRunning { return Palette.accent }
        if model.ismError != nil { return Palette.danger }
        return Palette.muted
    }

    /// The compiled inputs from rtl_433's banner: "file rtl_tcp RTL-SDR".
    private var inputsSummary: String {
        guard let range = model.rtl433Banner.range(of: "inputs ") else {
            return model.rtl433Installed ? "unknown" : "—"
        }
        let inputs = model.rtl433Banner[range.upperBound...]
            .replacingOccurrences(of: "with TLS", with: "")
            .trimmingCharacters(in: .whitespaces)
        return inputs.isEmpty ? "unknown" : inputs
    }

    // MARK: - Table

    @ViewBuilder
    private var deviceTable: some View {
        if model.ismDevices.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 0) {
                headerRow
                Divider().overlay(Palette.stroke)
                ForEach(model.ismDevices) { device in
                    deviceRow(device)
                    Divider().overlay(Palette.stroke.opacity(0.4))
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            header("Time", width: 62)
            header("Model", width: 140)
            header("ID", width: 78)
            header("Freq", width: 96)
            header("RSSI", width: 48)
            header("SNR", width: 48)
            header("Mod", width: 42)
            header("Fields", width: nil)
            header("Hits", width: 34)
        }
        .padding(.vertical, 6)
    }

    private func header(_ text: String, width: CGFloat?) -> some View {
        Text(text.uppercased())
            .font(.system(size: 8, weight: .semibold, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(Palette.muted)
            .frame(width: width, alignment: .leading)
    }

    private func deviceRow(_ device: ISMDevice) -> some View {
        Button {
            expanded = expanded == device.id ? nil : device.id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    cell(device.lastSeen.formatted(date: .omitted, time: .standard), width: 62)
                    cell(device.model, width: 140, tint: Palette.text)
                    cell(device.deviceID.isEmpty ? "—" : device.deviceID, width: 78)
                    cell(device.frequency.map { String(format: "%.3f MHz", $0 / 1e6) } ?? "—", width: 96)
                    cell(device.rssi.map { String(format: "%.1f", $0) } ?? "—", width: 48)
                    cell(device.snr.map { String(format: "%.1f", $0) } ?? "—", width: 48)
                    cell(device.modulation ?? "—", width: 42)
                    cell(summary(device), width: nil)
                    Text("×\(device.hits)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 34, alignment: .trailing)
                }
                if expanded == device.id {
                    Text(device.fields.map { "\($0.name)=\($0.value)" }.joined(separator: "   "))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 2)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cell(_ text: String, width: CGFloat?, tint: Color = Palette.muted) -> some View {
        Text(text)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(tint)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: width, alignment: .leading)
    }

    private func summary(_ device: ISMDevice) -> String {
        let parts = device.fields.prefix(3).map { "\($0.name)=\($0.value)" }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    // MARK: - Honest empty state

    private var emptyState: some View {
        let state = emptyStateText
        return VStack(spacing: 10) {
            Image(systemName: state.symbol)
                .font(.system(size: 26))
                .foregroundStyle(Palette.muted.opacity(0.8))
            Text(state.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text(state.detail)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460)
            if !model.rtl433Installed {
                Text(ExternalToolSettings.rtl433Install)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.accent)
                    .textSelection(.enabled)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Palette.panelRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 250)
        .padding(18)
    }

    private var emptyStateText: (title: String, detail: String, symbol: String) {
        if !model.rtl433Installed {
            return ("rtl_433 is not installed",
                    "Install it with the command below, or set its path in Settings → External decoders. macRF shows no devices it did not decode.",
                    "questionmark.folder")
        }
        if model.selectedDevice == nil {
            return ("No radio selected",
                    "Connect an SDR and choose it in the toolbar. rtl_433 opens the radio itself, so macRF's own receiver stays stopped.",
                    "antenna.radiowaves.left.and.right")
        }
        if let error = model.ismError {
            return ("rtl_433 could not run", error, "exclamationmark.triangle")
        }
        if model.ismRunning {
            return ("Listening on \(model.ismBand.name)",
                    "rtl_433 is running and owns the radio. No device has been decoded yet; this table only shows frames it actually prints. A quiet band or a short antenna is the usual reason — try another profile or move the antenna.",
                    "dot.radiowaves.left.and.right")
        }
        return ("Not decoding",
                "Choose an ISM band and press Run rtl_433. A device appears only after rtl_433 prints a frame for it.",
                "sensor.tag.radiowaves.forward")
    }

    // MARK: - Side panel

    private var howItRuns: some View {
        Panel("How this runs") {
            VStack(alignment: .leading, spacing: 9) {
                labelled("Binary", model.externalTools.rtl433Path)
                if !model.rtl433Banner.isEmpty {
                    labelled("Banner", model.rtl433Banner)
                }
                if model.rtl433Installed && !inputsSummary.lowercased().contains("soapy") {
                    Text("This build has no SoapySDR input, so it can open RTL-SDR, file and rtl_tcp radios only. A HackRF needs an rtl_433 built with SoapySDR; macRF reports that instead of opening the wrong radio.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("The helper takes exclusive control of the radio. Every row above is a JSON frame rtl_433 printed; nothing is generated by macRF.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if let error = model.ismError {
                    Text(error)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.danger)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider().overlay(Palette.stroke)
                Text("HELPER OUTPUT")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(Palette.muted)
                if model.ismLog.isEmpty {
                    Text("stdout and stderr appear here verbatim.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(model.ismLog.prefix(10).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(line.hasPrefix("stderr:") ? Palette.amber : Palette.muted)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 130)
                }
            }
        }
    }

    private func labelled(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(Palette.muted)
            Text(value)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
