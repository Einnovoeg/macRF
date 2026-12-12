import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SDRKit
import CoreGraphics
import os

/// File types the save panel offers for each export format. GeoJSON keeps its
/// own extension, so a GIS tool recognises it; the JSON type is the fallback
/// when macOS does not know the extension.
extension ExportFormat {
    var contentTypes: [UTType] {
        switch self {
        case .csv:
            return [.commaSeparatedText]
        case .json:
            return [.json]
        case .geoJSON:
            return [UTType(filenameExtension: "geojson") ?? .json, .json]
        }
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case overview
    case spectrum
    case aircraft
    case decoders
    case alerts
    case ism
    case bluetooth
    case wifi
    case rfid
    case studio
    case broadcast
    case scanner
    case recordings
    case devices

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .spectrum: return "Spectrum"
        case .aircraft: return "Aircraft"
        case .decoders: return "Decoders"
        case .alerts: return "Alerts"
        case .ism: return "ISM devices"
        case .bluetooth: return "Bluetooth"
        case .wifi: return "Wi-Fi"
        case .rfid: return "RFID / NFC"
        case .studio: return "Remote studio"
        case .broadcast: return "Broadcast"
        case .scanner: return "Scanner"
        case .recordings: return "Recordings"
        case .devices: return "Radios"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .spectrum: return "waveform.path"
        case .aircraft: return "airplane"
        case .decoders: return "square.stack.3d.up"
        case .alerts: return "bell"
        case .ism: return "sensor.tag.radiowaves.forward"
        case .bluetooth: return "antenna.radiowaves.left.and.right"
        case .wifi: return "wifi"
        case .rfid: return "creditcard"
        case .studio: return "dot.radiowaves.left.and.right"
        case .broadcast: return "dot.radiowaves.right"
        case .scanner: return "magnifyingglass.circle"
        case .recordings: return "record.circle"
        case .devices: return "cable.connector"
        }
    }

    /// The sidebar is deliberately grouped by what the operator is doing, not
    /// by decoder implementation. This keeps a long feature list navigable.
    var sidebarGroup: SidebarGroup {
        switch self {
        case .overview, .spectrum, .scanner: return .listen
        case .aircraft, .decoders, .alerts, .ism, .bluetooth, .wifi, .rfid: return .decode
        case .studio: return .analyze
        case .broadcast: return .transmit
        case .recordings: return .library
        case .devices: return .hardware
        }
    }

    var findDetail: String {
        switch self {
        case .overview: return "Live spectrum, capabilities, recent decodes and radio status"
        case .spectrum: return "Waterfall, tuning, presets and band plan"
        case .aircraft: return "ADS-B at 1090 MHz on the map"
        case .decoders: return "Native and external decoders: APRS, POCSAG, rtl_433, AIS, ACARS"
        case .alerts: return "Rules and alerts for aircraft, EAS headers, pager keywords and new ISM devices"
        case .ism: return "rtl_433: weather stations, remotes, TPMS on 315/433/868/915 MHz"
        case .bluetooth: return "BLE and classic Bluetooth discovery, GATT and channel plan"
        case .wifi: return "2.4, 5 and 6 GHz Wi-Fi survey, channel occupancy and SDR coverage"
        case .rfid: return "RFID and NFC observation bands, coupling and radio coverage"
        case .studio: return "Sub-GHz burst fingerprint, timing and replay"
        case .broadcast: return "Generate a test signal and run pre-flight checks"
        case .scanner: return "Scan channels and log every signal heard"
        case .recordings: return "IQ recordings with SigMF metadata"
        case .devices: return "Attached radios, published capabilities and second receiver"
        }
    }
}

enum SidebarGroup: String, CaseIterable, Identifiable {
    case listen = "Listen"
    case decode = "Decode"
    case analyze = "Analyze"
    case transmit = "Transmit"
    case library = "Library"
    case hardware = "Hardware"

    var id: String { rawValue }

    var sections: [AppSection] {
        AppSection.allCases.filter { $0.sidebarGroup == self }
    }
}

/// A task-first entry point on the overview. It names an outcome, not a DSP
/// block, so a new operator can start with aircraft or weather instead of
/// knowing which demodulator and decoder to combine.
///
/// `feature` is used only for capability reporting. Opening a workflow never
/// claims that a decoder exists: capture-only and helper-backed workflows keep
/// their honest labels.
enum SignalWorkflow: String, CaseIterable, Identifiable {
    case voice
    case aircraft
    case ships
    case sensors
    case weather
    case satellites
    case television
    case gnss
    case remotes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .voice: return "Airband voice"
        case .aircraft: return "Aircraft"
        case .ships: return "Marine traffic"
        case .sensors: return "Smart devices"
        case .weather: return "Weather radio"
        case .satellites: return "Weather satellites"
        case .television: return "TV & DAB"
        case .gnss: return "GNSS / GPS"
        case .remotes: return "RF fingerprints"
        }
    }

    var detail: String {
        switch self {
        case .voice: return "121.5 MHz AM airband and nearby voice channels"
        case .aircraft: return "ADS-B positions, callsigns and altitude at 1090 MHz"
        case .ships: return "AIS vessel traffic through AIS-catcher"
        case .sensors: return "Weather stations, meters, TPMS and remotes"
        case .weather: return "NOAA Weather Radio with SAME alert headers"
        case .satellites: return "NOAA/Meteor image downlinks; capture and external decode"
        case .television: return "ATSC, DVB-T, ISDB-T and DAB channel capture"
        case .gnss: return "GPS L1 capture; an external correlator is required"
        case .remotes: return "Sub-GHz OOK/FSK burst timing and fixed-code analysis"
        }
    }

    var symbol: String {
        switch self {
        case .voice: return "waveform"
        case .aircraft: return "airplane"
        case .ships: return "ferry"
        case .sensors: return "sensor.tag.radiowaves.forward"
        case .weather: return "cloud.sun"
        case .satellites: return "satellite"
        case .television: return "tv"
        case .gnss: return "location"
        case .remotes: return "dot.radiowaves.left.and.right"
        }
    }

    var feature: ReceiverFeature {
        switch self {
        case .voice: return .audio
        case .aircraft: return .adsb
        case .ships: return .ais
        case .sensors: return .ism
        case .weather: return .eas
        case .satellites: return .apt
        case .television: return .tv
        case .gnss: return .gps
        case .remotes: return .ook
        }
    }
}

/// The tuner's live state. One value keeps the toolbar, pipeline and scanner in
/// agreement instead of scattering the same numbers.
struct TuningState {
    var frequency: Double
    var mode: DemodulationMode
    var bandwidth: Double
    var gain: Double
    var squelch: Float
    var decoders: Set<ReceiverFeature>
    var stereo: Bool
    var deemphasisUS: Bool
    var volume: Float
    var muted: Bool

    init(frequency: Double = 98e6,
         mode: DemodulationMode = .wfm,
         bandwidth: Double = 200_000,
         gain: Double = 24,
         squelch: Float = -55,
         decoders: Set<ReceiverFeature> = [],
         stereo: Bool = true,
         deemphasisUS: Bool = true,
         volume: Float = 0.8,
         muted: Bool = false) {
        self.frequency = frequency
        self.mode = mode
        self.bandwidth = bandwidth
        self.gain = gain
        self.squelch = squelch
        self.decoders = decoders
        self.stereo = stereo
        self.deemphasisUS = deemphasisUS
        self.volume = volume
        self.muted = muted
    }
}

/// One recorded SigMF pair on disk, as listed in the Recordings section.
struct RecordingItem: Identifiable {
    let id = UUID()
    var url: URL
    var name: String
    var centerFrequency: Double
    var sampleRate: Double
    var samples: Int
    var createdAt: Date
}

/// Cancellation shared with the offline analysis thread. It is deliberately
/// independent of the main actor so stopping a large capture never waits for
/// another chunk to finish.
private final class RecordingPlaybackJob: @unchecked Sendable {
    let id = UUID()
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// A carrier the operator can use as a frequency reference for clock
/// calibration.
///
/// Every entry must be something that is on the air now and stays on the air:
/// a measurement of a signal that is not there reads as noise, and macRF refuses
/// it rather than storing a number it cannot justify.
struct ClockReference: Identifiable, Hashable {
    var id: String
    var label: String
    var frequency: Double
    /// Plain-language note shown under the picker: where it works and what it
    /// costs in accuracy.
    var note: String
    var isCustom: Bool = false

    static let presets: [ClockReference] = [
        ClockReference(id: "noaa-162550",
                       label: "NOAA weather 162.550 MHz",
                       frequency: 162.55e6,
                       note: "United States. A weather station sends a steady carrier day and night, which makes it the easiest reference here."),
        ClockReference(id: "noaa-162475",
                       label: "NOAA weather 162.475 MHz",
                       frequency: 162.475e6,
                       note: "United States. Use the strongest of the weather channels you can hear."),
        ClockReference(id: "noaa-162400",
                       label: "NOAA weather 162.400 MHz",
                       frequency: 162.4e6,
                       note: "United States. The same network on another channel, in case 162.550 is occupied."),
        ClockReference(id: "wwv-10",
                       label: "WWV time signal 10 MHz",
                       frequency: 10e6,
                       note: "Worldwide shortwave. Needs an HF-capable radio and a reasonable antenna; the carrier runs around the clock."),
        ClockReference(id: "chu-7850",
                       label: "CHU time signal 7.850 MHz",
                       frequency: 7.85e6,
                       note: "Canada. HF again: only useful if the radio tunes shortwave and can hear Ottawa."),
        ClockReference(id: "custom",
                       label: "Custom carrier",
                       frequency: 0,
                       note: "Type the frequency of any steady carrier you know is on the air: a pager transmitter, a repeater, an FM station. A narrow carrier measures better than a wide FM signal.",
                       isCustom: true)
    ]
}

/// The app's single source of truth for hardware, decoders and every screen.
/// It never fabricates a device, a capability or a decoded value: when nothing
/// is attached or nothing decoded, the published state says exactly that.
@MainActor
final class AppModel: ObservableObject {
    // MARK: - Published state

