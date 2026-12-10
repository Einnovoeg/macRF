import Foundation

/// A receive job that can be given to one radio: where to tune, how wide, and
/// which decoders run. Defaults come from the published channel plans, so a
/// caller only has to name the kind.
public enum RadioTaskKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case audio
    case adsb
    case aprs
    case pocsag
    case ism
    case rds
    case eas
    case ais
    case ook

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .audio: return "Audio receiver"
        case .adsb: return "ADS-B aircraft"
        case .aprs: return "APRS packet"
        case .pocsag: return "POCSAG paging"
        case .ism: return "ISM sensors (rtl_433)"
        case .rds: return "RDS station data"
        case .eas: return "EAS / SAME alerts"
        case .ais: return "AIS marine"
        case .ook: return "RF remote & burst analysis"
        }
    }

    /// The capability the planner evaluates for this task.
    public var feature: ReceiverFeature {
        switch self {
        case .audio: return .audio
        case .adsb: return .adsb
        case .aprs: return .aprs
        case .pocsag: return .pocsag
        case .ism: return .ism
        case .rds: return .rds
        case .eas: return .eas
        case .ais: return .ais
        case .ook: return .ook
        }
    }

    public var frequency: Double {
        switch self {
        case .audio, .rds: return 98e6
        case .adsb: return 1_090e6
        case .aprs: return 144.390e6
        case .pocsag: return 153.350e6
        case .ism, .ook: return 433.92e6
        case .eas: return 162.550e6
        case .ais: return 161.975e6
        }
    }

    public var mode: DemodulationMode {
        switch self {
        case .audio, .rds: return .wfm
        case .adsb, .ism, .ook: return .am
        case .aprs, .pocsag, .eas, .ais: return .nfm
        }
    }

    public var bandwidth: Double {
        switch self {
        case .audio, .rds: return 200_000
        case .adsb: return 2_000_000
        case .aprs: return 15_000
        case .pocsag, .eas: return 12_500
        case .ism: return 1_000_000
        case .ais: return 25_000
        case .ook: return 2_000_000
        }
    }

    public var decoders: Set<ReceiverFeature> {
        switch self {
        case .audio: return []
        case .adsb: return [.adsb]
        case .aprs: return [.aprs]
        case .pocsag: return [.pocsag]
        case .ism: return []
        case .rds: return [.rds]
        case .eas: return [.eas]
        case .ais: return [.ais]
        case .ook: return [.ook]
        }
    }

    /// Sample rate handed to the radio when it can deliver it. Rounded values
    /// that are known to work on the common hardware.
    public var preferredSampleRate: Double {
        switch self {
        case .audio, .rds: return 1_024_000
        case .adsb: return 2_400_000
        case .aprs, .pocsag, .eas, .ais: return 240_000
        case .ism: return 1_024_000
        case .ook: return 2_000_000
        }
    }
}

public struct RadioTask: Sendable, Equatable {
    public var kind: RadioTaskKind
    public var frequency: Double
    public var mode: DemodulationMode
    public var bandwidth: Double
    public var decoders: Set<ReceiverFeature>
    public var preferredSampleRate: Double

    public init(kind: RadioTaskKind,
                frequency: Double? = nil,
                mode: DemodulationMode? = nil,
                bandwidth: Double? = nil,
                decoders: Set<ReceiverFeature>? = nil,
                preferredSampleRate: Double? = nil) {
        self.kind = kind
        self.frequency = frequency ?? kind.frequency
        self.mode = mode ?? kind.mode
        self.bandwidth = bandwidth ?? kind.bandwidth
        self.decoders = decoders ?? kind.decoders
        self.preferredSampleRate = preferredSampleRate ?? kind.preferredSampleRate
    }
}

public enum RadioPlanFailure: Error, Equatable, Sendable {
    case noRadio
    case allInUse([String])
    case noneCapable(reasons: [String])

