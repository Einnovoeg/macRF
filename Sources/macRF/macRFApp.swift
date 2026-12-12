import SwiftUI
import AppKit
import AVFoundation
import SDRKit

@main
struct macRFApp: App {
    @StateObject private var model = AppModel()

    init() {
        // Support diagnostics: run the same enumeration (and optionally the
        // same stream open) the UI runs, print
        // the result, and exit. No radio content is fabricated: this only
        // reports what SoapySDR and the USB bus actually returned.
        if CommandLine.arguments.contains("--probe") {
            Self.runProbe(openStream: CommandLine.arguments.contains("--open"))
        }
    }

    private static func runProbe(openStream: Bool) -> Never {
        setvbuf(stdout, nil, _IONBF, 0)
        let bridge = SoapyBridge()
        let devices = bridge.enumerate()
        print("soapy_available=\(bridge.isAvailable)")
        if !bridge.lastError.isEmpty { print("soapy_error=\(bridge.lastError)") }
        for device in devices {
            print("device driver=\(device.driver) id=\(device.id) name=\(device.displayName) max_rate=\(device.capabilities.maxSampleRate) tx=\(device.capabilities.canTransmit)")
        }
        for attached in USBProbe.attachedSDRs() {
            print("usb \(attached.idString) \(attached.vendor.soapyDriver) \(attached.name)")
        }
        guard !devices.isEmpty else { exit(2) }
        guard openStream else { exit(0) }

        let source = SoapyIQSource(descriptor: devices[0], bridge: bridge)
        var samples = 0
        do {
            try source.open(centerFrequency: 100_100_000, sampleRate: 2_048_000, gain: 24)
            var block = IQBlock()
            let deadline = Date().addingTimeInterval(2)
            while Date() < deadline && samples < 400_000 {
                block.removeAll(keepingCapacity: true)
                let count = try source.read(into: &block, maxSamples: 16_384)
                samples += count
                if count == 0 { usleep(2_000) }
            }
            source.close()
        } catch {
            print("open_failed=\(error.localizedDescription)")
            exit(3)
        }
        print("samples=\(samples)")
        exit(samples > 0 ? 0 : 4)
    }