    /// Radios is the landing screen: it is where the attached hardware, its
    /// capabilities and the second-radio job picker live. `--section <rawValue>`
    /// still opens any other screen.
    @Published var section: AppSection = .devices
    @Published var tuning = TuningState()
    @Published private(set) var devices: [DeviceDescriptor] = []
    @Published var selectedDeviceID: String? {
        didSet {
            guard oldValue != selectedDeviceID else { return }
            UserDefaults.standard.set(selectedDeviceID, forKey: Self.selectedRadioKey)
            radioTestResult = nil
            if isRunning { restartIfRunning() }
        }
    }
    @Published var secondaryDeviceID: String?
    /// The job the second radio runs. Any decoder with a native implementation
    /// can be chosen, so two radios can do two different jobs at once.
    @Published var secondaryTaskKind: RadioTaskKind = .adsb {
        didSet {
            guard oldValue != secondaryTaskKind else { return }
            UserDefaults.standard.set(secondaryTaskKind.rawValue, forKey: Self.secondaryTaskKey)
            // A running job is restarted on the new decoder instead of silently
            // keeping the old one while the picker shows the new one.
            if secondaryRunning {
                stopSecondary()
                startSecondary()
            }
        }
    }
    /// What the second radio was given, with the planner's reason. Nil while it
    /// is not running.
    @Published private(set) var secondaryAssignment: RadioAssignment?
    @Published private(set) var usbSDRs: [AttachedSDR] = []
    @Published private(set) var soapyAvailable = false
    /// True from the first enumeration request until its result is applied, so
    /// the UI says "scanning" instead of claiming SoapySDR is missing.
    @Published private(set) var enumerating = false
    @Published private(set) var soapyError = ""
    @Published private(set) var isRunning = false
    @Published private(set) var scanning = false
    @Published private(set) var secondaryRunning = false
    @Published private(set) var remoteRunning = false
    @Published private(set) var remoteError: String?
    @Published private(set) var remoteAssignment: RadioAssignment?
    @Published var statusText = "No radio"
    @Published var lastError: String?
    @Published private(set) var signalDBFS: Float = -160
    @Published private(set) var pilotLocked = false
    @Published private(set) var spectrum: [Float] = []
    @Published private(set) var spectrumSpan: Double = 0
    @Published private(set) var waterfallRows: [[Float]] = []
    @Published private(set) var messages: [DecodedMessage] = []
    @Published private(set) var aircraft: [AircraftTrack] = []
    @Published private(set) var bursts: [OOKBurst] = []
    /// What the OOK detector can currently hear, so the studio shows a measured
    /// floor and weak captures instead of an unexplained empty list.
    @Published private(set) var ookSensitivity: OOKSensitivity?
    @Published var selectedAircraft: String?
    @Published private(set) var recordings: [RecordingItem] = []
    @Published private(set) var recordingActive = false
    @Published private(set) var playbackName: String?
    @Published private(set) var playbackRunning = false
    @Published private(set) var playbackProgress: Double = 0
    @Published private(set) var playbackDetail = ""
    @Published var signalLog = SignalLog()
    /// Stored clock corrections, one per radio identity.
    @Published private(set) var clockBook = ClockCalibrationBook()
    /// The carrier chosen for the next measurement.
    @Published var clockReference = ClockReference.presets[0]
    /// Frequency used when `clockReference` is the custom entry, in MHz.
    @Published var clockCustomMHz: Double = 100
    /// The last finished measurement, kept until it is stored or discarded.
    @Published private(set) var clockMeasurement: ClockMeasurement?
    /// Which radio produced `clockMeasurement`. A reading is only ever stored
    /// against the radio it was measured on, so a device change between measure
    /// and store cannot write the wrong correction.
    @Published private(set) var clockMeasuredDeviceID: String?
    @Published private(set) var clockMeasuring = false
    /// Why the last measurement produced nothing. Cleared on the next attempt.
    @Published private(set) var clockError: String?
    /// Rules the operator wrote. Every change is saved and handed to the engine.
    @Published var alertRules: [AlertRule] = [] {
        didSet {
            alertEngine.setRules(alertRules)
            // Loading at launch must not write the empty list back over the
            // saved rules before the stored log has been read.
            guard !loadingAlerts else { return }
            saveAlertSettings()
        }
    }
    /// Alerts that fired, newest first. Kept across launches.
    @Published private(set) var alerts: [AlertEvent] = []
    /// Plain-language permission state for macOS notifications.
    @Published private(set) var notificationStatus = "Notifications are not enabled yet."
    @Published private(set) var notificationsRequested = false
    @Published var scanner: SDRKit.Scanner
    @Published var ismBand: ISMBand = .m433
    @Published private(set) var ismDevices: [ISMDevice] = []
    @Published private(set) var ismLog: [String] = []
    @Published private(set) var ismFrameCount = 0
    @Published private(set) var ismRunning = false
    @Published var ismError: String?
    @Published private(set) var rtl433Banner = ""
    @Published private(set) var rtl433Checked = false
    private var rtl433Checking = false
    private var rtl433Generation = 0
    @Published private(set) var toolLog: [String] = []
    @Published private(set) var toolRunning = false
    @Published var externalTools = ExternalToolSettings() {
        didSet {
            externalTools.save()
            if oldValue.rtl433Path != externalTools.rtl433Path {
                // A different helper binary means a different banner, plan and
                // readiness answer. Do not let the previous binary's answer
                // survive a settings change.
                invalidateRTL433Check()
                detectRTL433()
            }
        }
    }
    @Published private(set) var receiverLocation: GeoPoint?
    @Published var region: Region = .unitedStates {
        didSet { UserDefaults.standard.set(region.rawValue, forKey: Self.regionKey) }
    }
    @Published private(set) var acknowledgment = false
    @Published var showFind = false
    @Published private(set) var radioTestResult: String?
    @Published var transmitPlan = TransmitPlan(frequency: 433.92e6)
    let bluetooth = BluetoothModel()
    let wifi = WiFiModel()

    // MARK: - Persistence keys

    private static let selectedRadioKey = "macrf.selected-radio"
    private static let signalLogKey = "macrf.signal-log"
    private static let clockBookKey = "macrf.clock-calibration"
    private static let alertKey = "macrf.alerts"
    private static let secondaryTaskKey = "macrf.secondary-task"
    private static let receiverLatitudeKey = "macrf.receiver-latitude"
    private static let receiverLongitudeKey = "macrf.receiver-longitude"
    private static let acknowledgmentKey = "macrf.transmit-acknowledged"
    private static let regionKey = "macrf.region"

    // MARK: - Private state

    private let waterfallBuffer = WaterfallBuffer(width: 512, height: 160)
    private var engine: RadioEngine?
    private var secondaryEngine: RadioEngine?
    private var remoteEngine: RadioEngine?
    private var pendingCalibration = false
    private var powerSamples: [Float] = []
    /// Two-second evidence line while a receiver runs: tuned frequency, real
    /// sample rate, samples read and audio frames the output device consumed.
    private var statsTimer: Timer?
    /// Set by `--calibrate`: store the first plausible measurement, so a
    /// headless check can prove the correction persists.
    private var autoStoreClockMeasurement = false
    /// Launch arguments are applied once, after the first enumeration, because
    /// tuning and measuring both need the radio's published ranges.
    private var launchArgumentsApplied = false
    private var traffic = TrafficLedger()
    private var messageFeed = MessageFeed()
    private var primarySourceName: String?
    private var secondarySourceName: String?
    private var slots = ReceiverSlots()
    private var audioOutput: AudioOutput?
    /// Test seam for the radio itself. The app leaves this nil and every engine
    /// opens a real `SoapyIQSource`; a test supplies a simulated source so a job
    /// can be started and fed without hardware.
    var sourceFactory: ((DeviceDescriptor) -> IQSource)?
    private let recordingSink = RecordingSink()
    private var playbackJob: RecordingPlaybackJob?
    private var burstHistory: [OOKBurst] = []
    private var toolSession: ExternalDecoderSession?
    /// Identifies the live ISM child; callbacks from a replaced session are
    /// ignored instead of landing in a new run's table.
    private var ismSessionToken = UUID()
    private let soapy = SoapyBridge()
    private var alertEngine = AlertEngine()
    private var loadingAlerts = false
    /// Aircraft rules are swept at most twice a second: enough to feel live, and
    /// far less work than matching every track in every 20 Hz update.
    private var lastAlertSweep = Date.distantPast
    /// Created on first use, so a headless run path never touches
    /// UserNotifications.
    private lazy var notifier = AlertNotifier()
    private let logger = Logger(subsystem: "dev.macrf.receiver", category: "radios")
    private var bootstrapped = false
    private var hasEnumeratedOnce = false
    private var pendingStart = false
    private var pendingRemoteStart = false
    /// Set when activation arrives while an enumeration is still running.
    private var retryEnumerationOnActivation = false

    // MARK: - Init

    /// `devices` is an injection seam for headless checks. The app itself always
    /// constructs `AppModel()` and fills this from Soapy. An injected list also
    /// counts as a finished enumeration, and no audio device is opened, so a
    /// test can start a receiver without hardware or a speaker.
    init(devices: [DeviceDescriptor] = [], selectedDeviceID: String? = nil) {
        scanner = SDRKit.Scanner(scanList: .fmBroadcast())
        audioOutput = devices.isEmpty ? AudioOutput() : nil
        self.devices = devices
        self.selectedDeviceID = selectedDeviceID ?? devices.first?.id
        if !devices.isEmpty { hasEnumeratedOnce = true }
        if let raw = Self.requestedSection(), let requested = AppSection(rawValue: raw) {
            section = requested
        }
    }

    /// `--section radios` opens the app on a given screen, so a launch can land
    /// on the panel it is meant to show. No other behaviour changes.
    private static func requestedSection() -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--section"),
              index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    deinit {
        engine?.stop()
        secondaryEngine?.stop()
        remoteEngine?.stop()
    }

    // MARK: - Derived

    /// The one place an engine gets its radio, so the simulated path and the
    /// hardware path cannot drift apart.
    func makeSource(_ device: DeviceDescriptor) -> IQSource {
        if let sourceFactory { return sourceFactory(device) }
        return SoapyIQSource(descriptor: device, bridge: soapy,
                             correctionPPM: clockBook.ppm(for: device.id))
    }

    var selectedDevice: DeviceDescriptor? {
        devices.first { $0.id == selectedDeviceID }
    }

    var secondaryDevice: DeviceDescriptor? {
        devices.first { $0.id == secondaryDeviceID }
    }

    /// Jobs the second radio can run: the ones with a decoder inside SDRKit.
    /// Audio is left out because only the primary receiver owns the speaker, and
    /// ISM is left out because rtl_433 takes the radio for itself.
    var secondaryTaskKinds: [RadioTaskKind] {
        RadioTaskKind.allCases.filter { $0.feature.hasNativeDecoder && $0 != .audio }
    }

    /// Title of the job the second radio is running, or would run.
    var secondaryTaskTitle: String {
        secondaryAssignment?.task.kind.title ?? secondaryTaskKind.title
    }

    var capabilities: DeviceCapabilities {
        selectedDevice?.capabilities ?? .none
    }

    var availableFeatures: [ReceiverFeature] {
        CapabilityEngine.availableFeatures(on: capabilities)
    }

    var remoteAnalysisRunning: Bool { remoteRunning }

    /// The rate handed to the radio. Preferred per mode, then capped by what
    /// the device published; never a rate the radio did not report it can take.
    var preferredSampleRate: Double {
        let desired: Double
        if tuning.decoders.contains(.adsb) {
            desired = 2_400_000
        } else if tuning.decoders.contains(.ook) {
            desired = 2_000_000
        } else if tuning.mode == .wfm {
            desired = 1_024_000
        } else if tuning.bandwidth >= 1_000_000 {
            // Wideband survey tuning (Wi-Fi channels): ask for the channel
            // width itself instead of the audio-sized default.
            desired = tuning.bandwidth
        } else {
            desired = max(tuning.mode.requiredBandwidth * 4, 240_000)
        }
        let maximum = capabilities.maxSampleRate
        guard maximum > 0 else { return desired }
        return min(desired, maximum)
    }

    private var openDeviceIDs: Set<String> { slots.ids }

    private var remoteFrequency: Double {
        remoteAssignment?.task.frequency ?? 433.92e6
    }

    /// The open handle of the radio that can actually transmit here: the
    /// studio's hunting radio first, then the primary receiver.
    private var captureSource: SoapyIQSource? {
        if let source = remoteEngine?.source as? SoapyIQSource { return source }
        return engine?.source as? SoapyIQSource
    }

    // MARK: - Bootstrap and devices

    func bootstrap() {
        guard !bootstrapped else { return }
        bootstrapped = true

        externalTools = .load()
        if let raw = UserDefaults.standard.string(forKey: Self.regionKey),
           let stored = Region(rawValue: raw) {
            region = stored
        }
        acknowledgment = UserDefaults.standard.bool(forKey: Self.acknowledgmentKey)
        if let id = UserDefaults.standard.string(forKey: Self.selectedRadioKey) {
            selectedDeviceID = id
        }
        if let latitude = UserDefaults.standard.object(forKey: Self.receiverLatitudeKey) as? Double,
           let longitude = UserDefaults.standard.object(forKey: Self.receiverLongitudeKey) as? Double {
            receiverLocation = GeoPoint(latitude: latitude, longitude: longitude)
        }
        if let data = UserDefaults.standard.data(forKey: Self.signalLogKey),
           let stored = try? JSONDecoder().decode(SignalLog.self, from: data) {
            signalLog = stored
        }
        if let data = UserDefaults.standard.data(forKey: Self.clockBookKey) {
            clockBook = ClockCalibrationBook.decoded(from: data)
        }
        if let raw = UserDefaults.standard.string(forKey: Self.secondaryTaskKey),
           let stored = RadioTaskKind(rawValue: raw) {
            secondaryTaskKind = stored
        }
        if let data = UserDefaults.standard.data(forKey: Self.alertKey) {
            let saved = AlertSettings.decoded(from: data)
            loadingAlerts = true
            alerts = Array(saved.events.prefix(100))
            notificationsRequested = saved.notificationsRequested
            alertRules = saved.rules
            loadingAlerts = false
        }
        notifier.status { [weak self] text in
            self?.notificationStatus = text
        }
        loadRecordings()
        // rtl_433 lives on the same removable volume as Homebrew. Checking it at
        // launch would ask macOS for access to that volume before the operator
        // asks for ISM decoding at all, so the check waits for the ISM screen.
        refreshDevices()
    }

    /// macOS can suspend the first enumeration while it asks for access to
    /// the removable volume that holds Homebrew. That enumeration may finish
    /// with no radios even though the grant is now in place. Once the app is
    /// active again, look once more; never stack a second scan on a live one.
    func applicationDidBecomeActive() {
        guard bootstrapped, devices.isEmpty else { return }
        if enumerating {
            retryEnumerationOnActivation = true
            return
        }
        guard hasEnumeratedOnce else { return }
        refreshDevices()
    }

    func refreshDevices() {
        guard !enumerating else { return }
        enumerating = true
        statusText = "Looking for radios…"
        // SoapyBridge is a stateless wrapper over the C shim; the background
        // closure only calls enumerate() and reads isAvailable/lastError.
        nonisolated(unsafe) let bridge = soapy
        let attached = USBProbe.attachedSDRs()
        DispatchQueue.global(qos: .userInitiated).async {
            let found = bridge.enumerate()
            let available = bridge.isAvailable
            let error = available ? "" : bridge.lastError
            DispatchQueue.main.async {
                self.applyEnumeration(found: found,
                                      usb: attached,
                                      available: available,
                                      error: error)
            }
        }
    }

