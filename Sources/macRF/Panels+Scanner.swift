import SwiftUI
import AppKit
import SDRKit

// MARK: - Scanner

struct ScannerView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            Panel("Scan list", subtitle: "\(model.scanner.scanList.channels.count) channels") {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.scanner.scanList.channels.enumerated()), id: \.element.id) { index, channel in
                            HStack(spacing: 8) {
                                Text(String(format: "%02d", index + 1))
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(channel.label)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(Palette.text)
                                    Text("\(Format.frequencyCompact(channel.frequency)) · \(channel.mode.displayName)")
                                        .font(.system(size: 8, design: .monospaced))
                                        .foregroundStyle(Palette.muted)
                                }
                                Spacer()
                                if model.scanner.current?.id == channel.id {
                                    Circle().fill(Palette.accent).frame(width: 5, height: 5)
                                }
                            }
                            .padding(.vertical, 5)
                            Divider().overlay(Palette.stroke.opacity(0.35))
                        }
                    }
                }
            }
            .frame(width: 330)

            VStack(spacing: 14) {
                Panel("Scanner") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 14) {
                            StatPill(label: "State", value: model.scanning ? model.scanner.state.rawValue : "idle",
                                     tint: model.scanning ? Palette.accent : Palette.muted)
                            StatPill(label: "Dwell", value: String(format: "%.1f s", model.scanner.dwellSeconds))
                            StatPill(label: "Squelch", value: String(format: "%.0f dBFS", model.scanner.squelchDBFS))
                        }
                        LabeledSlider(title: "Dwell",
                                      value: Binding(get: { model.scanner.dwellSeconds },
                                                     set: { model.scanner.dwellSeconds = $0 }),
                                      range: 0.2...5.0,
                                      format: { String(format: "%.1f s", $0) })
                        LabeledSlider(title: "Squelch",
                                      value: Binding(get: { Double(model.scanner.squelchDBFS) },
                                                     set: { model.scanner.squelchDBFS = Float($0) }),
                                      range: -110 ... -30,
                                      format: { String(format: "%.0f dBFS", $0) })
                        HStack(spacing: 8) {
                            Button(model.scanning ? "Stop" : "Start scanning") { model.toggleScan() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            Button("Hold") { model.scanner.hold() }
                                .controlSize(.small)
                            Button("Skip") { model.scanner.next() }
                                .controlSize(.small)
                            Button("Auto squelch") { model.calibrateSquelch() }
                                .controlSize(.small)
                                .help("Measure the noise floor and set squelch 8 dB above it")
                            Spacer()
                            Button("FM band") { model.loadScanList(.fmBroadcast()) }
                                .controlSize(.mini)
                            Button("Presets") {
                                model.loadScanList(.fromPresets(Array(ChannelLibrary.all.prefix(10))))
                            }
                            .controlSize(.mini)
                        }
                        Text("The scanner retunes the primary radio. Hold pauses on a busy channel for a few seconds before resuming.")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                    }
                }
                Panel("Signals heard", subtitle: model.signalLog.hits.isEmpty ? "nothing yet" : "\(model.signalLog.hits.count) channel(s)") {
                    if model.signalLog.hits.isEmpty {
                        ContentUnavailableView("No signals logged",
                                               systemImage: "waveform.badge.magnifyingglass",
                                               description: Text("Start scanning: every channel that opens squelch is logged with its peak level, hit count and last time heard."))
                            .frame(height: 150)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(model.signalLog.hits) { hit in
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(hit.label)
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundStyle(Palette.text)
                                                Text("\(Format.frequencyCompact(hit.frequency)) · \(hit.mode.displayName)")
                                                    .font(.system(size: 8, design: .monospaced))
                                                    .foregroundStyle(Palette.muted)
                                            }
                                            Spacer()
                                            Text(String(format: "%.0f dBFS", hit.peakDBFS))
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Palette.accent)
                                            Text("×\(hit.hits)")
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Palette.muted)
                                            Text(Format.relativeTime(hit.lastHeard))
                                                .font(.system(size: 8, design: .monospaced))
                                                .foregroundStyle(Palette.muted.opacity(0.7))
                                            Button("Tune") { model.tune(to: hit) }
                                                .controlSize(.mini)
                                        }
                                        .padding(.vertical, 5)
                                        Divider().overlay(Palette.stroke.opacity(0.35))
                                    }
                                }
                            }
                            .frame(maxHeight: 200)
                            HStack {
                                Text("Hits persist across launches. Tune stops the scan and retunes the primary radio.")
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                Spacer()
                                Button("Clear log") { model.clearSignalLog() }
                                    .controlSize(.mini)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
    }
}
