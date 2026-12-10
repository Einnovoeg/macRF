import SwiftUI
import AppKit
import SDRKit

// MARK: - Recordings

struct RecordingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("IQ RECORDINGS")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(Palette.muted)
                    Text("SigMF captures, ready for any SigMF-compatible tool.")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.muted)
                }
                Spacer()
                // Two styles cannot be chosen with a ternary: `.bordered` and
                // `.borderedProminent` are different types.
                if model.recordingActive {
                    Button("Stop recording") { model.toggleRecording() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                } else {
                    Button("Record IQ") { model.toggleRecording() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Button("Refresh") { model.loadRecordings() }
                    .controlSize(.small)
            }

            if let name = model.playbackName {
                Panel {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: model.playbackRunning ? "waveform" : "checkmark.circle")
                                .foregroundStyle(Palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Recording analysis · \(name)")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                Text(model.playbackDetail)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            if model.playbackRunning {
                                Button("Stop") { model.stopPlayback() }
                                    .controlSize(.small)
                            } else {
                                Button("View spectrum") { model.section = .spectrum }
                                    .controlSize(.small)
                            }
                        }
                        ProgressView(value: model.playbackProgress)
                            .progressViewStyle(.linear)
                            .tint(Palette.accent)
                    }
                }
            }

            if model.recordings.isEmpty {
                Panel {
                    VStack(spacing: 8) {
                        Image(systemName: "record.circle")
                            .font(.system(size: 26))
                            .foregroundStyle(Palette.muted.opacity(0.4))
                        Text("No captures yet. Recordings are stored in ~/Documents/macRF Recordings.")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            } else {
                ForEach(model.recordings) { item in
                    Panel {
                        HStack(spacing: 14) {
                            Image(systemName: "waveform.path.ecg")
                                .foregroundStyle(Palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                Text("\(Format.frequency(item.centerFrequency)) · \(Format.bandwidth(item.sampleRate)) · \(item.samples) samples")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Text(Format.relativeTime(item.createdAt))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                            Button("Analyze") { model.analyzeRecording(item) }
                                .controlSize(.small)
                                .help("Run this capture through the receiver pipeline")
                            Button("Tune here") { model.tune(item.centerFrequency) }
                                .controlSize(.small)
                            Button("Reveal") {
                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(16)
    }
}
