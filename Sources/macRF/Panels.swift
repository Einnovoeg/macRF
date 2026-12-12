import SwiftUI
import AppKit
import SDRKit

// MARK: - Overview

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                Panel("Start with a task",
                      subtitle: "capability-aware entry points for the selected radio") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 174), spacing: 10)],
                              alignment: .leading,
                              spacing: 10) {
                        ForEach(SignalWorkflow.allCases) { workflow in
                            WorkflowCard(workflow: workflow)
                        }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    Panel("Live spectrum", subtitle: Format.bandwidth(model.spectrumSpan)) {
                        MiniSpectrum(bins: model.spectrum)
                            .frame(height: 110)
                        HStack(spacing: 14) {
                            StatPill(label: "Level", value: String(format: "%.0f dBFS", model.signalDBFS))
                            StatPill(label: "Mode", value: model.tuning.mode.displayName, tint: Palette.accent)
                            StatPill(label: "Aircraft", value: "\(model.aircraft.count)",
                                     tint: model.aircraft.isEmpty ? Palette.text : Palette.amber)
                        }
                    }
                    Panel("Capabilities", subtitle: model.selectedDevice?.displayName ?? "no radio") {
                        if model.selectedDevice == nil {
                            NoRadioPanel()
                        } else {
                            FlowChips(features: SignalWorkflow.allCases.map(\.feature),
                                      capabilities: model.capabilities)
                        }
                    }
                    .frame(width: 360)
                }

                HStack(alignment: .top, spacing: 14) {
                    Panel("Recent decodes") {
                        if model.messages.isEmpty {
                            Text("No decoded data yet. Tune to a preset and press START.")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 12)
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(model.messages.prefix(7)) { message in
                                    HStack(spacing: 8) {
                                        Image(systemName: message.decoder.symbolName)
                                            .font(.system(size: 10))
                                            .foregroundStyle(Palette.accent)
                                            .frame(width: 14)
                                        Text(message.title)
                                            .font(.system(size: 11, weight: .medium))
                                            .lineLimit(1)
                                        Text(message.detail)
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(Palette.muted)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(Format.relativeTime(message.timestamp))
                                            .font(.system(size: 8, design: .monospaced))
                                            .foregroundStyle(Palette.muted.opacity(0.7))
                                    }
                                    .padding(.vertical, 5)
                                    Divider().overlay(Palette.stroke.opacity(0.5))
                                }
                            }
                        }
                    }

                    Panel("Quick tuning") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(quickPresets, id: \.id) { preset in
                                Button {
                                    model.apply(preset: preset)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(preset.name)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(Palette.text)
                                            Text(preset.notes)
                                                .font(.system(size: 8, design: .monospaced))
                                                .foregroundStyle(Palette.muted)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(Format.frequencyCompact(preset.frequency))
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(Palette.accent)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(width: 330)
                }

                Panel("How this receiver is being used") {
                    HStack(spacing: 22) {
                        UsageItem(title: "Primary",
                                  detail: model.isRunning ? (model.selectedDevice?.displayName ?? "—") : "Idle",
                                  active: model.isRunning)
                        UsageItem(title: "Second radio",
                                  detail: model.secondaryRunning ? model.secondaryTaskTitle : "Not assigned",
                                  active: model.secondaryRunning)
                        UsageItem(title: "Scanner",
                                  detail: model.scanning ? "Running" : "Idle",
                                  active: model.scanning)
                        UsageItem(title: "Recorder",
                                  detail: model.recordingActive ? "Writing IQ" : "Idle",
                                  active: model.recordingActive)
                        Spacer()
                    }
                }
            }
            .padding(16)
        }
    }

    private var quickPresets: [ChannelPreset] {
        ["adsb-1090", "apt-137100", "aprs-na", "ism-433", "wx-162550", "marine-16"]
            .compactMap { id in ChannelLibrary.all.first { $0.id == id } }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("WIDEBAND RECEIVER")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(Palette.muted)
                Text("Listen to everything the airwaves carry.")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Palette.text)
            }
            Spacer()
            HStack(spacing: 8) {
                CapabilityChip(title: model.enumerating ? "Scanning radios"
                                   : model.soapyAvailable ? "SoapySDR" : "SoapySDR missing",
                               available: model.soapyAvailable)
                CapabilityChip(title: "\(model.devices.count) radio(s)",
                               available: !model.devices.isEmpty)
                if !model.enumerating && !model.soapyAvailable {
                    Button("Install SoapySDR") {
                        NSWorkspace.shared.open(URL(string: "https://github.com/pothosware/SoapySDR/wiki")!)
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10, design: .monospaced))
                }
            }
        }
    }
}

/// A compact workflow tile. It intentionally looks different from a decoder
/// checkbox: this is the starting point for a task, not a feature toggle.
struct WorkflowCard: View {
    @EnvironmentObject private var model: AppModel
    var workflow: SignalWorkflow