    var body: some Scene {
        WindowGroup("macRF") {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1180, minHeight: 760)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Radio") {
                Button(model.isRunning ? "Stop receiver" : "Start receiver") {
                    model.toggleRun()
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Record IQ") { model.toggleRecording() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button("Refresh radios") { model.refreshDevices() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Button("Mute") { model.toggleMute() }
                    .keyboardShortcut("m", modifiers: .command)

                Divider()

                Button(model.scanning ? "Stop scanning" : "Start scanning") {
                    model.toggleScan()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Calibrate squelch") { model.calibrateSquelch() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
            }

            CommandMenu("Sections") {
                ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                    if let key = Self.shortcut(for: index) {
                        Button(section.title) { model.select(section) }
                            .keyboardShortcut(key, modifiers: .command)
                    } else {
                        Button(section.title) { model.select(section) }
                    }
                }

                Divider()

                Button("Find a feature…") { model.showFind = true }
                    .keyboardShortcut("k", modifiers: .command)
            }

            CommandMenu("Export") {
                Menu("Aircraft tracks") {
                    Button("CSV…") { model.exportData(.aircraft, as: .csv) }
                    Button("JSON…") { model.exportData(.aircraft, as: .json) }
                    Button("GeoJSON…") { model.exportData(.aircraft, as: .geoJSON) }
                }
                Menu("Decoded messages") {
                    Button("CSV…") { model.exportData(.messages, as: .csv) }
                    Button("JSON…") { model.exportData(.messages, as: .json) }
                }
                Menu("Signal log") {
                    Button("CSV…") { model.exportData(.signalLog, as: .csv) }
                    Button("JSON…") { model.exportData(.signalLog, as: .json) }
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .frame(width: 680, height: 660)
        }
    }

    /// ⌘1 … ⌘9 and ⌘0 for the first ten sections in sidebar order; the
    /// eleventh has no shortcut rather than a duplicate.
    private static func shortcut(for index: Int) -> KeyEquivalent? {
        if index >= 10 { return nil }
        if index == 9 { return "0" }
        return KeyEquivalent(Character("\(index + 1)"))
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            VStack(spacing: 0) {
                TunerBar()
                Rectangle()
                    .fill(Palette.stroke)
                    .frame(height: 1)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                StatusBar()
            }
            .background(Palette.background)
            .navigationTitle(model.section.title)
            .navigationSubtitle(model.selectedDevice?.displayName ?? "No radio")
            .toolbar { toolbar }
        }
        .navigationSplitViewStyle(.balanced)
        .background(Palette.background)
        .task {
            model.bootstrap()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.applicationDidBecomeActive()
        }
        .sheet(isPresented: $model.showFind) {
            FindView()
                .environmentObject(model)
        }
        .sheet(item: Binding(
            get: { model.lastError.map { ErrorBox(message: $0) } },
            set: { if $0 == nil { model.lastError = nil } }
        )) { box in
            VStack(alignment: .leading, spacing: 14) {
                Text("Radio problem")
                    .font(.system(size: 15, weight: .semibold))
                Text(box.message)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Dismiss") { model.lastError = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 440)
            .background(Palette.panel)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Menu {
                if model.devices.isEmpty {
                    Text("No radios detected")
                } else {
                    ForEach(model.devices) { device in
                        Button {
                            model.selectDevice(device.id)
                        } label: {
                            if model.selectedDeviceID == device.id {
                                Label(device.displayName, systemImage: "checkmark")
                            } else {
                                Text(device.displayName)
                            }
                        }
                    }
                }
                Divider()
                Button("Rescan") { model.refreshDevices() }
            } label: {
                Label(model.selectedDevice?.displayName ?? "No radio",
                      systemImage: "antenna.radiowaves.left.and.right")
            }
            .help("Primary radio")
        }

    }

    @ViewBuilder
    private var detail: some View {
        switch model.section {
        case .overview:
            OverviewView()
        case .spectrum:
            SpectrumView()
        case .aircraft:
            AircraftView()
        case .decoders:
            DecodersView()
        case .alerts:
            AlertsView()
        case .ism:
            ISMView()
        case .bluetooth:
            BluetoothView()
        case .wifi:
            WiFiView(wifi: model.wifi)
        case .rfid:
            RFIDView()
        case .studio:
            RemoteStudioView()
        case .broadcast:
            BroadcastView()
        case .scanner:
            ScannerView()
        case .recordings:
            RecordingsView()
        case .devices:
            DevicesView()
        }
    }
}

struct ErrorBox: Identifiable {
    let id = UUID()
    var message: String
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(selection: Binding<AppSection?>(
            get: { model.section },
            set: { new in
                // Never publish during a selection pass unless the section
                // actually changed; re-entrant updates deadlock the scene graph.
                guard let new, new != model.section else { return }
                model.select(new)
            }
        )) {
            Section {
                Button { model.showFind = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10))
                        Text("Find a feature")
                            .font(.system(size: 11))
                        Spacer(minLength: 4)
                        Text("⌘K")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                    }
                    .foregroundStyle(Palette.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ForEach(SidebarGroup.allCases) { group in
                Section {
                    ForEach(group.sections) { section in
                        SidebarRow(section: section, badge: badge(for: section))
                            .tag(section)
                    }
                } header: {
                    Text(group.rawValue)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 210, ideal: 232, max: 280)
        .safeAreaInset(edge: .bottom, spacing: 0) { radioFooter }
    }

    private var radioFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 7) {
                Circle()
                    .fill(model.isRunning ? Palette.accent : Palette.muted.opacity(0.45))
                    .frame(width: 6, height: 6)
                Text(model.selectedDevice?.displayName ?? "No radio")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            Text(model.statusText)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.muted)
                .lineLimit(2)
            SignalBars(dBFS: model.signalDBFS)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private func badge(for section: AppSection) -> String? {
        switch section {
        case .aircraft:
            return model.aircraft.isEmpty ? nil : "\(model.aircraft.count)"
        case .alerts:
            return model.alerts.isEmpty ? nil : "\(model.alerts.count)"
        case .studio:
            return model.bursts.isEmpty ? nil : "\(model.bursts.count)"
        case .devices:
            return model.devices.isEmpty ? nil : "\(model.devices.count)"
        default:
            return nil
        }
    }
}

struct SidebarRow: View {
    var section: AppSection
    var badge: String?