    /// Applies an enumeration result. Internal so sequencing tests can drive
    /// the same transition the background enumeration uses.
    func applyEnumeration(found: [DeviceDescriptor],
                                  usb: [AttachedSDR],
                                  available: Bool,
                                  error: String) {
        let retryAfterActivation = retryEnumerationOnActivation
        retryEnumerationOnActivation = false
        enumerating = false
        hasEnumeratedOnce = true
        devices = found
        usbSDRs = usb
        soapyAvailable = available
        soapyError = error

        if let id = selectedDeviceID, found.contains(where: { $0.id == id }) {
            // Keep the operator's choice.
        } else {
            if isRunning { stop() }
            selectedDeviceID = found.first?.id
        }

        statusText = Self.radioSummary(count: found.count, soapyAvailable: available)
        // A `--receive` launch can act only now: the radio's ranges arrived
        // with this enumeration, and measuring the clock refuses an unknown one.
        applyLaunchArguments()
        if retryAfterActivation && found.isEmpty {
            refreshDevices()
        }
        if pendingStart {
            pendingStart = false
            start()
        }
        if pendingRemoteStart {
            pendingRemoteStart = false
            startRemoteAnalysis()
        }
    }

    /// The footer/status line after enumeration. With one RTL-SDR attached
    /// macRF shows "1 radio ready", and never invents a radio it did not find.
    static func radioSummary(count: Int, soapyAvailable: Bool) -> String {
        if count == 0 {
            return soapyAvailable ? "No radio detected" : "SoapySDR not installed"
        }
        return count == 1 ? "1 radio ready" : "\(count) radios ready"
    }

    func selectDevice(_ id: String) {
        guard id != selectedDeviceID else { return }
        if secondaryRunning, secondaryDeviceID == id {
            stopSecondary()
        }
        selectedDeviceID = id
    }

    func hasSoapyDriver(_ vendor: SDRUSBVendor) -> Bool {
        devices.contains { $0.driver.lowercased() == vendor.soapyDriver.lowercased() }
    }

    // MARK: - Running

    func toggleRun() {
        isRunning ? stop() : start()
    }

    func start() {
        guard !isRunning else { return }
        if playbackRunning { stopPlayback() }
        if playbackName != nil { clearPlaybackResults() }
        if !hasEnumeratedOnce || enumerating {
            pendingStart = true
            refreshDevices()
            return
        }
        guard let device = selectedDevice else {
            lastError = "Connect an SDR and choose it in the toolbar. macRF has no virtual radio."
            return
        }
        guard slots.claim(device.id, for: .primary) else {
            lastError = "\(device.displayName) is already running the second receiver. Stop it first."
            return
        }

        let source = makeSource(device)
        let rate = preferredSampleRate
        let configuration = makeConfiguration(sampleRate: rate)
        let sourceName = device.displayName
        let engine = RadioEngine(source: source, configuration: configuration)
        engine.setReceiverLocation(receiverLocation)

        engine.onUpdate = { [weak self] update in
            guard let self else { return }
            if let frame = update.spectrum {
                self.spectrum = frame.bins
                self.spectrumSpan = frame.span
                self.waterfallBuffer.append(frame)
                self.waterfallRows = self.waterfallBuffer.snapshot()
            }
            self.signalDBFS = update.signalDBFS
            self.pilotLocked = update.pilotLocked
            self.powerSamples.append(update.signalDBFS)
            if self.powerSamples.count > 240 {
                self.powerSamples.removeFirst(self.powerSamples.count - 240)
            }
            if self.pendingCalibration, self.powerSamples.count >= 40 {
                self.pendingCalibration = false
                self.finishCalibration()
            }
            self.ingest(update.messages, from: sourceName)
            // Empty is a real snapshot: this radio currently hears nothing, so
            // its own tracks go away while the other radio's stay.
            self.ingest(update.aircraft, from: sourceName)
            self.appendBursts(update.bursts)
            self.ookSensitivity = update.ookSensitivity
            if self.scanning {
                self.advanceScanner()
            }
        }
        engine.onFailure = { [weak self] message in
            guard let self else { return }
            self.lastError = message
            self.statusText = "Radio stopped: \(message)"
            self.isRunning = false
            // A dead engine no longer owns the radio or its tracks, otherwise
            // the device would stay claimed and its traffic would never expire.
            self.slots.release(.primary)
            self.forgetTracks(from: self.primarySourceName)
            self.primarySourceName = nil
        }

        do {
            try engine.start(gain: tuning.gain)
            self.engine = engine
            primarySourceName = sourceName
            isRunning = true
            // The radio reported its real ranges when it opened: publish them
            // so the capability chips and transmit gate use measured values.
            if let index = devices.firstIndex(where: { $0.id == device.id }) {
                devices[index].capabilities = source.descriptor.capabilities
                devices[index].capabilitySource = .soapyObserved
            }
            audioOutput?.attach(ring: engine.audio, sampleRate: configuration.audioRate)
            audioOutput?.setVolume(tuning.muted ? 0 : tuning.volume)
            audioOutput?.start()
            statusText = "Receiving \(Format.frequency(tuning.frequency)) \(tuning.mode.displayName)"
            logger.info("started \(sourceName, privacy: .public) frequency_hz=\(self.tuning.frequency, privacy: .public) sample_rate=\(rate, privacy: .public)")
            startStatsLogging()
        } catch {
            // The device never started, so it must not stay claimed.
            slots.release(.primary)
            lastError = error.localizedDescription
            statusText = "Could not start: \(error.localizedDescription)"
        }
    }

    func stop() {
        if recordingActive { finishRecording() }
        engine?.tap = nil
        engine?.stop()
        engine = nil
        audioOutput?.stop()
        stopStatsLogging()
        slots.release(.primary)
        forgetTracks(from: primarySourceName)
        primarySourceName = nil
        isRunning = false
        scanning = false
        scanner.stop()
        pilotLocked = false
        ookSensitivity = nil
        statusText = "Stopped"
    }

    func restartIfRunning() {
        guard isRunning else { return }
        stop()
        start()
    }

    // MARK: - Second radio

    func toggleSecondary() {
        secondaryRunning ? stopSecondary() : startSecondary()
    }

    private func startSecondary() {
        if playbackRunning { stopPlayback() }
        let task = RadioTask(kind: secondaryTaskKind)
        guard !devices.isEmpty else {
            statusText = "Connect a second radio to run \(task.kind.title) at the same time."
            return
        }

        let device: DeviceDescriptor
        let rate: Double
        var reason: String
        if let chosen = secondaryDevice {
            // An explicit choice is respected, but only when the radio can do
            // the job. A refusal names the reason instead of starting something
            // that cannot decode.
            guard chosen.id != selectedDeviceID || !isRunning else {
                statusText = "That radio is already the primary receiver."
                return
            }
            if chosen.capabilities.isKnown {
                let availability = CapabilityEngine.evaluate(task.kind.feature, on: chosen.capabilities)
                guard availability.isAvailable else {
                    statusText = "\(chosen.displayName) cannot run \(task.kind.title): \(availability.reason ?? "not supported")"
                    return
                }
                guard chosen.capabilities.canTune(task.frequency) else {
                    statusText = "\(chosen.displayName) does not cover \(Format.frequency(task.frequency))."
                    return
                }
            }
            device = chosen
            rate = RadioPlanner.sampleRate(for: task, on: chosen)
            reason = "Chosen in Radios; \(task.kind.title) at \(Format.frequency(task.frequency))"
        } else {
            switch RadioPlanner.assign(task, among: devices, inUse: openDeviceIDs) {
            case .success(let assignment):
                device = assignment.device
                rate = assignment.sampleRate
                reason = assignment.reason
            case .failure(let failure):
                statusText = failure.message(for: task)
                return
            }
        }

        guard slots.claim(device.id, for: .secondary) else {
            statusText = "\(device.displayName) is already in use."
            return
        }

        let source = makeSource(device)
        let configuration = PipelineConfiguration(centerFrequency: task.frequency,
                                                  sampleRate: rate,
                                                  mode: task.mode,
                                                  bandwidth: task.bandwidth,
                                                  decoders: task.decoders)
        let sourceName = device.displayName
        let engine = RadioEngine(source: source, configuration: configuration)
        engine.setReceiverLocation(receiverLocation)
        engine.onUpdate = { [weak self] update in
            guard let self else { return }
            self.ingest(update.aircraft, from: sourceName)
            self.ingest(update.messages, from: sourceName)
        }
        engine.onFailure = { [weak self] message in
            guard let self else { return }
            self.lastError = message
            self.secondaryRunning = false
            self.slots.release(.secondary)
            self.forgetTracks(from: self.secondarySourceName)
            self.secondarySourceName = nil
        }

        do {
            try engine.start(gain: tuning.gain)
            secondaryEngine = engine
            secondarySourceName = sourceName
            secondaryRunning = true
            secondaryAssignment = RadioAssignment(device: device,
                                                  task: task,
                                                  sampleRate: rate,
                                                  reason: reason)
            statusText = "\(task.kind.title) on \(device.displayName)"
        } catch {
            slots.release(.secondary)
            secondaryAssignment = nil
            lastError = error.localizedDescription
        }
    }

    private func stopSecondary() {
        secondaryEngine?.stop()
        secondaryEngine = nil
        slots.release(.secondary)
        forgetTracks(from: secondarySourceName)
        secondarySourceName = nil
        secondaryRunning = false
        secondaryAssignment = nil
    }

    // MARK: - Scanner

    func toggleScan() {
        if scanning {
            scanning = false
            scanner.stop()
            statusText = "Scan stopped"
            return
        }
        guard isRunning else {
            lastError = "Start the receiver before scanning."
            return
        }
        scanner.start()
        scanning = true
        pendingCalibration = false
        powerSamples.removeAll()
        statusText = "Scanning \(scanner.scanList.name)"
        if let channel = scanner.current {
            applyBand(frequency: channel.frequency,
                      mode: channel.mode,
                      bandwidth: channel.bandwidth,
                      decoders: channel.decoder.map { [$0] } ?? [])
            updateEngineConfiguration()
        }
    }

    private func advanceScanner() {
        switch scanner.tick(signalDBFS: signalDBFS) {
        case .tune(let channel):
            applyBand(frequency: channel.frequency,
                      mode: channel.mode,
                      bandwidth: channel.bandwidth,
                      decoders: channel.decoder.map { [$0] } ?? [])
            updateEngineConfiguration()
        case .hold(let channel):
            applyBand(frequency: channel.frequency,
                      mode: channel.mode,
                      bandwidth: channel.bandwidth,
                      decoders: channel.decoder.map { [$0] } ?? [])
            updateEngineConfiguration()
            // One log entry per encounter: the rest of the dwell is `.stay`.
            signalLog.record(channel, dBFS: signalDBFS)
            saveSignalLog()
        case .stay, .idle:
            break
        }
    }

    func loadScanList(_ list: ScanList) {
        scanner.stop()
        scanner.scanList = list
        statusText = "\(list.name): \(list.channels.count) channels"
        if scanning, let channel = scanner.current {
            applyBand(frequency: channel.frequency,
                      mode: channel.mode,
                      bandwidth: channel.bandwidth,
                      decoders: channel.decoder.map { [$0] } ?? [])
            updateEngineConfiguration()
        }
    }

    func calibrateSquelch() {
        powerSamples.removeAll()
        pendingCalibration = true
        if !isRunning { start() }
        statusText = "Measuring the noise floor…"
    }

    private func finishCalibration() {
        let samples = powerSamples
        powerSamples.removeAll()
        guard let floor = SDRKit.Scanner.noiseFloor(samples) else {
            statusText = "Noise floor could not be measured"
            return
        }
        if let recommended = SDRKit.Scanner.recommendedSquelch(from: samples) {
            scanner.squelchDBFS = recommended
            tuning.squelch = recommended
            statusText = String(format: "Noise floor %.0f dBFS · squelch %.0f dBFS", floor, recommended)
        } else {
            statusText = String(format: "Noise floor %.0f dBFS", floor)
        }
    }

    // MARK: - Clock calibration

    /// The frequency the open radio was last given, after its clock correction.
    /// Nil when no radio is open, so the panel never invents a number.
    var tunerFrequency: Double? {
        (engine?.source as? SoapyIQSource)?.lastTunedHz
    }

    /// The stored correction for one radio, if the operator measured one.
    func clockCalibration(for deviceID: String?) -> ClockCalibration? {
        guard let deviceID else { return nil }
        return clockBook[deviceID]
    }

    /// The carrier the next measurement will use, with the custom entry turned
    /// into a frequency in Hz.
    var clockReferenceFrequency: Double {
        clockReference.isCustom ? clockCustomMHz * 1e6 : clockReference.frequency
    }

