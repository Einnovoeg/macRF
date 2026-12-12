import Foundation
import SDRKit
import CSoapyBridge

/// Maps the JSON entries returned by SoapySDR into app devices. Kept pure so a
/// simulated enumeration can exercise the exact production mapping without
/// pretending a radio is attached.
enum SoapyEnumeration {
    static func devices(from entries: [[String: String]]) -> [DeviceDescriptor] {
        entries.compactMap { entry in
            guard let driver = entry["driver"], !driver.isEmpty else { return nil }
            // Only the arguments SoapySDR needs to open *this* device. Feeding
            // the whole enumeration dictionary back into make() (label and
            // all) is what some drivers reject.
            let serial = entry["serial"].flatMap { $0.isEmpty ? nil : $0 }
            var args = "driver=\(driver)"
            if driver.lowercased() == "espsdr" {
                // SoapyESPSDR identifies a board by host or by USB, not by a
                // serial string. Preserve what enumeration returned; a bare
                // driver name defaults to the USB transport.
                if let host = entry["host"], !host.isEmpty {
                    args += ",host=\(host)"
                } else if let usb = entry["usb"], !usb.isEmpty {
                    args += ",usb=\(usb)"
                } else {
                    args += ",usb=1"
                }
            } else if let serial {
                args += ",serial=\(serial)"
            }
            let label = entry["label"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let identity = DeviceIdentity(driver: driver,
                                          product: label,
                                          serial: serial,
                                          usbVIDPID: nil)
            let profile = DeviceCapabilityResolver.profile(for: identity)
            // No profile means no published figures. Do not substitute a
            // made-up range; the UI says capabilities are unknown until the
            // radio is opened and SoapySDR reports them.
            let capabilities = profile?.capabilities ?? .none
            let source: DeviceCapabilitySource = profile == nil ? .unknown : .publishedProfile
            let networked = driver == "remote" || driver == "rtl_tcp"
                || (driver.lowercased() == "espsdr" && entry["host"] != nil)
            // ESP-SDR's board label varies with firmware and transport. Use its
            // published family name so the app presents one stable identity.
            let model = driver.lowercased() == "espsdr"
                ? (profile?.model ?? (label.isEmpty ? driver.uppercased() : label))
                : (label.isEmpty ? (profile?.model ?? driver.uppercased()) : label)
            return DeviceDescriptor(id: args,
                                    driver: driver,
                                    model: model,
                                    manufacturer: profile?.manufacturer ?? driver,
                                    product: label.isEmpty ? (profile?.model ?? driver) : label,
                                    serial: serial,
                                    connection: networked ? "Network" : "USB",
                                    capabilities: capabilities,
                                    usbVIDPID: profile?.usbIDs.first,
                                    capabilitySource: source)
        }
    }
}

/// Thin wrapper over the dlopen bridge. This is the only path to hardware:
/// macRF has no virtual radio, so without SoapySDR and an attached device the
/// app reports exactly that instead of inventing signals.
final class SoapyBridge {
    var isAvailable: Bool { wl_soapy_available() == 1 }

    var lastError: String {
        if let pointer = wl_soapy_error() {
            return String(cString: pointer)
        }
        return "SoapySDR is not available"
    }

    func enumerate() -> [DeviceDescriptor] {
        guard isAvailable, let pointer = wl_soapy_enumerate_json() else { return [] }
        defer { wl_free(UnsafeMutableRawPointer(pointer)) }
        let json = String(cString: pointer)
        guard let data = json.data(using: .utf8),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] else {
            return []
        }
        return SoapyEnumeration.devices(from: entries)
    }

    func open(args: String) -> UnsafeMutableRawPointer? {
        wl_soapy_open(args)
    }

    func close(_ handle: UnsafeMutableRawPointer) {
        wl_soapy_close(handle)
    }