    var body: some View {
        HStack(spacing: 8) {
            Label(section.title, systemImage: section.symbol)
            Spacer(minLength: 4)
            if let badge {
                Text(badge)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Palette.panelRaised)
                    .clipShape(Capsule())
                    .foregroundStyle(Palette.muted)
            }
        }
    }
}

// MARK: - Tuner bar

struct TunerBar: View {
    @EnvironmentObject private var model: AppModel
    @State private var frequencyText: String = ""

    private var spanLabel: String {
        Format.frequencyCompact(model.tuning.frequency)
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text("TUNED")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(Palette.muted)
                Text(spanLabel)
                    .font(.system(size: 24, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.text)
                    .contentTransition(.numericText())
            }

            HStack(spacing: 4) {
                stepButton("-1M", -1_000_000)
                stepButton("-100k", -100_000)
                stepButton("-10k", -10_000)
                stepButton("+10k", 10_000)
                stepButton("+100k", 100_000)
                stepButton("+1M", 1_000_000)
            }

            Divider().frame(height: 26).overlay(Palette.stroke)

            Picker("", selection: Binding(
                get: { model.tuning.mode },
                set: { newMode in
                    model.tuning.mode = newMode
                    model.tuning.bandwidth = max(newMode.requiredBandwidth,
                                                 newMode == .wfm ? 200_000 : model.tuning.bandwidth)
                    model.updateEngineConfiguration()
                }
            )) {
                ForEach(DemodulationMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 250)

            if model.tuning.mode == .wfm {
                Button {
                    model.tuning.stereo.toggle()
                    model.updateEngineConfiguration()
                } label: {
                    Text(model.tuning.stereo ? "STEREO" : "MONO")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(model.tuning.stereo ? Palette.accent : Palette.muted)
                }
                .buttonStyle(.plain)
                .help(model.pilotLocked ? "Pilot locked" : "19 kHz pilot not locked")
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: model.tuning.muted ? "speaker.slash" : "speaker.wave.2")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                Slider(value: Binding(
                    get: { Double(model.tuning.volume) },
                    set: { model.setVolume(Float($0)) }
                ), in: 0...1)
                .frame(width: 80)
                .controlSize(.mini)
            }

            Button {
                model.toggleRun()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.isRunning ? "stop.fill" : "play.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(model.isRunning ? "STOP" : "START")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(model.isRunning ? Palette.danger.opacity(0.18) : Palette.accent.opacity(0.16))
                .foregroundStyle(model.isRunning ? Palette.danger : Palette.accent)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(model.isRunning ? Palette.danger.opacity(0.5) : Palette.accent.opacity(0.5),
                                lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Palette.panel.opacity(0.4))
    }

    private func stepButton(_ label: String, _ delta: Double) -> some View {
        Button(label) {
            model.tune(model.tuning.frequency + delta)
        }
        .buttonStyle(.plain)
        .font(.system(size: 9, weight: .medium, design: .monospaced))
        .foregroundStyle(Palette.muted)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Palette.panelRaised)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - Status bar

struct StatusBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 18) {
            StatusItem(label: "RADIO", value: model.selectedDevice?.capabilities.summary ?? "—")
            StatusItem(label: "GAIN", value: String(format: "%.0f dB", model.tuning.gain))
            StatusItem(label: "SPAN", value: Format.bandwidth(model.spectrumSpan))
            StatusItem(label: "LEVEL", value: String(format: "%.0f dBFS", model.signalDBFS))
            Spacer()
            if model.recordingActive {
                HStack(spacing: 5) {
                    Circle().fill(Palette.danger).frame(width: 6, height: 6)
                    Text("REC")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(Palette.danger)
                }
            }
            Text(model.statusText)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        .background(Palette.panel.opacity(0.7))
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.stroke).frame(height: 1)
        }
    }
}

struct StatusItem: View {
    var label: String
    var value: String

    var body: some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.muted.opacity(0.7))
            Text(value)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.text.opacity(0.8))
        }
    }
}