    /// A slow rate gives a narrow FFT bin, and a narrow bin makes the reading
    /// precise. A radio that cannot go this low is asked for its published
    /// minimum instead, and the panel reports the coarser resolution that
    /// follows.
    static func calibrationSampleRate(for capabilities: DeviceCapabilities) -> Double {
        var rate = 250_000.0
        if capabilities.minSampleRate > rate { rate = capabilities.minSampleRate }
        if capabilities.maxSampleRate > 0 { rate = min(rate, capabilities.maxSampleRate) }
        return rate
    }

    /// Measures the selected radio's clock against a known carrier.
    ///
    /// Measuring needs the radio to itself, so a running receiver is stopped and
    /// started again afterwards. Nothing is stored here: the operator sees the
    /// reading first and decides whether it is worth keeping.
    func measureClock() {
        guard !clockMeasuring else { return }
        guard let device = selectedDevice else {
            clockError = "Connect a radio first."
            return
        }
        let reference = clockReferenceFrequency
        guard reference > 0 else {
            clockError = "Type a carrier frequency in MHz first."
            return
        }
        guard device.capabilities.isKnown else {
            clockError = "macRF does not know this radio's ranges yet. Start the receiver once, then measure."
            return
        }
        guard device.capabilities.canTune(reference) else {
            clockError = "\(device.displayName) cannot tune \(Format.frequency(reference)). Pick a carrier inside its range."
            return
        }
        // The main receiver is ours to stop for the measurement. Any other
        // slot (second radio, Remote Studio) is a running job the operator did
        // not ask this panel to end.
        if let holder = slots.holder(of: device.id), holder != .primary {
            clockError = "\(device.displayName) is in use by \(holder.title). Stop it first."
            return
        }

        let wasRunning = isRunning
        let wasScanning = scanning
        if wasScanning { toggleScan() }
        if wasRunning { stop() }

        clockMeasuring = true
        clockError = nil
        clockMeasurement = nil
        clockMeasuredDeviceID = nil
        statusText = "Measuring the clock against \(Format.frequency(reference))…"

        let rate = Self.calibrationSampleRate(for: device.capabilities)
        // A calibration capture is a measurement, not a listening session: use
        // the radio's top gain so a weak reference carrier clears the 18 dB
        // signal-to-noise gate instead of being read as "no carrier".
        let gain = device.capabilities.gainRangeDB.upperBound
        // Read the stored correction on the main actor; the capture below runs on
        // a worker queue and must not touch app state.
        let correction = clockBook.ppm(for: device.id)
        nonisolated(unsafe) let bridge = soapy

        DispatchQueue.global(qos: .userInitiated).async {
            var reading: CarrierReading?
            var failure: String?
            do {
                // Tune the radio off the carrier on purpose. An RTL-SDR puts a
                // DC spike at its tuning centre, and a carrier parked there is
                // hidden by it: the FFT then reports the spike as a perfect
                // zero-ppm reading. 40 kHz is well outside the spike and still
                // inside the measurement's ±50 kHz search window.
                let loOffset = 40_000.0
                let source = SoapyIQSource(descriptor: device, bridge: bridge,
                                           correctionPPM: correction)
                try source.open(centerFrequency: reference + loOffset, sampleRate: rate, gain: gain)
                var block = IQBlock()
                var collected = IQBlock()
                collected.reserveCapacity(65_536)
                let wanted = 48_000
                let deadline = Date().addingTimeInterval(3)
                while Date() < deadline && collected.count < wanted {
                    block.removeAll(keepingCapacity: true)
                    let count = try source.read(into: &block, maxSamples: 16_384)
                    if count > 0 {
                        collected.append(contentsOf: block)
                    } else {
                        usleep(2_000)
                    }
                }
                source.close()
                if let measured = CarrierMeasurement.measure(collected, sampleRate: rate) {
                    // Back to the carrier's offset from the reference: the LO sat
                    // `loOffset` above it, so the reading is 40 kHz low by design.
                    reading = CarrierReading(offsetHz: measured.offsetHz + loOffset,
                                             snrDB: measured.snrDB,
                                             binWidthHz: measured.binWidthHz)
                }
            } catch {
                failure = error.localizedDescription
            }

            DispatchQueue.main.async {
                self.clockMeasuring = false
                // The status line is written after any restart below, so the
                // measurement stays visible instead of being replaced by
                // "Receiving …".
                var summary: String?
                if let reading,
                   let measurement = ClockMeasurement(reading: reading,
                                                      referenceHz: reference) {
                    self.clockMeasurement = measurement
                    self.clockMeasuredDeviceID = device.id
                    if self.autoStoreClockMeasurement && measurement.isPlausible {
                        self.autoStoreClockMeasurement = false
                        // Same call the "Store for this radio" button makes.
                        self.storeClockCalibration()
                        summary = nil
                    } else if measurement.isPlausible {
                        summary = "Measured \(measurement.detail)"
                    } else {
                        self.clockError = "That carrier is \(String(format: "%+.0f", measurement.ppm)) ppm away. Too far to be a clock error: check the reference frequency, and use a carrier you can hear clearly."
                    }
                } else if let failure {
                    self.clockError = "The radio could not be opened: \(failure)"
                } else {
                    self.clockError = "No steady carrier was found at \(Format.frequency(reference)). Check the antenna and the frequency, then try again."
                }
                if wasRunning { self.start() }
                if wasScanning && !self.scanning && self.isRunning { self.toggleScan() }
                if let summary { self.statusText = summary }
                // One line per measurement so a refusal is readable in the log
                // instead of only on the clock panel.
                if let measurement = self.clockMeasurement {
                    self.logger.info("clock reference_hz=\(reference, privacy: .public) ppm=\(measurement.ppm, privacy: .public) plausible=\(measurement.isPlausible, privacy: .public)")
                } else {
                    self.logger.info("clock reference_hz=\(reference, privacy: .public) no_reading=\(self.clockError ?? "unknown", privacy: .public)")
                }
            }
        }
    }

    // MARK: - Verification hooks

    /// `--receive <hz>` tunes and starts the real receiver on the Spectrum
    /// screen; adding `--calibrate <hz>` measures the clock against that carrier
    /// and stores the result for this radio. Both go through the same model
    /// methods the buttons use, so the check exercises the production path
    /// instead of a parallel one.
    private func applyLaunchArguments() {
        guard !launchArgumentsApplied else { return }
        launchArgumentsApplied = true
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        guard let receiveText = value("--receive"), let hz = Double(receiveText), hz > 0 else { return }
        tuning.frequency = hz
        tuning.mode = .wfm
        tuning.bandwidth = 180_000
        section = .spectrum
        if let calibrateText = value("--calibrate"), let reference = Double(calibrateText), reference > 0 {
            clockReference = ClockReference.presets.first { $0.isCustom } ?? clockReference
            clockCustomMHz = reference / 1e6
            autoStoreClockMeasurement = true
            measureClock()
            return
        }
        start()
    }

