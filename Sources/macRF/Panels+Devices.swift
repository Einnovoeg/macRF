import SwiftUI
import AppKit
import SDRKit

// MARK: - Radios

struct DevicesView: View {
    @EnvironmentObject private var model: AppModel
    /// Id of the panel the screen scrolls to once, so the second-radio controls
    /// are on screen without the operator scrolling. It also reports the
    /// current position while the screen scrolls, which is harmless.
    @State private var revealedSection: String?
    @State private var didRevealSecondRadio = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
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
                               secondary: model.secondaryDeviceID == device.id,
                               calibration: model.clockCalibration(for: device.id))
                    .onTapGesture { model.selectDevice(device.id) }
                }

                secondRadioPanel
                    .id("second-radio")

                ClockCalibrationPanel()

                // rtl_433 readiness is checked on the ISM screen, not here.
                // Reading the helper's path touches the Homebrew volume, and
                // macOS answers that with a permission prompt; the radio screen
                // must not raise one just because it is the landing screen.
                if model.rtl433Checked {
                    Button("Open ISM devices") { model.select(.ism) }
                        .controlSize(.small)
                        .help("ISM decoding, its rtl_433 helper and the band list")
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

            }
            .padding(16)
            .scrollTargetLayout()
        }
        .scrollPosition(id: $revealedSection, anchor: .bottom)
        .onAppear { revealSecondRadio() }
        .onChange(of: model.devices.count) { _, _ in revealSecondRadio() }
    }

    /// The second radio's controls. They sit directly under the radio cards so
    /// the primary receiver stays on screen next to them.
    @ViewBuilder
    private var secondRadioPanel: some View {
        Panel("Second radio", subtitle: "a second job on a second radio") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Picker("", selection: Binding(
                        get: { model.secondaryDeviceID ?? "" },
                        set: { model.secondaryDeviceID = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("Choose automatically").tag("")
                        ForEach(model.devices) { device in
                            Text(device.displayName).tag(device.id)
                        }
                    }
                    .frame(width: 220)
                    .help("Radio for the second job. Automatic picks a free radio that can do the job.")

                    Picker("", selection: $model.secondaryTaskKind) {
                        ForEach(model.secondaryTaskKinds) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .frame(width: 200)
                    .disabled(model.secondaryRunning)
                    .help("Decoder the second radio runs while the main receiver keeps its own task")

                    Button(model.secondaryRunning ? "Stop" : "Start") {
                        model.toggleSecondary()
                    }
                    .controlSize(.small)
                    .disabled(model.devices.isEmpty)
                    .help(model.secondaryRunning
                          ? "Stop the second job and free the radio"
                          : "Start the chosen decoder on the second radio")
                    Spacer()
                }

                if model.secondaryRunning {
                    Text("Second radio is running \(model.secondaryTaskTitle) while the primary keeps its own task.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.accent)
                        .fixedSize(horizontal: false, vertical: true)
                    if let assignment = model.secondaryAssignment {
                        Text(assignment.reason)
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Both radios can decode at the same time: the main receiver keeps its task and this one runs the decoder you choose. Audio stays on the main receiver.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Brings the second-radio panel into view once, at the first layout and
    /// again when the radio list arrives. No input is involved.
    private func revealSecondRadio() {
        guard !didRevealSecondRadio else { return }
        didRevealSecondRadio = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeOut(duration: 0.2)) { revealedSection = "second-radio" }
        }
    }
}

/// Measures a known carrier and stores one frequency correction per radio.
///
/// The panel is deliberately narrow in what it promises: it shows the offset it
/// measured, the resolution that capture can support, and nothing else. A weak
/// or missing carrier produces no reading instead of a plausible-looking number.
private struct ClockCalibrationPanel: View {
    @EnvironmentObject private var model: AppModel

    private var stored: ClockCalibration? {
        model.clockCalibration(for: model.selectedDeviceID)
    }

    var body: some View {
        Panel("Clock calibration", subtitle: model.selectedDevice?.displayName ?? "no radio") {
            VStack(alignment: .leading, spacing: 9) {
                Text("A cheap radio's crystal runs a little fast or slow, so every signal sits away from its real frequency. Measure a steady carrier once; macRF stores one correction for this radio and uses it for the tuner, the decoders and transmit.")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Picker("", selection: $model.clockReference) {
                        ForEach(ClockReference.presets) { reference in
                            Text(reference.label).tag(reference)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 235)
                    .help("Carrier to measure. Pick one that is on the air now.")

                    if model.clockReference.isCustom {
                        TextField("MHz", value: $model.clockCustomMHz, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 92)
                            .help("Frequency of a steady carrier you know, in MHz")
                    }

                    Button(model.clockMeasuring ? "Measuring…" : "Measure") { model.measureClock() }
                        .controlSize(.small)
                        .disabled(model.devices.isEmpty || model.clockMeasuring)
                        .help("Listen to the carrier for a moment and measure how far it sits from its nominal frequency. The receiver restarts afterwards.")

                    if model.clockMeasuring {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Spacer()
                }

                Text(model.clockReference.note)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)

                if let measurement = model.clockMeasurement {
                    HStack(spacing: 10) {
                        Text(measurement.detail)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(measurement.isPlausible ? Palette.accent : Palette.amber)
                            .textSelection(.enabled)
                        Button("Store for this radio") { model.storeClockCalibration() }
                            .controlSize(.small)
                            .disabled(!measurement.isPlausible || !model.clockMeasurementMatchesSelection)
                            .help(model.clockMeasurementMatchesSelection
                                  ? "Keep this correction for this radio and apply it now"
                                  : "Select the radio this reading came from, then store it")
                        Spacer()
                    }
                }

                if let error = model.clockError {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.amber)
                        Text(error)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.amber)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                }

                Divider().overlay(Palette.stroke)

                HStack(spacing: 8) {
                    Image(systemName: stored == nil ? "circle.dashed" : "checkmark.seal")
                        .font(.system(size: 11))
                        .foregroundStyle(stored == nil ? Palette.muted : Palette.accent)
                    Text(stored.map { "Stored for this radio: \($0.summary)" }
                         ?? "No correction stored for this radio. It is used exactly as it came.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(stored == nil ? Palette.muted : Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if stored != nil {
                        Button("Remove") { model.removeClockCalibration() }
                            .controlSize(.small)
                            .help("Delete this radio's correction and use the radio as it is")
                    }
                }

                if let stored, let tuner = model.tunerFrequency {
                    Text(String(format: "Tuner is at %.4f MHz for %.4f MHz requested (%@)",
                                tuner / 1e6, model.tuning.frequency / 1e6, stored.ppmText))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.accent)
                        .textSelection(.enabled)
                        .help("The frequency handed to the radio after the stored correction")
                }

                Text("Corrections are stored per device identity (driver and serial). Two identical radios without a serial share one entry. The reading is only as good as the carrier: a narrow, steady signal measures better than a wide FM station.")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// What a radio card says about its stored clock correction.
///
/// Kept as a value so the wording and the emphasis can be checked without
/// rendering the card: a measured correction is worth noticing, a negligible
/// one is not, and an unmeasured radio says so instead of showing 0.00 ppm.
struct ClockBadge: Equatable {
    enum Emphasis: Equatable {
        /// A correction big enough to change where signals land.
        case accent
        /// Nothing stored, or a correction too small to matter.
        case muted
    }

    var value: String
    var emphasis: Emphasis
    var help: String

    init(calibration: ClockCalibration?) {
        guard let calibration else {
            value = "not set"
            emphasis = .muted
            help = "No correction stored for this radio. Measure a carrier in Clock calibration below."
            return
        }
        value = calibration.ppmText
        emphasis = calibration.isNegligible ? .muted : .accent
        help = "Stored correction: \(calibration.summary)"
    }

    var tint: Color {
        emphasis == .accent ? Palette.accent : Palette.muted
    }
}

struct DeviceCard: View {
    var device: DeviceDescriptor
    var selected: Bool
    var secondary: Bool
    /// Correction stored for this radio, so the card says at a glance whether
    /// the radio is calibrated and by how much.
    var calibration: ClockCalibration?

    private var clockBadge: ClockBadge { ClockBadge(calibration: calibration) }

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
                StatPill(label: "Clock",
                         value: clockBadge.value,
                         tint: clockBadge.tint)
                    .help(clockBadge.help)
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