    func capabilities(of handle: UnsafeMutableRawPointer) -> DeviceCapabilities? {
        // The bridge reports every range the driver publishes, pair by pair, so
        // an Airspy HF+ (0.5–31 MHz and 60–260 MHz) stays two ranges instead of
        // being presented as continuously tunable across the gap between them.
        let capacity = 32
        var rxPairs = [Double](repeating: 0, count: capacity * 2)
        var txPairs = [Double](repeating: 0, count: capacity * 2)
        var rxCount: Int32 = 0
        var txCount: Int32 = 0
        var minRate = 0.0, maxRate = 0.0
        var fullDuplex: Int32 = -1
        var antenna = [CChar](repeating: 0, count: 64)
        let ok = wl_soapy_capabilities(handle,
                                       &rxPairs, Int32(capacity), &rxCount,
                                       &txPairs, Int32(capacity), &txCount,
                                       &minRate, &maxRate, &fullDuplex, &antenna, 64)
        guard ok == 1 else { return nil }

        func ranges(_ pairs: [Double], count: Int32) -> [FrequencyRange] {
            guard count > 0 else { return [] }
            return (0..<Int(count)).compactMap { index in
                let low = pairs[index * 2]
                let high = pairs[index * 2 + 1]
                return high > low ? FrequencyRange(low, high) : nil
            }
        }

        var gainLow = 0.0, gainHigh = 0.0
        let haveGainRange = wl_soapy_gain_range(handle, &gainLow, &gainHigh) == 1

        let antennaName = String(cString: antenna)
        // A rate or range the driver did not report stays zero and reads as
        // unknown; the app never substitutes a figure of its own.
        return DeviceCapabilities.observed(
            rxRanges: ranges(rxPairs, count: rxCount),
            txRanges: ranges(txPairs, count: txCount),
            minSampleRate: minRate,
            maxSampleRate: maxRate,
            txChannels: txCount > 0 ? 1 : 0,
            fullDuplex: fullDuplex == 1,
            gainRangeDB: haveGainRange && gainHigh > gainLow ? gainLow...gainHigh : 0...0,
            antennas: antennaName.isEmpty ? ["RX"] : [antennaName])
    }

    func setFrequency(_ handle: UnsafeMutableRawPointer, _ hz: Double) -> Bool {
        wl_soapy_set_frequency(handle, hz) == 1
    }

    func setGain(_ handle: UnsafeMutableRawPointer, _ db: Double) -> Bool {
        wl_soapy_set_gain(handle, db) == 1
    }

    func setSampleRate(_ handle: UnsafeMutableRawPointer, _ rate: Double) -> Bool {
        wl_soapy_set_sample_rate(handle, rate) == 1
    }

    func startRX(_ handle: UnsafeMutableRawPointer, rate: Double, frequency: Double, gain: Double) -> Bool {
        wl_soapy_rx_start(handle, rate, frequency, gain) == 1
    }

    func read(_ handle: UnsafeMutableRawPointer, into buffer: UnsafeMutablePointer<Float>, frames: Int) -> Int {
        Int(wl_soapy_rx_read(handle, buffer, frames))
    }

    func stopRX(_ handle: UnsafeMutableRawPointer) {
        _ = wl_soapy_rx_stop(handle)
    }

    func startTX(_ handle: UnsafeMutableRawPointer, rate: Double, frequency: Double, gain: Double) -> Bool {
        wl_soapy_tx_start(handle, rate, frequency, gain) == 1
    }

    func write(_ handle: UnsafeMutableRawPointer, samples: UnsafePointer<Float>, frames: Int) -> Int {
        Int(wl_soapy_tx_write(handle, samples, frames))
    }

    func stopTX(_ handle: UnsafeMutableRawPointer) {
        _ = wl_soapy_tx_stop(handle)
    }
}

/// An IQSource backed by SoapySDR. The same handle can transmit when the radio
/// has a TX channel; RX and TX streams are opened on demand.
final class SoapyIQSource: IQSource {
    private(set) var descriptor: DeviceDescriptor
    private let bridge: SoapyBridge
    private var handle: UnsafeMutableRawPointer?
    private(set) var isOpen = false

    private var centerFrequency: Double = 100e6
    private var sampleRate: Double = 2_400_000
    private var gain: Double = 24
    private var scratch = [Float]()

    /// This radio's stored clock error, in parts per million.
    ///
    /// The correction is applied here and nowhere else, because this is the
    /// only code that names a frequency to the hardware. The DSP keeps working
    /// with the requested frequency: the radio is pulled onto it, so the
    /// spectrum, the decoders and the map all stay in the same frame of
    /// reference. Transmit uses the same correction, so a burst replay and a
    /// tone land where the operator asked.
    private(set) var clockCorrectionPPM: Double
    /// The frequency this radio was last given, after the correction. The panel
    /// shows it so the operator can see what the hardware was actually asked
    /// for, instead of trusting the requested number.
    private(set) var lastTunedHz: Double?

    init(descriptor: DeviceDescriptor, bridge: SoapyBridge, correctionPPM: Double = 0) {
        self.descriptor = descriptor
        self.bridge = bridge
        self.clockCorrectionPPM = correctionPPM
    }

    /// Frequency to hand the tuner so that `hz` lands on the air.
    private func tuned(_ hz: Double) -> Double {
        guard clockCorrectionPPM != 0 else { return hz }
        return hz / (1 + clockCorrectionPPM * 1e-6)
    }

