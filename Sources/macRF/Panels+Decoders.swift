import SwiftUI
import AppKit
import SDRKit

// MARK: - Decoders

struct DecodersView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("DECODER FABRIC")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(Palette.muted)

                    ForEach(Self.decoderFeatures, id: \.self) { feature in
                        decoderCard(feature)
                    }

                    Panel("External decoders") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("These run as helper processes and take exclusive control of the radio while active.")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.muted)
                            HStack(spacing: 8) {
                                Button("Open ISM devices") { model.select(.ism) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Button("Run AIS-catcher") { model.runAISCatcher() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(model.selectedDevice == nil || model.toolRunning)
                            }
                            HStack(spacing: 12) {
                                Text(model.externalTools.rtl433Path)
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(1)
                                Text(model.externalTools.aisCatcherPath)
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(1)
                            }
                            Text("rtl_433 covers 200+ ISM devices: weather stations, remotes, tyre sensors, doorbells and meters.")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                            if model.toolRunning {
                                Text("Helper running — it owns the radio until it exits.")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.amber)
                            }
                            if model.toolLog.isEmpty {
                                Text("Helper stdout and stderr appear here verbatim. A missing tool reports its install command instead of inventing packets.")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array(model.toolLog.prefix(12).enumerated()), id: \.offset) { _, line in
                                            Text(line)
                                                .font(.system(size: 8, design: .monospaced))
                                                .foregroundStyle(line.hasPrefix("stderr:") ? Palette.amber : Palette.muted)
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                                .frame(maxHeight: 90)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(width: 420)
            }

            Panel("Decoded data", subtitle: "\(model.messages.count) items") {
                if model.messages.isEmpty {
                    ContentUnavailableView("No decoded messages",
                                           systemImage: "square.stack.3d.up",
                                           description: Text("Decoded messages appear here, with every field the protocol carries."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(model.messages) { message in
                                MessageRow(message: message)
                                Divider().overlay(Palette.stroke.opacity(0.4))
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private static let decoderFeatures: [ReceiverFeature] = [.adsb, .aprs, .pocsag, .ais, .rds, .eas, .ism, .ook, .apt, .tv, .dab, .gps, .hf, .sstv]

    private func decoderCard(_ feature: ReceiverFeature) -> some View {
        let availability = CapabilityEngine.evaluate(feature, on: model.capabilities)
        let enabled = model.isDecoderEnabled(feature)
        let canEnable = availability.isAvailable && feature.hasNativeDecoder
        return HStack(alignment: .top, spacing: 10) {
            Button {
                model.toggleDecoder(feature)
            } label: {
                Image(systemName: enabled ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14))
                    .foregroundStyle(enabled ? Palette.accent : Palette.muted)
            }
            .buttonStyle(.plain)
            .disabled(!canEnable)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(feature.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(availability.isAvailable ? Palette.text : Palette.muted)
                    Spacer()
                    Text(feature.hasNativeDecoder ? availability.label : processingLabel(feature))
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Palette.panelRaised)
                        .clipShape(Capsule())
                        .foregroundStyle(availability.isAvailable ? Palette.accent : Palette.muted)
                }
                if let reason = availability.reason {
                    Text(reason)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !feature.hasNativeDecoder {
                    Text(processingNote(feature))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(10)
        .background(Palette.panel)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.stroke, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func processingLabel(_ feature: ReceiverFeature) -> String {
        feature.processing == .externalTool ? "External" : "Capture only"
    }

    private func processingNote(_ feature: ReceiverFeature) -> String {
        switch feature.processing {
        case .native:
            return ""
        case .externalTool:
            return feature == .ism
                ? "No in-app decoder. Open ISM devices and run rtl_433 there; it opens the radio itself."
                : "No in-app decoder. Run AIS-catcher below; it opens the radio itself."
        case .captureOnly:
            return "Capture only: macRF tunes, shows the waterfall and records this band. No decoder is bundled, so nothing is listed as decoded."
        }
    }
}

struct MessageRow: View {
    var message: DecodedMessage
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: message.decoder.symbolName)
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(message.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.text)
                    Text(message.detail)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
                Spacer()
                Text(Format.frequencyCompact(message.frequency))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                Text(Format.relativeTime(message.timestamp))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.7))
                Button {
                    expanded.toggle()
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8))
                        .foregroundStyle(Palette.muted)
                }
                .buttonStyle(.plain)
            }
            if expanded {
                VStack(alignment: .leading, spacing: 3) {
                    if let source = message.source {
                        HStack(alignment: .top, spacing: 8) {
                            Text("heard by")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .frame(width: 96, alignment: .leading)
                            Text(source)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.text)
                                // Device names are long; wrap instead of clipping
                                // in the narrowest detail column (344 pt of text).
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(message.fields.keys.sorted(), id: \.self) { key in
                        HStack(alignment: .top, spacing: 8) {
                            Text(key)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .frame(width: 96, alignment: .leading)
                            Text(message.fields[key] ?? "")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.text)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.leading, 24)
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture { expanded.toggle() }
    }
}
