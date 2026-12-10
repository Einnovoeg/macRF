import SwiftUI
import SDRKit

private extension OOKSensitivity {
    /// States the measured capture floor and how many weaker captures closed
    /// below the reporting peak, so an empty list is never mistaken for silence.
    var summary: String {
        let percent = String(format: "%.1f", floor * 100)
        let captures = weakestCapturePeak == 1
            ? "1 weaker capture"
            : "\(weakestCapturePeak) weaker captures"
        return "Capture floor \(percent)% envelope · \(captures) below the reporting peak"
    }
}

// MARK: - RF Remote Studio

struct RemoteStudioView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: UUID?

    private var selectedBurst: OOKBurst? {
        if let selection, let match = model.bursts.first(where: { $0.id == selection }) {
            return match
        }
        return model.bursts.first
    }

    var body: some View {
        VStack(spacing: 12) {
            header
                .padding([.horizontal, .top], 16)
            HStack(spacing: 14) {
            Panel("Captured bursts", subtitle: "\(model.bursts.count)") {
                if let sensitivity = model.ookSensitivity {
                    Text(sensitivity.summary)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.bursts.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.remoteAnalysisRunning
                             ? "Hunting for a sub-GHz burst…"
                             : "Not hunting.")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(model.remoteAnalysisRunning ? Palette.accent : Palette.muted)
                        Text(model.remoteAnalysisRunning
                             ? "Press a remote, open a gate or trigger a sensor. Nothing is listed until a burst is actually measured."
                             : "Press Hunt to open a radio that can reach the sub-GHz bands.")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        if let error = model.remoteError {
                            Text(error)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.amber)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button(model.remoteAnalysisRunning ? "Stop hunting" : "Hunt for bursts") {
                            if model.remoteAnalysisRunning {
                                model.stopRemoteAnalysis()
                            } else {
                                model.startRemoteAnalysis()
                            }
                        }
                        .controlSize(.small)
                        Text("EV1527/HS1527 and PT2262 fixed codes decode to address, key and hex. Anything else is labelled unrecognised with its timing histogram.")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.bursts) { burst in
                                Button {
                                    selection = burst.id
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "dot.radiowaves.left.and.right")
                                            .font(.system(size: 10))
                                            .foregroundStyle(Palette.accent)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(burst.decodedFrames.first?.protocolName ?? burst.classification)
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(Palette.text)
                                            Text(burst.decodedFrames.first?.summary
                                                 ?? "\(burst.pulses.count) pulses · \(String(format: "%.0f", burst.baseUnitMicroseconds)) µs")
                                                .font(.system(size: 8, design: .monospaced))
                                                .foregroundStyle(Palette.muted)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(Format.relativeTime(burst.timestamp))
                                            .font(.system(size: 8, design: .monospaced))
                                            .foregroundStyle(Palette.muted.opacity(0.7))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(selection == burst.id ? Palette.panelRaised : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Divider().overlay(Palette.stroke.opacity(0.4))
                            }
                        }
                    }
                }
            }
            .frame(width: 300)

            VStack(spacing: 14) {
                if let burst = selectedBurst {
                    Panel("Burst fingerprint", subtitle: burst.classification) {
                        VStack(alignment: .leading, spacing: 12) {
                            PulseTimingView(burst: burst)
                                .frame(height: 120)

                            HStack(spacing: 22) {
                                StatPill(label: "Carrier offset", value: burst.frequencyDescription, tint: Palette.amber)
                                StatPill(label: "Symbol", value: String(format: "%.0f µs", burst.baseUnitMicroseconds))
                                StatPill(label: "Duration", value: String(format: "%.1f ms", burst.durationMicroseconds / 1000))
                                StatPill(label: "Repeats", value: "\(burst.repeatCount)")
                            }

                            if !burst.bitString.isEmpty {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("TIMING BITS")
                                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Palette.muted)
                                    Text(burst.bitString)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Palette.accent)
                                        .textSelection(.enabled)
                                }
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text("PULSES (µs)")
                                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                Text(burst.pulses.prefix(16).map { pulse in
                                    let off = pulse.offMeasured
                                        ? String(format: "%.0f", pulse.offMicroseconds)
                                        : "—"
                                    return String(format: "%.0f/", pulse.onMicroseconds) + off
                                }.joined(separator: "  "))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.text.opacity(0.8))
                                    .textSelection(.enabled)
                            }

                            if let histogram = burst.timingHistogram, burst.decodedFrames.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("TIMING HISTOGRAM")
                                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Palette.muted)
                                    Text(histogram.summary)
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(Palette.muted)
                                    ForEach(histogram.buckets) { bucket in
                                        HStack(spacing: 8) {
                                            Text(String(format: "%5d µs", bucket.microseconds))
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Palette.text.opacity(0.8))
                                            Text(String(repeating: "▮", count: min(bucket.count, 24)))
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Palette.accent.opacity(0.7))
                                            Spacer()
                                            Text("×\(bucket.count)")
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Palette.muted)
                                        }
                                    }
                                }
                            }

                            Divider().overlay(Palette.stroke)

                            HStack(spacing: 10) {
                                Button("Replay this pattern") { model.replay(burst) }
                                    .controlSize(.small)
                                    .disabled(!model.canReplay(burst) || burst.pulses.isEmpty)
                                Text(model.canReplay(burst)
                                     ? String(format: "Replays the measured timing at %.3f MHz on the radio that captured it.",
                                              burst.frequency / 1e6)
                                     : "Replay needs the capturing radio to have a transmit path, and the acknowledgement in Settings.")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }

                    Panel("Decoded frame", subtitle: burst.decodedFrames.first?.protocolName ?? burst.modulation.title) {
                        if burst.decodedFrames.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(burst.summary.isEmpty ? burst.classification : burst.summary)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("No fixed-code family matched the measured timings, so macRF reports the histogram instead of guessing bits.")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let histogram = burst.timingHistogram {
                                    Text(histogram.summary)
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(Palette.muted)
                                }
                            }
                        } else {
                            ForEach(Array(burst.decodedFrames.enumerated()), id: \.offset) { _, frame in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(frame.summary)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Palette.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                    HStack(spacing: 18) {
                                        StatPill(label: "Protocol", value: frame.protocolName)
                                        StatPill(label: "Hex", value: frame.hex, tint: Palette.accent)
                                        StatPill(label: "Symbol", value: String(format: "%.0f µs", frame.symbolMicroseconds))
                                    }
                                    Text("BITS")
                                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Palette.muted)
                                    Text(frame.bits)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Palette.accent)
                                        .textSelection(.enabled)
                                    ForEach(frame.fields.sorted(by: { $0.key < $1.key }), id: \.key) { field in
                                        HStack(spacing: 8) {
                                            Text(field.key)
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Palette.muted)
                                                .frame(width: 120, alignment: .leading)
                                            Text(field.value)
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Palette.text.opacity(0.85))
                                                .textSelection(.enabled)
                                            Spacer()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Panel("What this tells you") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Carrier offset is how far the remote sits from your tuned centre. If it is large, retune and recapture for a cleaner fingerprint.")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.muted)
                            Text("Stable pulse widths with a stable gap indicate fixed-symbol OOK. Varying widths are PWM; varying gaps are PPM. Most fixed-code remotes repeat four to ten identical frames per press.")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.muted)
                            Text("Recording a burst does not grant permission to retransmit it. Use this on your own equipment or with the owner's consent.")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted.opacity(0.8))
                        }
                    }
                } else {
                    Panel {
                        Text("No burst selected.")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(16)
        }
        .task { model.startRemoteAnalysis() }
        .onDisappear { model.stopRemoteAnalysis() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SUB-GHz BURST ANALYSIS")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(Palette.muted)
                if let error = model.remoteError {
                    Text(error)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let assignment = model.remoteAssignment {
                    Text("\(assignment.device.displayName) · \(assignment.reason)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                } else {
                    Text("The radio planner chooses the hunting radio from its tuning range and bandwidth.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            if model.remoteAnalysisRunning {
                HStack(spacing: 5) {
                    Circle().fill(Palette.accent).frame(width: 6, height: 6)
                    Text("HUNTING")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(Palette.accent)
                }
            }
            Button(model.remoteAnalysisRunning ? "Stop" : "Hunt") {
                if model.remoteAnalysisRunning {
                    model.stopRemoteAnalysis()
                } else {
                    model.startRemoteAnalysis()
                }
            }
            .controlSize(.small)
        }
    }
}

struct PulseTimingView: View {
    var burst: OOKBurst

    var body: some View {
        Canvas { context, size in
            let pulses = burst.pulses.prefix(24)
            guard !pulses.isEmpty else { return }
            let total = pulses.reduce(0.0) { $0 + $1.onMicroseconds + $1.offMicroseconds }
            guard total > 0 else { return }
            var x: CGFloat = 0
            let top: CGFloat = 8
            let height = size.height - 22
            for pulse in pulses {
                let width = CGFloat(pulse.onMicroseconds / total) * size.width
                let rect = CGRect(x: x, y: top, width: max(width, 1), height: height)
                context.fill(Path(rect), with: .color(Palette.accent.opacity(0.85)))
                x += CGFloat((pulse.onMicroseconds + pulse.offMicroseconds) / total) * size.width
            }

            // Baseline and scale
            var line = Path()
            line.move(to: CGPoint(x: 0, y: size.height - 10))
            line.addLine(to: CGPoint(x: size.width, y: size.height - 10))
            context.stroke(line, with: .color(Palette.stroke), lineWidth: 1)

            let label = Text(String(format: "%.1f ms total · %.0f µs symbol",
                                    burst.durationMicroseconds / 1000,
                                    burst.baseUnitMicroseconds))
                .font(.system(size: 8, design: .monospaced))
                .foregroundColor(Palette.muted)
            context.draw(label, at: CGPoint(x: 4, y: size.height - 2), anchor: .leading)
        }
        .background(Palette.background.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Broadcast

struct BroadcastView: View {
    @EnvironmentObject private var model: AppModel

    private var issues: [TransmitIssue] {
        TransmitSafety.issues(plan: model.transmitPlan,
                              capabilities: model.capabilities,
                              region: model.region)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TRANSMIT")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .tracking(1.6)
                            .foregroundStyle(Palette.muted)
                        Text("Generate a test signal. Captured bursts replay from the Remote Studio at the frequency they were measured on. Blocking checks are hardware-only; regulatory notes live in Settings.")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    CapabilityChip(title: model.capabilities.canTransmit ? "TX capable" : "No TX path",
                                   available: model.capabilities.canTransmit)
                }

                HStack(alignment: .top, spacing: 14) {
                    Panel("Signal") {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                CurrencyField(title: "Frequency (MHz)",
                                              value: Binding(
                                                get: { model.transmitPlan.frequency / 1e6 },
                                                set: { model.transmitPlan.frequency = $0 * 1e6 }
                                              ))
                                CurrencyField(title: "Amplitude",
                                              value: Binding(
                                                get: { Double(model.transmitPlan.amplitude) },
                                                set: { model.transmitPlan.amplitude = Float(min(max($0, 0.01), 1)) }
                                              ))
                            }
                            Picker("Waveform", selection: $model.transmitPlan.waveform) {
                                ForEach(TransmitWaveform.allCases) { waveform in
                                    Text(waveform.title).tag(waveform)
                                }
                            }
                            .pickerStyle(.menu)

                            HStack(spacing: 14) {
                                LabeledSlider(title: "Tone",
                                              value: $model.transmitPlan.toneHz,
                                              range: 100...5_000,
                                              format: { String(format: "%.0f Hz", $0) })
                                LabeledSlider(title: "Deviation",
                                              value: $model.transmitPlan.deviationHz,
                                              range: 500...10_000,
                                              format: { String(format: "%.0f Hz", $0) })
                            }
                            HStack(spacing: 14) {
                                LabeledSlider(title: "Duration",
                                              value: $model.transmitPlan.duration,
                                              range: 1...60,
                                              format: { String(format: "%.0f s", $0) })
                                LabeledSlider(title: "Gain",
                                              value: $model.transmitPlan.gainDB,
                                              range: 0...60,
                                              format: { String(format: "%.0f dB", $0) })
                            }

                            Text(model.transmitPlan.waveform.detail)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)

                            HStack(spacing: 10) {
                                Button("Transmit") { model.sendTransmit() }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .disabled(!model.canTransmitNow() || issues.contains { $0.isBlocking })
                                if !model.acknowledgment {
                                    Text("Acknowledge the transmit notice in Settings once.")
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(Palette.amber)
                                }
                            }
                        }
                    }

                    Panel("Pre-flight") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                                HStack(alignment: .top, spacing: 7) {
                                    Image(systemName: issue.isBlocking ? "xmark.octagon" : "info.circle")
                                        .font(.system(size: 10))
                                        .foregroundStyle(issue.isBlocking ? Palette.danger : Palette.amber)
                                    Text(issue.message)
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(Palette.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .frame(width: 380)
                }

                Panel("A note on power") {
                    Text("A HackRF or similar SDR puts out milliwatts. With a proper antenna that is enough for bench tests and short-range work; it will not reach a broadcast tower. Keep transmissions inside the licence-free allocation, or use the licence you hold.")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
        }
    }
}

struct CurrencyField: View {
    var title: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.muted)
            TextField("", value: $value, format: .number.precision(.fractionLength(0...6)))
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Palette.panelRaised)
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
    }
}