    /// Stores a new correction. An open radio is retuned at once, so the change
    /// takes effect without a restart.
    func setClockCorrection(_ ppm: Double) {
        clockCorrectionPPM = ppm
        guard let handle, isOpen else { return }
        let frequency = tuned(centerFrequency)
        _ = bridge.setFrequency(handle, frequency)
        lastTunedHz = frequency
    }

    func open(centerFrequency: Double, sampleRate: Double, gain: Double) throws {
        guard let handle = bridge.open(args: descriptor.id) else {
            throw SDRDeviceError.deviceUnavailable(bridge.lastError)
        }
        self.handle = handle
        if let observed = bridge.capabilities(of: handle) {
            descriptor.capabilities = descriptor.capabilities.merged(with: observed)
        }
        self.centerFrequency = centerFrequency
        self.sampleRate = sampleRate
        self.gain = gain
        let frequency = tuned(centerFrequency)
        guard bridge.startRX(handle, rate: sampleRate, frequency: frequency, gain: gain) else {
            bridge.close(handle)
            self.handle = nil
            throw SDRDeviceError.ioFailure(bridge.lastError)
        }
        lastTunedHz = frequency
        isOpen = true
    }

    func read(into buffer: inout IQBlock, maxSamples: Int) throws -> Int {
        guard let handle else { throw SDRDeviceError.notOpen }
        let frames = max(1024, maxSamples)
        if scratch.count < frames * 2 {
            scratch = [Float](repeating: 0, count: frames * 2)
        }
        let read = scratch.withUnsafeMutableBufferPointer { pointer -> Int in
            guard let base = pointer.baseAddress else { return 0 }
            return bridge.read(handle, into: base, frames: frames)
        }
        // 0 means the read timed out or the host dropped a packet; the stream
        // is still running. Only a negative result is fatal.
        guard read > 0 else {
            if read < 0 { throw SDRDeviceError.ioFailure(bridge.lastError) }
            return 0
        }
        buffer = scratch.withUnsafeBufferPointer { pointer in
            let slice = UnsafeBufferPointer(rebasing: pointer[0..<(read * 2)])
            return IQConversion.fromFloat32(slice, count: read)
        }
        return read
    }

    func retune(_ hz: Double) throws {
        centerFrequency = hz
        guard let handle, isOpen else { return }
        let frequency = tuned(hz)
        guard bridge.setFrequency(handle, frequency) else {
            throw SDRDeviceError.ioFailure(bridge.lastError)
        }
        lastTunedHz = frequency
    }

    func setSampleRate(_ hz: Double) throws {
        sampleRate = hz
        guard let handle, isOpen else { return }
        bridge.stopRX(handle)
        guard bridge.startRX(handle, rate: hz, frequency: tuned(centerFrequency), gain: gain) else {
            throw SDRDeviceError.ioFailure(bridge.lastError)
        }
    }

    func setGain(_ db: Double) throws {
        gain = db
        guard let handle, isOpen else { return }
        guard bridge.setGain(handle, db) else {
            throw SDRDeviceError.ioFailure(bridge.lastError)
        }
    }

    func close() {
        guard let handle else { return }
        bridge.stopRX(handle)
        bridge.close(handle)
        self.handle = nil
        isOpen = false
    }

    // MARK: - Transmit

    /// The only transmit entry point. The IQ comes from `WaveformGenerator`, so
    /// a waveform change is exercised by the unit tests that render it, and a
    /// replayed burst is the same measured pulse train the studio shows.
    /// Authorisation happens in `TransmitGate` before this is reached.
    func transmit(plan: TransmitPlan) throws {
        guard let handle else { throw SDRDeviceError.notOpen }
        guard bridge.startTX(handle, rate: plan.sampleRate, frequency: tuned(plan.frequency), gain: plan.gainDB) else {
            throw SDRDeviceError.ioFailure(bridge.lastError)
        }
        defer { bridge.stopTX(handle) }

        // `interleavedChunks` is the generator's own output; this target does no
        // waveform or sample conversion of its own.
        for samples in WaveformGenerator.interleavedChunks(plan: plan) {
            let frames = samples.count / 2
            guard frames > 0 else { continue }
            let written = samples.withUnsafeBufferPointer { pointer -> Int in
                guard let base = pointer.baseAddress else { return 0 }
                return bridge.write(handle, samples: base, frames: frames)
            }
            if written <= 0 { throw SDRDeviceError.ioFailure(bridge.lastError) }
        }
    }
}