    /// Logs one line every two seconds while a receiver is live. The numbers come
    /// from the streaming thread and the audio callback, not from the UI, so a
    /// stall shows up as a count that stops rising.
    private func startStatsLogging() {
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.logReceiveStats() }
        }
    }

    private func stopStatsLogging() {
        statsTimer?.invalidate()
        statsTimer = nil
    }

    private func logReceiveStats() {
        guard isRunning, let engine else { return }
        let audio = audioOutput?.statsSnapshot()
        let peak = spectrum.max() ?? 0
        let tuner = tunerFrequency ?? tuning.frequency
        logger.info("stats tuner_hz=\(tuner, privacy: .public) rate=\(engine.configuration.sampleRate, privacy: .public) samples=\(engine.totalSamples, privacy: .public) peak_dbfs=\(peak, privacy: .public) pilot=\(self.pilotLocked, privacy: .public) audio_frames=\(audio?.frames ?? 0, privacy: .public) audio_peak=\(audio?.peak ?? 0, privacy: .public)")
    }

    /// True when the last measurement belongs to the radio that is selected now.
    var clockMeasurementMatchesSelection: Bool {
        guard let clockMeasuredDeviceID else { return false }
        return clockMeasuredDeviceID == selectedDeviceID
    }

    /// Keeps the last measurement for the radio it was measured on.
    func storeClockCalibration() {
        guard let measurement = clockMeasurement,
              measurement.isPlausible,
              let device = selectedDevice,
              clockMeasuredDeviceID == device.id else {
            statusText = "Select the radio this reading came from before storing it."
            return
        }
        setClockCalibration(measurement.calibration, for: device)
        statusText = "Clock correction stored for \(device.displayName): \(measurement.calibration.ppmText)"
    }

    /// Removes the selected radio's correction. The radio is used exactly as
    /// before it was measured.
    func removeClockCalibration() {
        guard let device = selectedDevice else { return }
        setClockCalibration(nil, for: device)
        statusText = "Clock correction cleared for \(device.displayName)"
    }

    private func setClockCalibration(_ calibration: ClockCalibration?, for device: DeviceDescriptor) {
        clockBook.set(calibration, for: device.id)
        saveClockBook()
        applyClockCorrection(for: device.id)
    }

    /// Pushes the stored correction into every open radio with that identity, so
    /// the change applies without a restart.
    private func applyClockCorrection(for deviceID: String) {
        let ppm = clockBook.ppm(for: deviceID)
        for source in [engine?.source, secondaryEngine?.source, remoteEngine?.source] {
            guard let source = source as? SoapyIQSource, source.descriptor.id == deviceID else { continue }
            source.setClockCorrection(ppm)
        }
    }

    private func saveClockBook() {
        guard let data = clockBook.encoded() else { return }
        UserDefaults.standard.set(data, forKey: Self.clockBookKey)
    }

    // MARK: - Export

    /// How many items the chosen file would hold, so the status line can state
    /// what was written instead of a bare "done".
    func exportCount(_ dataset: ExportDataset) -> Int {
        switch dataset {
        case .aircraft: return aircraft.count
        case .messages: return messages.count
        case .signalLog: return signalLog.hits.count
        }
    }

    /// The writer behind the menu and the screen button.
    ///
    /// The panel only chooses a destination. The bytes, the record count and the
    /// error handling all live here, so the two entry points cannot drift from
    /// the path the export tests check.
    @discardableResult
    func writeExport(_ dataset: ExportDataset, as format: ExportFormat, to url: URL) throws -> Int {
        let data = try DataExporter.data(dataset: dataset,
                                         format: format,
                                         aircraft: aircraft,
                                         messages: messages,
                                         signalLog: signalLog)
        try data.write(to: url, options: .atomic)
        return exportCount(dataset)
    }

    /// Writes one dataset to a file the operator picks.
    ///
    /// The data is built as a pure value first, then written atomically, so a
    /// failed write cannot leave a half file behind. Nothing is exported when
    /// the panel is cancelled.
    func exportData(_ dataset: ExportDataset, as format: ExportFormat) {
        guard format.supports(dataset) else {
            lastError = ExportError.unsupportedFormat.errorDescription
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export \(dataset.title)"
        panel.prompt = "Export"
        panel.message = "Times are UTC. \(exportCount(dataset)) item(s) available."
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = "\(dataset.fileStem).\(format.fileExtension)"
        panel.allowedContentTypes = format.contentTypes
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let count = try writeExport(dataset, as: format, to: url)
            statusText = "Exported \(count) item(s) to \(url.lastPathComponent)"
        } catch {
            lastError = "Export failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Alerts

    func addAlertRule(_ kind: AlertRuleKind) {
        alertRules.append(AlertRule(kind: kind))
        statusText = "Added rule: \(kind.title)"
    }

    func removeAlertRule(_ id: UUID) {
        alertRules.removeAll { $0.id == id }
    }

    func clearAlerts() {
        alerts.removeAll()
        saveAlertSettings()
    }

    /// Asks macOS for notification permission when the operator presses the
    /// button, and reports the answer. Nothing is asked at launch.
    func requestNotificationPermission() {
        notifier.request { [weak self] text in
            guard let self else { return }
            self.notificationStatus = text
            self.notificationsRequested = true
            self.saveAlertSettings()
        }
    }

    /// One place where a fired rule becomes a log row and, if the operator asked,
    /// a macOS notification. The row is written first, so a notification that
    /// macOS refuses cannot hide the alert.
    private func recordAlerts(_ events: [AlertEvent]) {
        guard !events.isEmpty else { return }
        for event in events {
            alerts.insert(event, at: 0)
            if alertRules.first(where: { $0.id == event.ruleID })?.notify == true {
                notifier.post(event)
            }
        }
        if alerts.count > 100 { alerts.removeLast(alerts.count - 100) }
        saveAlertSettings()
        if let newest = events.first {
            statusText = "Alert · \(newest.title)"
        }
    }

    private func saveAlertSettings() {
        let saved = AlertSettings(rules: alertRules,
                                  events: Array(alerts.prefix(100)),
                                  notificationsRequested: notificationsRequested)
        guard let data = saved.encoded() else { return }
        UserDefaults.standard.set(data, forKey: Self.alertKey)
    }

    func clearSignalLog() {
        signalLog.clear()
        saveSignalLog()
    }

    private func saveSignalLog() {
        guard let data = try? JSONEncoder().encode(signalLog) else { return }
        UserDefaults.standard.set(data, forKey: Self.signalLogKey)
    }

    func tune(to hit: SignalHit) {
        if scanning { toggleScan() }
        applyBand(frequency: hit.frequency, mode: hit.mode, bandwidth: tuning.bandwidth, decoders: tuning.decoders)
        updateEngineConfiguration()
        statusText = "Tuned \(hit.label)"
    }

    // MARK: - Section navigation

    func select(_ section: AppSection) {
        guard section != self.section else { return }
        let previous = self.section
        self.section = section
        // Opening ISM is the moment the rtl_433 binary matters, so that is when
        // its path is checked instead of at launch.
        if section == .ism { detectRTL433() }
        // The Studio view owns its own hunt lifecycle (.task/.onDisappear);
        // the model only makes sure a hunt does not outlive the section.
        if previous == .studio, section != .studio {
            stopRemoteAnalysis()
        }
        if previous == .bluetooth, section != .bluetooth {
            bluetooth.stopScan()
        }
        if section == .aircraft {
            tuneADSB()
        }
    }

    /// The Aircraft section points the receiver at the published ADS-B
    /// channel: its map has nothing to show on an audio band. If a radio is
    /// attached and stopped it is started for that job; a failure stays in
    /// `lastError` and never becomes invented traffic.
    func tuneADSB() {
        applyBand(frequency: 1_090_000_000,
                  mode: .am,
                  bandwidth: 2_000_000,
                  decoders: [.adsb])
        updateEngineConfiguration()
        if selectedDevice != nil, !isRunning {
            start()
        }
        if isRunning {
            statusText = "Aircraft: 1090 MHz ADS-B"
        }
        logger.info("ADS-B tune frequency_hz=\(self.tuning.frequency, privacy: .public) sample_rate=\(self.preferredSampleRate, privacy: .public)")
    }

    /// Opens a task-first workflow. The card is always actionable: if the
    /// selected radio cannot reach the target, the screen still opens and the
    /// tuner reports the real frequency instead of silently doing nothing.
    func openWorkflow(_ workflow: SignalWorkflow) {
        switch workflow {
        case .voice:
            select(.spectrum)
            tuneBand(frequency: 121.5e6, mode: .am, bandwidth: 25_000, decoders: [])
        case .aircraft:
            select(.aircraft)
        case .ships:
            tuneBand(frequency: 161.975e6, mode: .nfm, bandwidth: 25_000, decoders: [])
            select(.decoders)
        case .sensors:
            select(.ism)
        case .weather:
            tuneBand(frequency: 162.55e6, mode: .nfm, bandwidth: 12_500, decoders: [.eas])
            select(.decoders)
        case .satellites:
            select(.spectrum)
            tuneBand(frequency: 137.1e6, mode: .nfm, bandwidth: 40_000, decoders: [])
        case .television:
            select(.spectrum)
            tuneBand(frequency: 473.0e6, mode: .am, bandwidth: 6_000_000, decoders: [])
        case .gnss:
            select(.spectrum)
            tuneBand(frequency: 1_575.42e6, mode: .am, bandwidth: 2_000_000, decoders: [])
        case .remotes:
            select(.studio)
        }
    }

    // MARK: - RF remote analysis

    func startRemoteAnalysis() {
        guard !remoteRunning else { return }
        if playbackRunning { stopPlayback() }
        if !hasEnumeratedOnce || enumerating {
            pendingRemoteStart = true
            refreshDevices()
            return
        }
        let task = RadioTask(kind: .ook)
        let assignment: RadioAssignment
        switch StudioHandover.decide(task: task,
                                     devices: devices,
                                     inUse: openDeviceIDs,
                                     primary: selectedDevice,
                                     primaryRunning: isRunning) {
        case .failure(let failure):
            remoteAssignment = nil
            remoteError = failure.message(for: task)
            return
        case .success(let decision):
            assignment = decision.assignment
            // The Studio needs this radio; stop the primary before reopening
            // it for burst hunting.
            if decision.usesPrimary { stop() }
        }

        guard slots.claim(assignment.device.id, for: .remote) else {
            remoteError = "\(assignment.device.displayName) is already in use."
            return
        }

        let source = SoapyIQSource(descriptor: assignment.device, bridge: soapy,
                                   correctionPPM: clockBook.ppm(for: assignment.device.id))
        let configuration = PipelineConfiguration(centerFrequency: assignment.task.frequency,
                                                  sampleRate: assignment.sampleRate,
                                                  mode: .am,
                                                  bandwidth: 2_000_000,
                                                  decoders: [.ook])
        let engine = RadioEngine(source: source, configuration: configuration)
        engine.onUpdate = { [weak self] update in
            guard let self else { return }
            self.appendBursts(update.bursts)
            self.signalDBFS = update.signalDBFS
            self.ookSensitivity = update.ookSensitivity
        }
        engine.onFailure = { [weak self] message in
            guard let self else { return }
            self.remoteError = message
            self.remoteRunning = false
            self.slots.release(.remote)
        }

        do {
            try engine.start(gain: tuning.gain)
            remoteEngine = engine
            remoteRunning = true
            remoteAssignment = assignment
            remoteError = nil
            statusText = "Hunting sub-GHz bursts on \(assignment.device.displayName)"
        } catch {
            slots.release(.remote)
            remoteError = error.localizedDescription
        }
    }

    func stopRemoteAnalysis() {
        guard remoteRunning || remoteEngine != nil else { return }
        remoteEngine?.stop()
        remoteEngine = nil
        slots.release(.remote)
        remoteRunning = false
        remoteAssignment = nil
        remoteError = nil
        ookSensitivity = nil
        statusText = "Burst analysis stopped"
    }

    func replay(_ burst: OOKBurst) {
        guard canReplay(burst), let source = captureSource else { return }
        guard let plan = TransmitPlan.replay(of: burst,
                                             capabilities: source.descriptor.capabilities,
                                             gainDB: transmitPlan.gainDB) else {
            lastError = "This burst has no measured frequency, rate or pulse train, so there is nothing to replay."
            return
        }
        let request = TransmitRequest(plan: plan,
                                      capabilities: source.descriptor.capabilities,
                                      region: region,
                                      acknowledged: acknowledgment)
        switch TransmitGate.authorize(request) {
        case .failure(let issue):
            lastError = issue.message
        case .success(let authorised):
            runTransmit(authorised, via: source,
                        success: String(format: "Replayed the measured burst at %.3f MHz", authorised.frequency / 1e6))
        }
    }

    func canReplay(_ burst: OOKBurst) -> Bool {
        guard acknowledgment, burst.frequency > 0, burst.sampleRate > 0, !burst.pulses.isEmpty else {
            return false
        }
        guard let source = captureSource else { return false }
        return source.descriptor.capabilities.canTransmit
    }

    // MARK: - Remote replay

    // MARK: - Decoder helpers

    func isDecoderEnabled(_ feature: ReceiverFeature) -> Bool {
        tuning.decoders.contains(feature)
    }

    func toggleDecoder(_ feature: ReceiverFeature) {
        if tuning.decoders.contains(feature) {
            tuning.decoders.remove(feature)
        } else {
            tuning.decoders.insert(feature)
        }
        updateEngineConfiguration()
    }

    func decoderAvailability(_ feature: ReceiverFeature) -> FeatureAvailability {
        CapabilityEngine.evaluate(feature, on: capabilities)
    }

    func messages(for decoder: DecoderKind) -> [DecodedMessage] {
        messages.filter { $0.decoder == decoder }
    }

    // MARK: - Transmit

    func canTransmitNow() -> Bool {
        guard acknowledgment, isRunning else { return false }
        guard let source = captureSource else { return false }
        return source.descriptor.capabilities.canTransmit
    }

    func sendTransmit() {
        guard let source = captureSource else {
            lastError = "Start the receiver first: the radio that will key up has to be open."
            return
        }
        let request = TransmitRequest(plan: transmitPlan,
                                      capabilities: source.descriptor.capabilities,
                                      region: region,
                                      acknowledged: acknowledgment)
        switch TransmitGate.authorize(request) {
        case .failure(let issue):
            lastError = issue.message
        case .success(let plan):
            runTransmit(plan, via: source,
                        success: "Transmitting \(plan.waveform.title) at \(Format.frequency(plan.frequency))")
        }
    }

    private func runTransmit(_ plan: TransmitPlan,
                             via source: SoapyIQSource,
                             success: String) {
        statusText = "Transmitting…"
        // The source is the open radio handle; the engine and this queue never
        // use it for the same call at once (transmit is a blocking call).
        nonisolated(unsafe) let txSource = source
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try txSource.transmit(plan: plan)
                DispatchQueue.main.async {
                    self.statusText = success
                }
            } catch {
                DispatchQueue.main.async {
                    self.lastError = error.localizedDescription
                    self.statusText = "Transmit failed"
                }
            }
        }
    }

    // MARK: - Recording

    func toggleRecording() {
        recordingActive ? finishRecording() : startRecording()
    }

    private func startRecording() {
        guard recordingActive == false else { return }
        guard isRunning, let engine else {
            lastError = "Start the receiver before recording IQ."
            return
        }
        let directory = recordingsDirectory()
        let stamp = ISO8601DateFormatter.string(from: Date(),
                                                timeZone: .current,
                                                formatOptions: [.withYear, .withMonth, .withDay, .withTime])
        let name = "macRF-\(stamp.replacingOccurrences(of: ":", with: "-"))"
        do {
            let recorder = try IQRecorder(directory: directory,
                                          name: name,
                                          centerFrequency: engine.pipeline.configuration.centerFrequency,
                                          sampleRate: engine.pipeline.configuration.sampleRate,
                                          gain: tuning.gain)
            recordingSink.attach(recorder)
            let sink = recordingSink
            engine.tap = { block in
                sink.append(block)
            }
            recordingActive = true
            statusText = "Recording IQ to \(name).sigmf-data"
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func finishRecording() {
        engine?.tap = nil
        if let recorder = recordingSink.finish() {
            _ = try? recorder.finish()
        }
        recordingActive = false
        statusText = "Recording saved to \(recordingsDirectory().lastPathComponent)"
        loadRecordings()
    }

    // MARK: - Offline recording analysis

    /// Replays a SigMF capture through the same receiver pipeline used by live
    /// radio. No hardware is opened; decoded frames and the waterfall come only
    /// from the samples in the recording.
    func analyzeRecording(_ item: RecordingItem) {
        if playbackRunning { stopPlayback() }
        stopExternalTool()
        stopISM()
        stopRemoteAnalysis()
        if isRunning { stop() }

        let job = RecordingPlaybackJob()
        playbackJob = job
        playbackRunning = true
        let analysis = recordingAnalysis(for: item)
        statusText = "Analyzing \(item.name) · \(analysis.label)"
        clearPlaybackResults()
        playbackName = item.name
        playbackDetail = analysis.label
        spectrum.removeAll()
        spectrumSpan = 0
        signalDBFS = -160

        let url = item.url
        let configuration = analysis.configuration
        let location = receiverLocation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let reader = try IQRecordingReader(url: url)
                defer { reader.close() }
                guard reader.meta.sampleCount > 0 else {
                    throw SDRDeviceError.ioFailure("The recording contains no IQ samples.")
                }
                let pipeline = ReceiverPipeline(configuration: configuration)
                pipeline.setReceiverLocation(location)
                var offset = 0
                var messageCount = 0
                var pendingMessages: [DecodedMessage] = []
                var pendingAircraft: [AircraftTrack] = []
                var latestSpectrum: SpectrumFrame?
                var latestSignal: Float = -160
                var lastOutput: PipelineOutput?
                var lastFlush = Date.distantPast

                // Publish at a display-friendly rate. The DSP runs faster than
                // real time, so sending one main-thread update per 16k block
                // would queue thousands of redraws for a long capture.
                func flush(progress: Double) {
                    guard let base = lastOutput else { return }
                    var snapshot = base
                    snapshot.spectrum = latestSpectrum
                    snapshot.signalDBFS = latestSignal
                    snapshot.messages = pendingMessages
                    snapshot.aircraft = pendingAircraft
                    snapshot.audio = []
                    snapshot.bursts = []
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.playbackJob === job else { return }
                        self.applyPlayback(snapshot, progress: progress)
                    }
                    pendingMessages.removeAll()
                    pendingAircraft.removeAll()
                    lastFlush = Date()
                }

                while true {
                    if job.isCancelled { return }
                    let block = try reader.read(maxSamples: 16_384)
                    guard !block.isEmpty else { break }
                    let output = pipeline.process(block)
                    lastOutput = output
                    messageCount += output.messages.count
                    pendingMessages.append(contentsOf: output.messages)
                    pendingAircraft = output.aircraft
                    if let frame = output.spectrum { latestSpectrum = frame }
                    latestSignal = output.signalDBFS
                    offset += block.count
                    let progress = min(Double(offset) / Double(reader.meta.sampleCount), 1)
                    if Date().timeIntervalSince(lastFlush) >= 0.05 {
                        flush(progress: progress)
                    }
                }
                flush(progress: 1)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.playbackJob === job else { return }
                    self.playbackRunning = false
                    self.playbackJob = nil
                    self.playbackProgress = 1
                    self.playbackDetail = "\(analysis.label) · \(messageCount) message(s)"
                    self.statusText = "Recording analyzed · \(messageCount) message(s) · \(analysis.label)"
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.playbackJob === job else { return }
                    self.playbackRunning = false
                    self.playbackJob = nil
                    self.playbackProgress = 0
                    self.lastError = "Recording analysis failed: \(error.localizedDescription)"
                    self.statusText = "Recording analysis failed"
                }
            }
        }
    }

    func stopPlayback() {
        guard playbackRunning || playbackJob != nil else { return }
        playbackJob?.cancel()
        playbackJob = nil
        playbackRunning = false
        playbackProgress = 0
        statusText = "Recording analysis stopped"
    }

    private func clearPlaybackResults() {
        playbackName = nil
        playbackDetail = ""
        playbackProgress = 0
        messages.removeAll()
        aircraft.removeAll()
        waterfallBuffer.clear()
        waterfallRows.removeAll()
    }

    private func applyPlayback(_ output: PipelineOutput, progress: Double) {
        if let frame = output.spectrum {
            spectrum = frame.bins
            spectrumSpan = frame.span
            waterfallBuffer.append(frame)
            waterfallRows = waterfallBuffer.snapshot()
        }
        signalDBFS = output.signalDBFS
        if !output.messages.isEmpty {
            messages.append(contentsOf: output.messages)
            if messages.count > 500 { messages.removeFirst(messages.count - 500) }
        }
        aircraft = output.aircraft
        // A recording is decoded input too: rules run on it exactly as they run
        // on a live radio, and the log says which recording produced the match.
        let source = playbackName.map { "\($0) (recording)" } ?? "Recording"
        recordAlerts(alertEngine.evaluate(messages: output.messages, source: source))
        recordAlerts(alertEngine.evaluate(aircraft: output.aircraft))
        playbackProgress = progress
    }

    /// Picks the decoder that matches the recording's published centre and
    /// sample rate. Unknown captures still get a spectrum; nothing is guessed
    /// into a decoder that cannot work at that rate.
    private func recordingAnalysis(for item: RecordingItem) -> (configuration: PipelineConfiguration, label: String) {
        let rate = max(item.sampleRate, 1)
        let frequency = item.centerFrequency
        let base = PipelineConfiguration(centerFrequency: frequency,
                                         sampleRate: rate,
                                         mode: .am,
                                         bandwidth: min(rate, 200_000),
                                         decoders: [])
        if abs(frequency - 1_090_000_000) < 1_000_000, rate >= 1_800_000 {
            var configuration = base
            configuration.mode = .am
            configuration.bandwidth = min(rate, 2_000_000)
            configuration.decoders = [.adsb]
            return (configuration, "ADS-B")
        }
        if (87_500_000...108_000_000).contains(frequency), rate >= 200_000 {
            var configuration = base
            configuration.mode = .wfm
            configuration.bandwidth = min(rate, 200_000)
            configuration.decoders = [.rds]
            return (configuration, "FM · RDS")
        }
        if (abs(frequency - 144_390_000) < 100_000 || abs(frequency - 144_800_000) < 100_000),
           rate >= 12_500 {
            var configuration = base
            configuration.mode = .nfm
            configuration.bandwidth = 12_500
            configuration.decoders = [.aprs]
            return (configuration, "APRS")
        }
        if (162_400_000...162_550_000).contains(frequency), rate >= 25_000 {
            var configuration = base
            configuration.mode = .nfm
            configuration.bandwidth = 25_000
            configuration.decoders = [.eas]
            return (configuration, "EAS")
        }
        return (base, "Spectrum")
    }

    func loadRecordings() {
        let manager = FileManager.default
        let directory = recordingsDirectory()
        let contents = (try? manager.contentsOfDirectory(at: directory,
                                                         includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var items: [RecordingItem] = []
        for metaURL in contents where metaURL.pathExtension == "sigmf-meta" {
            guard let data = try? Data(contentsOf: metaURL),
                  let meta = try? decoder.decode(IQRecordingMeta.self, from: data) else { continue }
            let dataURL = metaURL.deletingPathExtension().appendingPathExtension("sigmf-data")
            items.append(RecordingItem(url: dataURL,
                                       name: metaURL.deletingPathExtension().lastPathComponent,
                                       centerFrequency: meta.centerFrequency,
                                       sampleRate: meta.sampleRate,
                                       samples: meta.sampleCount,
                                       createdAt: meta.createdAt))
        }
        recordings = items.sorted { $0.createdAt > $1.createdAt }
    }

    private func recordingsDirectory() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return documents.appendingPathComponent("macRF Recordings", isDirectory: true)
    }

    // MARK: - External tools

    // MARK: - Receiver location

    func setReceiverLocation(latitude: Double?, longitude: Double?) {
        guard let latitude, let longitude,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            clearReceiverLocation()
            return
        }
        let point = GeoPoint(latitude: latitude, longitude: longitude)
        receiverLocation = point
        UserDefaults.standard.set(latitude, forKey: Self.receiverLatitudeKey)
        UserDefaults.standard.set(longitude, forKey: Self.receiverLongitudeKey)
        engine?.setReceiverLocation(point)
        secondaryEngine?.setReceiverLocation(point)
    }

    func clearReceiverLocation() {
        receiverLocation = nil
        UserDefaults.standard.removeObject(forKey: Self.receiverLatitudeKey)
        UserDefaults.standard.removeObject(forKey: Self.receiverLongitudeKey)
        engine?.setReceiverLocation(nil)
        secondaryEngine?.setReceiverLocation(nil)
    }

    // MARK: - External decoders

    private func appendToolLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        toolLog.insert(trimmed, at: 0)
        if toolLog.count > 200 { toolLog.removeLast(toolLog.count - 200) }
    }

    // MARK: - ISM devices (rtl_433)

    var rtl433Installed: Bool {
        externalTools.isInstalled(externalTools.rtl433Path)
    }

    /// Reads the installed binary's input list so the UI can say which radios
    /// this particular rtl_433 build can open. A path change invalidates first.
    func detectRTL433() {
        guard !rtl433Checked, !rtl433Checking else { return }
        guard externalTools.isInstalled(externalTools.rtl433Path) else {
            rtl433Banner = ""
            rtl433Checked = true
            return
        }
        // Reserve the check synchronously so a second caller cannot start a
        // duplicate read before the Task below gets a chance to run.
        let generation = beginRTL433BannerRead()
        Task { [weak self] in
            _ = await self?.performRTL433BannerRead(generation: generation,
                                                    priority: .utility)
        }
    }

    /// Drops the cached banner and prevents an in-flight read from restoring it.
    private func invalidateRTL433Check() {
        rtl433Generation &+= 1
        rtl433Checked = false
        rtl433Checking = false
        rtl433Banner = ""
    }

    /// Reserves a generation and marks readiness as checking. The caller owns
    /// the generation until `performRTL433BannerRead` commits it.
    private func beginRTL433BannerRead() -> Int {
        rtl433Generation &+= 1
        rtl433Checking = true
        return rtl433Generation
    }

    /// Reads the banner off-main for the current path. Only the newest
    /// generation may commit, so a stale read cannot overwrite a path change or
    /// a newer ISM start.
    private func performRTL433BannerRead(generation: Int,
                                          priority: TaskPriority) async -> Bool {
        let path = externalTools.rtl433Path
        let banner = await Task.detached(priority: priority) {
            ExternalToolSettings.banner(at: path)
        }.value
        guard rtl433Generation == generation else { return false }
        rtl433Banner = banner
        rtl433Checked = true
        rtl433Checking = false
        return true
    }

    func selectISMBand(_ band: ISMBand) {
        ismBand = band
        tuning.frequency = band.frequency
        tuning.mode = .am
        tuning.bandwidth = 1_000_000
        if ismRunning {
            runISM(band: band)
        } else {
            statusText = "ISM ready on \(band.name)"
        }
    }

    /// rtl_433 is a separate program that opens the radio itself, so macRF
    /// releases the device first. The table is filled only from JSON the child
    /// prints: a missing binary, an incompatible build or a failing child is an
    /// error with guidance, never a substituted device.
    func runISM(band: ISMBand? = nil) {
        if playbackRunning { stopPlayback() }
        let band = band ?? ismBand
        ismBand = band
        ismError = nil

        tuning.frequency = band.frequency
        tuning.mode = .am
        tuning.bandwidth = 1_000_000

        guard let device = selectedDevice else {
            ismError = "No radio selected. Connect an SDR and choose it in the toolbar; rtl_433 opens the radio directly."
            return
        }
        guard CapabilityEngine.evaluate(.ism, on: capabilities).isAvailable else {
            ismError = "\(device.displayName) cannot tune \(band.name)."
            return
        }
        guard rtl433Installed else {
            invalidateRTL433Check()
            ismError = "rtl_433 was not found at \(externalTools.rtl433Path).\nInstall it with: \(ExternalToolSettings.rtl433Install)\nThen set the path in Settings → External decoders."
            return
        }

        // Always read the current binary's banner. A cached answer can belong
        // to a helper that was replaced in place, and planning must not use it.
        invalidateRTL433Check()
        let generation = beginRTL433BannerRead()
        statusText = "Checking rtl_433…"
        Task { [weak self] in
            guard let self else { return }
            guard await self.performRTL433BannerRead(generation: generation,
                                                     priority: .userInitiated) else { return }
            guard self.selectedDeviceID == device.id else { return }
            self.beginISM(band: band, device: device)
        }
    }

    private func beginISM(band: ISMBand, device: DeviceDescriptor) {
        guard selectedDeviceID == device.id else { return }
        guard let current = selectedDevice else { return }
        guard CapabilityEngine.evaluate(.ism, on: current.capabilities).isAvailable else {
            ismError = "\(current.displayName) cannot tune \(band.name)."
            return
        }
        // rtl_433 drives the radio itself, so -d must be something its build
        // understands. Only a Soapy-enabled build can open a non-RTL radio.
        let plan: RTL433Plan
        switch RTL433Planner.plan(device: device,
                                  devices: devices,
                                  soapySupported: rtl433Banner.lowercased().contains("soapy"),
                                  band: band) {
        case .success(let value):
            plan = value
        case .failure(.unsupportedRadio(let reason)):
            let inputs = rtl433Banner.isEmpty ? "unknown" : rtl433Banner
            ismError = "\(reason)\nInputs: \(inputs)\nUse an RTL-SDR for this decode, or install an rtl_433 build compiled with SoapySDR. macRF will not pretend the radio was opened."
            return
        }

        stopExternalTool()
        stop()
        ismDevices.removeAll()
        ismLog.removeAll()
        ismFrameCount = 0
        ismRunning = true
        statusText = "rtl_433 owns the radio on \(band.name)"

        let token = UUID()
        ismSessionToken = token
        let frequency = band.frequency
        let args = plan.arguments
        let configuration = ExternalDecoderSession.Configuration(
            toolName: "rtl_433",
            path: externalTools.rtl433Path,
            arguments: args,
            installCommand: ExternalToolSettings.rtl433Install,
            parse: { line in RTL433Parser.message(fromJSONLine: line, frequency: frequency) })

        appendISMLog("$ \(externalTools.rtl433Path) \(args.joined(separator: " "))")
        let session = ExternalDecoderSession(configuration: configuration, callbackQueue: .main)
        session.onLine = { [weak self] line in
            guard let self, self.ismSessionToken == token,
                  let device = RTL433Parser.device(fromJSONLine: line) else { return }
            self.ingestISM(device)
        }
        session.onMessage = { [weak self] message in
            guard let self, self.ismSessionToken == token else { return }
            self.ismFrameCount += 1
            // Helper output goes through the same feed as the radios: a later
            // receiver update must not wipe frames rtl_433 already decoded.
            self.ingest([message], from: "rtl_433")
        }
        session.onStdout = { [weak self] line in
            guard let self, self.ismSessionToken == token else { return }
            self.appendISMLog(line)
        }
        session.onStderr = { [weak self] line in
            guard let self, self.ismSessionToken == token else { return }
            self.appendISMLog("stderr: \(line)")
        }
        session.onFinish = { [weak self] result in
            guard let self, self.ismSessionToken == token else { return }
            self.ismRunning = false
            self.toolRunning = false
            self.toolSession = nil
            if result.wasStoppedByUser {
                self.statusText = "rtl_433 stopped"
                return
            }
            self.statusText = result.exitStatus == 0
                ? "rtl_433 finished · \(result.messages.count) frame(s)"
                : "rtl_433 exited with status \(result.exitStatus)"
            if let error = result.errorMessage { self.ismError = error }
        }
        toolSession = session
        toolRunning = true
        session.start()
    }

    func stopISM() {
        toolSession?.stop()
    }

    func clearISM() {
        ismDevices.removeAll()
        ismLog.removeAll()
        ismFrameCount = 0
        ismError = nil
    }

    private func appendISMLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ismLog.insert(trimmed, at: 0)
        if ismLog.count > 200 { ismLog.removeLast(ismLog.count - 200) }
    }

    /// Keeps one row per physical device, with the newest frame's values and a
    /// hit count, so a repeating sensor does not flood the table.
    private func ingestISM(_ device: ISMDevice) {
        // Checked before the table update: the engine keeps its own memory of
        // device identities, so a repeat is still refused even after the table
        // row was replaced.
        recordAlerts(alertEngine.evaluate(ism: device))
        if let index = ismDevices.firstIndex(where: { $0.id == device.id }) {
            var updated = device
            updated.firstSeen = ismDevices[index].firstSeen
            updated.hits = ismDevices[index].hits + 1
            ismDevices.remove(at: index)
            ismDevices.insert(updated, at: 0)
        } else {
            ismDevices.insert(device, at: 0)
        }
        if ismDevices.count > 200 { ismDevices.removeLast(ismDevices.count - 200) }
    }

    func runAISCatcher() {
        guard selectedDevice != nil else {
            lastError = "Connect a radio first: AIS-catcher drives the SDR."
            return
        }
        guard externalTools.isInstalled(externalTools.aisCatcherPath) else {
            lastError = "AIS-catcher was not found at \(externalTools.aisCatcherPath).\nInstall it with: \(ExternalToolSettings.aisCatcherInstall)\nThen set the path in Settings → External decoders."
            return
        }

        stop()
        statusText = "AIS-catcher owns the radio…"

        let frequency = tuning.frequency
        let args = externalTools.aisCatcherArguments(frequency: frequency)
        // One parser per helper run: multi-sentence AIVDM payloads (static and
        // voyage data) are reassembled across lines.
        let aisParser = AISSentenceParser()
        let configuration = ExternalDecoderSession.Configuration(
            toolName: "AIS-catcher",
            path: externalTools.aisCatcherPath,
            arguments: args,
            installCommand: ExternalToolSettings.aisCatcherInstall,
            parse: { line in aisParser.message(fromLine: line, frequency: frequency) })
        startToolSession(configuration)
    }

    /// Runs a helper decoder through the shared `ExternalDecoderSession`. The
    /// session is the only thing that can add messages here: if it cannot
    /// launch or the child fails, the feed stays empty and `lastError` carries
    /// the install guidance or the child's own stderr and exit status.
    private func startToolSession(_ configuration: ExternalDecoderSession.Configuration) {
        if playbackRunning { stopPlayback() }
        stopExternalTool()
        toolLog.removeAll()
        toolRunning = true
        appendToolLog("$ \(configuration.path) \(configuration.arguments.joined(separator: " "))")

        let session = ExternalDecoderSession(configuration: configuration, callbackQueue: .main)
        session.onMessage = { [weak self] message in
            guard let self else { return }
            self.ingest([message], from: configuration.toolName)
        }
        session.onStdout = { [weak self] line in
            self?.appendToolLog(line)
        }
        session.onStderr = { [weak self] line in
            self?.appendToolLog("stderr: \(line)")
        }
        session.onFinish = { [weak self] result in
            guard let self else { return }
            self.toolRunning = false
            self.toolSession = nil
            if result.wasStoppedByUser {
                self.statusText = "\(result.toolName) stopped"
                return
            }
            self.statusText = result.exitStatus == 0
                ? "\(result.toolName) finished · \(result.messages.count) message(s)"
                : "\(result.toolName) exited with status \(result.exitStatus)"
            if let error = result.errorMessage {
                self.lastError = error
            }
        }
        toolSession = session
        session.start()
    }

    func stopExternalTool() {
        toolSession?.stop()
        toolSession = nil
        toolRunning = false
    }

    // MARK: - Messages, tracks and bursts

    /// Every path that produces decoded items funnels through these two, so a
    /// radio, a second radio and a helper process all land in the same
    /// attributed history.
    private func ingest(_ new: [DecodedMessage], from source: String) {
        guard !new.isEmpty else { return }
        messageFeed.ingest(new, from: source)
        messages = messageFeed.messages
        recordAlerts(alertEngine.evaluate(messages: new, source: source))
    }

    private func ingest(_ new: [AircraftTrack], from source: String) {
        traffic.ingest(new, from: source)
        aircraft = traffic.tracks
        // The snapshot arrives with every packet, so the rule sweep is throttled
        // instead of running at the full update rate.
        if Date().timeIntervalSince(lastAlertSweep) > 0.5 {
            lastAlertSweep = Date()
            recordAlerts(alertEngine.evaluate(aircraft: aircraft))
        }
    }

    /// Drops one source's tracks when its engine stops or fails.
    private func forgetTracks(from source: String?) {
        guard let source else { return }
        traffic.removeSource(source)
        aircraft = traffic.tracks
    }

    private func appendBursts(_ new: [OOKBurst]) {
        guard !new.isEmpty else { return }
        burstHistory.insert(contentsOf: new, at: 0)
        if burstHistory.count > 100 {
            burstHistory.removeLast(burstHistory.count - 100)
        }
        bursts = burstHistory
    }

    // MARK: - Tuning

    func tune(_ frequency: Double) {
        applyBand(frequency: frequency, mode: tuning.mode, bandwidth: tuning.bandwidth, decoders: tuning.decoders)
        updateEngineConfiguration()
        statusText = "Tuned \(Format.frequency(frequency))"
    }

    func tuneBand(frequency: Double, mode: DemodulationMode, bandwidth: Double, decoders: Set<ReceiverFeature>) {
        applyBand(frequency: frequency, mode: mode, bandwidth: bandwidth, decoders: decoders)
        updateEngineConfiguration()
        statusText = "Tuned \(Format.frequency(frequency)) \(mode.displayName)"
    }

    func apply(preset: ChannelPreset) {
        applyBand(frequency: preset.frequency,
                  mode: preset.mode,
                  bandwidth: preset.bandwidth,
                  decoders: preset.decoder.map { [$0] } ?? [])
        updateEngineConfiguration()
        statusText = "\(preset.name) · \(Format.frequency(preset.frequency))"
    }

    func tuneBluetooth(channel: BLEChannel) {
        applyBand(frequency: channel.frequency, mode: .nfm, bandwidth: 2_000_000, decoders: [])
        if !isRunning { start() }
        updateEngineConfiguration()
        statusText = "BLE \(channel.label) at \(Format.frequency(channel.frequency))"
    }

    /// True only when the selected radio's published receive range reaches the
    /// requested frequency. Unknown capabilities and no radio both fail closed.
    func canTune(frequency: Double) -> Bool {
        guard frequency > 0,
              let capabilities = selectedDevice?.capabilities,
              capabilities.isKnown else { return false }
        return capabilities.canTune(frequency)
    }

    /// True only when the selected radio's published receive range reaches this
    /// access point. An RTL-SDR is not silently treated as a 2.4/5 GHz radio.
    func canTuneWiFi(_ network: WiFiNetwork) -> Bool {
        canTune(frequency: network.centerFrequency)
    }

    /// RFID/NFC is an observation view, not a tag reader. The band appears only
    /// when the selected radio can actually tune it; near-field coupling is
    /// called out separately because a whip antenna cannot substitute for a
    /// loop or probe.
    // MARK: Near-field readers

    /// Readers found on this Mac. A smart-card slot is a USB CCID reader the
    /// system already knows; the rest are a serial board or a client tool.
    @Published var nearFieldReaders: [NearFieldReader] = []
    /// The last card a transport answered with, including a memory dump when
    /// the operation produced one.
    @Published var nearFieldTag: NearFieldTag?
    @Published var nearFieldStatus = "No readers found yet."
    @Published var nearFieldBusy = false
    /// Tag history and the saved-card database, both kept between launches.
    @Published var tagHistory = TagHistory()
    @Published var cardDatabase = CardDatabase()
    @Published var cardComparison: CardComparison?
    @Published var keyChecks: [KeyCheckOutcome] = []
    @Published var magicCheck: MagicCheck?
    /// The serial monitor: every raw exchange, newest last.
    @Published var rawExchanges: [RawExchange] = []

    /// Swappable so the screen can be checked without a plugged-in reader.
    var nearFieldSource: NearFieldCardSource = SmartCardSource()
    var nearFieldRunner: CommandRunner = ProcessRunner()
    var nearFieldLinkFactory: (String) throws -> ByteLink = { try SerialByteLink(path: $0) }
    /// Test seam: when set, this builds the transport for every reader row.
    var nearFieldTransportOverride: ((NearFieldReader) -> NearFieldTransport?)?
    /// Test seam: when set, this finds the readers instead of scanning the Mac.
    var nearFieldDiscovery: (() -> [NearFieldReader])?
    private var nearFieldLibrariesLoaded = false

    private static let tagHistoryKey = "macrf.tag-history"
    private static let cardDatabaseKey = "macrf.card-database"

    /// Looks for readers again. Cheap: the system keeps the smart-card slot list
    /// and the other two are a folder listing and a few file checks.
    func refreshNearFieldReaders() {
        loadNearFieldLibraries()
        nearFieldReaders = nearFieldDiscovery?() ?? NearFieldDiscovery.readers(smartCard: nearFieldSource)
        nearFieldStatus = nearFieldReaders.isEmpty
            ? "No reader found. Plug in a USB CCID/NFC reader, a Proxmark3, a Chameleon Ultra or a Flipper Zero."
            : "\(nearFieldReaders.count) reader\(nearFieldReaders.count == 1 ? "" : "s") found."
    }

    /// Builds the transport for a row. Returns nil when a serial port cannot be
    /// opened, so the row can say that instead of failing on first use.
    func nearFieldTransport(for reader: NearFieldReader) -> NearFieldTransport? {
        if let nearFieldTransportOverride { return nearFieldTransportOverride(reader) }
        return NearFieldTransportFactory.make(reader,
                                              smartCards: nearFieldSource,
                                              runner: nearFieldRunner,
                                              linkFactory: nearFieldLinkFactory)
    }

    /// What a row offers. Pure: the screen calls it while drawing, so it must
    /// not open a serial port or run a client.
    func nearFieldCapability(for reader: NearFieldReader) -> ReaderCapability {
        NearFieldCapabilities.of(reader, smartCards: nearFieldSource)
    }

    /// One card operation on one reader, through the shared transport layer.
    func perform(_ action: NearFieldAction, on reader: NearFieldReader) {
        guard let transport = nearFieldTransport(for: reader) else {
            nearFieldStatus = "Cannot open \(reader.name). Is it still connected?"
            return
        }
        guard !nearFieldBusy else { return }
        nearFieldBusy = true
        nearFieldStatus = "\(action.title) on \(reader.name)…"
        Task { [weak self] in
            guard let self else { return }
            do {
                switch action {
                case .identify:
                    let tag = try await transport.identify()
                    self.publish(tag, on: reader)
                    self.nearFieldStatus = "\(tag.chip.displayName) · \(tag.spacedUID) from \(reader.name)."
                case .dump:
                    let tag = try await transport.readMemory()
                    self.publish(tag, on: reader)
                    let bytes = tag.memory?.count ?? 0
                    self.nearFieldStatus = bytes > 0
                        ? "Read \(bytes) bytes (\(bytes / 16) blocks) from \(tag.chip.displayName)."
                        : "No memory came back from \(tag.chip.displayName)."
                case .keys:
                    let outcomes = try await transport.checkDefaultKeys()
                    self.keyChecks = outcomes
                    let working = outcomes.filter(\.worked).map(\.key)
                    self.nearFieldStatus = working.isEmpty
                        ? "No default key opened block 0 on \(reader.name)."
                        : "Default key works: \(working.joined(separator: ", "))."
                case .magic:
                    let magic = try await transport.checkMagic()
                    self.magicCheck = magic
                    self.nearFieldStatus = magic.summary
                }
            } catch {
                self.nearFieldStatus = error.localizedDescription
            }
            self.nearFieldBusy = false
        }
    }

    /// Raw bytes from the serial monitor. The text may hold spaces or dashes.
    func sendRaw(_ text: String, to reader: NearFieldReader) {
        let bytes = Self.hexBytes(text)
        guard !bytes.isEmpty else {
            nearFieldStatus = "Enter hex bytes, for example FF CA 00 00 00."
            return
        }
        guard let transport = nearFieldTransport(for: reader) else {
            nearFieldStatus = "Cannot open \(reader.name). Is it still connected?"
            return
        }
        rawExchanges.append(RawExchange(direction: .sent, hex: bytes.hexString, note: reader.name))
        nearFieldBusy = true
        Task { [weak self] in
            guard let self else { return }
            do {
                let answer = try await transport.sendRaw(bytes)
                self.rawExchanges.append(RawExchange(direction: .received,
                                                     hex: answer.hexString,
                                                     note: answer.isEmpty ? "no answer" : nil))
                self.nearFieldStatus = "\(bytes.count) byte(s) sent, \(answer.count) back."
            } catch {
                self.nearFieldStatus = error.localizedDescription
                self.rawExchanges.append(RawExchange(direction: .received, hex: "", note: "failed"))
            }
            self.nearFieldBusy = false
        }
    }

    func clearRawExchanges() { rawExchanges.removeAll() }

    /// Remembers a read card and shows it in the history.
    private func publish(_ tag: NearFieldTag, on reader: NearFieldReader) {
        nearFieldTag = tag
        tagHistory.record(tag)
        saveNearFieldLibraries()
        // A dump of a card already in the database is immediately comparable.
        if let saved = cardDatabase.card(uid: tag.uid) {
            cardComparison = cardDatabase.compare(tag, with: saved)
        }
    }

    func saveCurrentTag(label: String) {
        guard let tag = nearFieldTag else { return }
        let saved = cardDatabase.save(tag, label: label)
        saveNearFieldLibraries()
        nearFieldStatus = "Saved \(saved.label) (\(tag.chip.displayName))."
    }

    func compareCurrentTag(with card: SavedCard) {
        guard let tag = nearFieldTag else {
            nearFieldStatus = "Read a card first, then compare it with the database."
            return
        }
        cardComparison = cardDatabase.compare(tag, with: card)
        nearFieldStatus = cardComparison?.summary ?? "No comparison."
    }

    func deleteCard(_ card: SavedCard) {
        cardDatabase.remove(id: card.id)
        saveNearFieldLibraries()
    }

    func clearTagHistory() {
        tagHistory.clear()
        saveNearFieldLibraries()
    }

    /// Reads tag history and the card database once per launch.
    func loadNearFieldLibraries() {
        guard !nearFieldLibrariesLoaded else { return }
        nearFieldLibrariesLoaded = true
        let decoder = JSONDecoder()
        if let data = UserDefaults.standard.data(forKey: Self.tagHistoryKey),
           let history = try? decoder.decode(TagHistory.self, from: data) {
            tagHistory = history
        }
        if let data = UserDefaults.standard.data(forKey: Self.cardDatabaseKey),
           let database = try? decoder.decode(CardDatabase.self, from: data) {
            cardDatabase = database
        }
    }

    private func saveNearFieldLibraries() {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(tagHistory) {
            UserDefaults.standard.set(data, forKey: Self.tagHistoryKey)
        }
        if let data = try? encoder.encode(cardDatabase) {
            UserDefaults.standard.set(data, forKey: Self.cardDatabaseKey)
        }
    }

    /// Hex text to bytes, ignoring spaces, colons and dashes.
    static func hexBytes(_ text: String) -> [UInt8] {
        let digits = text.filter { $0.isHexDigit }
        guard digits.count >= 2, digits.count % 2 == 0 else { return [] }
        var bytes: [UInt8] = []
        var index = digits.startIndex
        while index < digits.endIndex {
            let next = digits.index(index, offsetBy: 2)
            guard let byte = UInt8(digits[index..<next], radix: 16) else { return [] }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    func canTuneRFID(_ family: RFIDFamily) -> Bool {
        canTune(frequency: family.frequency)
    }

    func tuneRFID(_ family: RFIDFamily) {
        guard let device = selectedDevice else {
            lastError = "Connect an SDR to observe \(family.name). RFID/NFC observation needs a radio."
            return
        }
        guard device.capabilities.isKnown else {
            lastError = "\(device.displayName) has not published its tuning range yet. Open it in Radios → Test stream first."
            return
        }
        guard canTuneRFID(family) else {
            lastError = "\(device.displayName) cannot tune \(family.frequencyLabel). RFID/NFC is receive-only; use a radio covering this band."
            return
        }
        let width = min(family.bandwidth, device.capabilities.maxSampleRate)
        select(.spectrum)
        applyBand(frequency: family.frequency, mode: .am, bandwidth: width, decoders: [])
        if !isRunning {
            start()
        } else {
            updateEngineConfiguration()
        }
        if isRunning {
            statusText = "\(family.name) · \(family.coupling.title) · \(Format.frequency(family.frequency))"
        }
        logger.info("RFID tune frequency_hz=\(family.frequency, privacy: .public) sample_rate=\(width, privacy: .public) coupling=\(family.coupling.rawValue, privacy: .public)")
    }

    /// Points the selected SDR at one Wi-Fi channel as a wideband energy view.
    /// It does not decode 802.11: the receiver gets an AM envelope and a
    /// spectrum/waterfall span no wider than the radio's sample rate.
    func tuneWiFi(_ network: WiFiNetwork) {
        tuneWiFi(centerFrequency: network.centerFrequency,
                 requestedWidth: Double(network.channelWidthMHz) * 1_000_000,
                 band: network.band,
                 label: "Wi-Fi \(network.band.rawValue) ch \(network.channelNumber)")
    }

    /// Tunes a representative channel in a band when there is no access point
    /// to select. This is how a high-band SDR explores a quiet Wi-Fi band.
    func tuneWiFi(band: WiFiBand) {
        tuneWiFi(centerFrequency: band.representativeFrequency,
                 requestedWidth: 20_000_000,
                 band: band,
                 label: "Wi-Fi \(band.rawValue) survey")
    }

    private func tuneWiFi(centerFrequency: Double,
                          requestedWidth: Double,
                          band: WiFiBand,
                          label: String) {
        guard centerFrequency > 0 else {
            lastError = "That network did not report a usable channel."
            return
        }
        guard let device = selectedDevice else {
            lastError = "Connect a wideband SDR to tune \(band.rawValue). The Mac's Wi-Fi scan works without one."
            return
        }
        let capabilities = device.capabilities
        guard capabilities.isKnown else {
            lastError = "\(device.displayName) has not published its tuning range yet. Open it in Radios → Test stream first."
            return
        }
        guard capabilities.canTune(centerFrequency) else {
            lastError = "\(device.displayName) cannot tune \(Format.frequency(centerFrequency)). Use a radio covering \(band.rawValue), such as a HackRF for 2.4/5 GHz."
            return
        }
        let width = WiFiChannelPlan.tuningWidth(channelWidthMHz: Int((requestedWidth / 1_000_000).rounded()),
                                                maxSampleRate: capabilities.maxSampleRate)
        guard width > 0 else {
            lastError = "\(device.displayName) did not publish a usable sample rate."
            return
        }

        select(.spectrum)
        applyBand(frequency: centerFrequency, mode: .am, bandwidth: width, decoders: [])
        if !isRunning { start() } else { updateEngineConfiguration() }
        if isRunning {
            statusText = "\(label) · \(Format.frequency(centerFrequency)) · SDR energy view"
        }
    }

    private func applyBand(frequency: Double,
                           mode: DemodulationMode,
                           bandwidth: Double,
                           decoders: Set<ReceiverFeature>) {
        tuning.frequency = frequency
        tuning.mode = mode
        tuning.bandwidth = max(bandwidth, mode.requiredBandwidth)
        tuning.decoders = decoders
    }

    func updateEngineConfiguration() {
        guard let engine else { return }
        let rate = preferredSampleRate
        if let source = engine.source as? SoapyIQSource {
            if abs(rate - engine.pipeline.configuration.sampleRate) > 1 {
                try? source.setSampleRate(rate)
            }
            try? source.retune(tuning.frequency)
            try? source.setGain(tuning.gain)
        }
        engine.pipeline.update(configuration: makeConfiguration(sampleRate: rate))
        engine.setReceiverLocation(receiverLocation)
    }

    private func makeConfiguration(sampleRate: Double) -> PipelineConfiguration {
        let available = tuning.decoders.filter { feature in
            feature.hasNativeDecoder && CapabilityEngine.evaluate(feature, on: capabilities).isAvailable
        }
        return PipelineConfiguration(centerFrequency: tuning.frequency,
                                     sampleRate: sampleRate,
                                     mode: tuning.mode,
                                     bandwidth: min(tuning.bandwidth, sampleRate),
                                     squelchDBFS: tuning.squelch,
                                     decoders: available,
                                     stereoEnabled: tuning.stereo,
                                     deemphasisUS: tuning.deemphasisUS)
    }

    func setGain(_ gain: Double) {
        tuning.gain = gain
        if let source = engine?.source as? SoapyIQSource {
            try? source.setGain(gain)
        }
    }

    func setVolume(_ volume: Float) {
        tuning.volume = min(max(volume, 0), 1)
        audioOutput?.setVolume(tuning.muted ? 0 : tuning.volume)
    }

    func toggleMute() {
        tuning.muted.toggle()
        audioOutput?.setVolume(tuning.muted ? 0 : tuning.volume)
    }

    // MARK: - Radio test

    func testSelectedRadio() {
        guard !isRunning, let device = selectedDevice else { return }
        radioTestResult = "Opening…"
        // Same stateless wrapper: the test opens the radio on a worker queue.
        nonisolated(unsafe) let bridge = soapy
        let frequency = tuning.frequency
        let gain = tuning.gain
        let rate = preferredSampleRate
        let correction = clockBook.ppm(for: device.id)
        DispatchQueue.global(qos: .userInitiated).async {
            let source = SoapyIQSource(descriptor: device, bridge: bridge, correctionPPM: correction)
            var samples = 0
            var failure: String?
            do {
                try source.open(centerFrequency: frequency, sampleRate: rate, gain: gain)
                var block = IQBlock()
                let deadline = Date().addingTimeInterval(1)
                while Date() < deadline && samples < 500_000 {
                    block.removeAll(keepingCapacity: true)
                    let read = try source.read(into: &block, maxSamples: 16_384)
                    samples += read
                    if read == 0 { usleep(2_000) }
                }
                source.close()
            } catch {
                failure = error.localizedDescription
            }
            let observed = source.descriptor.capabilities
            DispatchQueue.main.async {
                self.radioTestResult = failure.map { "Open failed: \($0)" } ?? "Read \(samples) samples"
                if let failure { self.lastError = failure }
                if let index = self.devices.firstIndex(where: { $0.id == device.id }) {
                    self.devices[index].capabilities = observed
                    self.devices[index].capabilitySource = .soapyObserved
                }
            }
        }
    }

    // MARK: - rtl_433 readiness

    struct RTL433Readiness {
        var ready: Bool
        var title: String
        var detail: String
        var command: String?
    }

    func rtl433Readiness(for device: DeviceDescriptor) -> RTL433Readiness {
        guard rtl433Installed else {
            return RTL433Readiness(ready: false,
                                   title: "rtl_433 not installed",
                                   detail: "\(externalTools.rtl433Path) is not executable. macRF shows no ISM devices until the helper exists.",
                                   command: ExternalToolSettings.rtl433Install)
        }
        guard rtl433Checked else {
            return RTL433Readiness(ready: false,
                                   title: "Checking rtl_433…",
                                   detail: "Reading the helper's compiled input list. No radio is touched yet.",
                                   command: nil)
        }
        switch RTL433Planner.plan(device: device,
                                  devices: devices,
                                  soapySupported: rtl433Banner.lowercased().contains("soapy"),
                                  band: ismBand) {
        case .success(let plan):
            let command = "\(externalTools.rtl433Path) \(plan.arguments.joined(separator: " "))"
            return RTL433Readiness(ready: true,
                                   title: "rtl_433 can open this radio",
                                   detail: "",
                                   command: command)
        case .failure(.unsupportedRadio(let reason)):
            return RTL433Readiness(ready: false,
                                   title: "This build cannot open the radio",
                                   detail: reason,
                                   command: nil)
        }
    }

    // MARK: - Acknowledgement

    func acknowledge() {
        setAcknowledgment(true)
    }

    func setAcknowledgment(_ value: Bool) {
        acknowledgment = value
        UserDefaults.standard.set(value, forKey: Self.acknowledgmentKey)
    }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