    public func message(for task: RadioTask) -> String {
        switch self {
        case .noRadio:
            return "No free radio is attached: connect an SDR to run \(task.kind.title)."
        case .allInUse(let names):
            return "Every attached radio is already in use (\(names.joined(separator: ", "))). Stop one task before starting \(task.kind.title)."
        case .noneCapable(let reasons):
            return "No attached radio can run \(task.kind.title):\n" + reasons.joined(separator: "\n")
        }
    }
}

public struct RadioAssignment: Sendable, Equatable {
    public var device: DeviceDescriptor
    public var task: RadioTask
    public var sampleRate: Double
    /// Why this radio, in plain language. Shown next to the running task.
    public var reason: String

    public init(device: DeviceDescriptor, task: RadioTask, sampleRate: Double, reason: String) {
        self.device = device
        self.task = task
        self.sampleRate = sampleRate
        self.reason = reason
    }
}

/// Chooses the radio that should run a task using only what the hardware
/// publishes. It never guesses a range: a device with unknown capabilities is
/// still eligible, but the assignment says the numbers are unknown until
/// SoapySDR opens it.
public enum RadioPlanner {
    public static func assign(_ task: RadioTask,
                              among radios: [DeviceDescriptor],
                              inUse: Set<String> = []) -> Result<RadioAssignment, RadioPlanFailure> {
        guard !radios.isEmpty else { return .failure(.noRadio) }
        let free = radios.filter { !inUse.contains($0.id) }
        guard !free.isEmpty else {
            return .failure(.allInUse(radios.map(\.displayName)))
        }

        var reasons: [String] = []
        var candidates: [(device: DeviceDescriptor, score: Double, reason: String)] = []

        for device in free {
            let capabilities = device.capabilities
            guard capabilities.isKnown else {
                candidates.append((device, 1_000,
                                   "\(device.displayName): capabilities are unknown until SoapySDR opens it"))
                continue
            }
            let availability = CapabilityEngine.evaluate(task.kind.feature, on: capabilities)
            switch availability {
            case .unavailable(let reason):
                reasons.append("\(device.displayName): \(reason)")
                continue
            case .available, .limited:
                // A feature can be reported as available while the specific
                // frequency sits in a hole between disjoint ranges (an Airspy
                // HF+ cannot hear 45 MHz). Refuse with that reason instead of
                // placing the task where the radio cannot tune.
                guard capabilities.canTune(task.frequency) else {
                    reasons.append("\(device.displayName): does not cover \(FrequencyRange.format(task.frequency)).")
                    continue
                }
                // Prefer the narrowest radio that can do the job, so a wideband
                // device stays free for TV or a second decode.
                let score = capabilities.maxSampleRate / 1_000_000
                    - Double(capabilities.adcBits) * 0.1
                let detail = availability.reason.map { " (\($0))" } ?? ""
                candidates.append((device, score,
                                   "\(device.displayName) covers \(FrequencyRange.format(task.frequency)) at up to \(FrequencyRange.format(capabilities.maxSampleRate))\(detail)"))
            }
        }

        guard let best = candidates.min(by: { $0.score < $1.score }) else {
            return .failure(.noneCapable(reasons: reasons))
        }

        let sampleRate = sampleRate(for: task, on: best.device)
        var reason = best.reason
        if best.device.capabilities.isKnown {
            reason += "; running at \(FrequencyRange.format(sampleRate))"
        } else {
            reason += "; \(FrequencyRange.format(sampleRate)) requested"
        }
        return .success(RadioAssignment(device: best.device,
                                        task: task,
                                        sampleRate: sampleRate,
                                        reason: reason))
    }

    /// The chosen rate respects the device's published ceiling when it has one.
    public static func sampleRate(for task: RadioTask, on device: DeviceDescriptor) -> Double {
        let maximum = device.capabilities.maxSampleRate
        guard maximum > 0 else { return task.preferredSampleRate }
        return min(task.preferredSampleRate, maximum)
    }
}