    private var availability: FeatureAvailability {
        CapabilityEngine.evaluate(workflow.feature, on: model.capabilities)
    }

    private var status: (text: String, color: Color) {
        if model.selectedDevice == nil {
            return ("No radio", Palette.muted)
        }
        if !availability.isAvailable {
            let reason = availability.reason?.lowercased() ?? ""
            return (reason.contains("bandwidth") ? ("Needs wider", Palette.amber)
                                                  : ("Needs range", Palette.amber))
        }
        switch workflow.feature.processing {
        case .native: return ("Ready", Palette.accent)
        case .externalTool: return ("External", Palette.blue)
        case .captureOnly: return ("Capture", Palette.blue)
        }
    }

    var body: some View {
        Button {
            model.openWorkflow(workflow)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top) {
                    Image(systemName: workflow.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(availability.isAvailable ? Palette.accent : Palette.muted)
                        .frame(width: 22, height: 20, alignment: .leading)
                    Spacer(minLength: 4)
                    Text(status.text)
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .tracking(0.3)
                        .foregroundStyle(status.color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(status.color.opacity(0.10))
                        .clipShape(Capsule())
                }
                Text(workflow.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(workflow.detail)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
            .background(Palette.background.opacity(0.55))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(availability.isAvailable ? Palette.stroke : Palette.stroke.opacity(0.55),
                            lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel("\(workflow.title). \(status.text). \(workflow.detail)")
    }

    private var helpText: String {
        var parts = [workflow.detail]
        if let reason = availability.reason { parts.append(reason) }
        switch workflow.feature.processing {
        case .native: parts.append("Open this workflow; press START to receive.")
        case .externalTool: parts.append("The helper opens the radio when you run it.")
        case .captureOnly: parts.append("Capture only: no decoder is bundled.")
        }
        return parts.joined(separator: " ")
    }
}

struct UsageItem: View {
    var title: String
    var detail: String
    var active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle()
                    .fill(active ? Palette.accent : Palette.muted.opacity(0.3))
                    .frame(width: 5, height: 5)
                Text(title.uppercased())
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(Palette.text)
        }
    }
}

struct MiniSpectrum: View {
    var bins: [Float]

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let values = bins.isEmpty ? [Float](repeating: -120, count: 32) : bins
            for (index, db) in values.enumerated() {
                let x = CGFloat(index) / CGFloat(max(values.count - 1, 1)) * size.width
                let clamped = min(max(db, -125), -15)
                let y = size.height - CGFloat((clamped + 125) / 110) * size.height
                if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(Palette.accent), lineWidth: 1)
        }
        .background(Palette.background.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct FlowChips: View {
    var features: [ReceiverFeature]
    var capabilities: DeviceCapabilities

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(features) { feature in
                let availability = CapabilityEngine.evaluate(feature, on: capabilities)
                CapabilityChip(title: feature.title,
                               available: availability.isAvailable,
                               reason: availability.reason)
            }
        }
    }
}

/// Shown wherever a capability list would go while no radio is attached.
struct NoRadioPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ContentUnavailableView {
            Label("No radio", systemImage: "antenna.radiowaves.left.and.right")
        } description: {
            VStack(spacing: 5) {
                Text(noRadioMessage)
                Text(installHint)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.accent)
                    .textSelection(.enabled)
            }
        } actions: {
            Button("Open Radios") { model.section = .devices }
                .controlSize(.small)
        }
    }

    /// Distinguishes "nothing plugged in" from "plugged in, SoapySDR module
    /// missing" by consulting the USB probe, not just Soapy enumeration.
    private var noRadioMessage: String {
        if model.enumerating {
            return "Looking for radios…"
        }
        if !model.soapyAvailable {
            return "SoapySDR is not installed, so there is no radio to open."
        }
        if let unclaimed = model.usbSDRs.first(where: { !model.hasSoapyDriver($0.vendor) }) {
            return "\(unclaimed.vendor.displayName) is attached over USB, but its SoapySDR module is missing. Install it, then press Rescan in Radios."
        }
        if !model.usbSDRs.isEmpty {
            return "USB radio detected. Press Rescan in Radios to enumerate it."
        }
        return "No SDR is connected. Attach a radio over USB and press Rescan in Radios."
    }

    private var installHint: String {
        if model.enumerating {
            return ""
        }
        if !model.soapyAvailable {
            return "brew install soapysdr soapyhackrf   # plus the module for your radio"
        }
        if let unclaimed = model.usbSDRs.first(where: { !model.hasSoapyDriver($0.vendor) }) {
            return "brew install \(unclaimed.vendor.soapyModule)"
        }
        return "brew install soapysdr soapyrtlsdr soapyhackrf"
    }
}
