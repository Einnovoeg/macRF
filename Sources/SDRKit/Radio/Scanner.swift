import Foundation

public struct ScanChannel: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var label: String
    public var frequency: Double
    public var mode: DemodulationMode
    public var bandwidth: Double
    public var decoder: ReceiverFeature?
    public var skip: Bool

    public init(id: String, label: String, frequency: Double, mode: DemodulationMode,
                bandwidth: Double, decoder: ReceiverFeature? = nil,
                skip: Bool = false) {
        self.id = id
        self.label = label
        self.frequency = frequency
        self.mode = mode
        self.bandwidth = bandwidth
        self.decoder = decoder
        self.skip = skip
    }
}

public struct ScanList: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var channels: [ScanChannel]

    public init(id: String, name: String, channels: [ScanChannel]) {
        self.id = id
        self.name = name
        self.channels = channels
    }

    /// A whole broadcast band, one channel per FM raster step. The scanner
    /// needs a band with real signals in it by default, not a handful of
    /// unrelated presets.
    public static func fmBroadcast(from low: Double = 88.1e6,
                                   to high: Double = 107.9e6,
                                   step: Double = 200_000) -> ScanList {
        var channels: [ScanChannel] = []
        var frequency = low
        while frequency <= high + 1 {
            let rounded = (frequency / 100_000).rounded() * 100_000
            channels.append(ScanChannel(id: String(format: "fm-%.1f", rounded / 1e6),
                                        label: String(format: "FM %.1f", rounded / 1e6),
                                        frequency: rounded,
                                        mode: .wfm,
                                        bandwidth: 200_000))
            frequency += step
        }
        return ScanList(id: "fm-broadcast", name: "FM broadcast", channels: channels)
    }

    public static func fromPresets(_ presets: [ChannelPreset], name: String = "Preset scan") -> ScanList {
        ScanList(id: "presets-\(name)", name: name, channels: presets.map {
            ScanChannel(id: $0.id, label: $0.name, frequency: $0.frequency,
                        mode: $0.mode, bandwidth: $0.bandwidth, decoder: $0.decoder)
        })
    }
}

public enum ScanDecision: Equatable, Sendable {
    case idle
    case tune(ScanChannel)
    case stay(ScanChannel)
    case hold(ScanChannel)
}

/// Dwell-and-skip scanner. Deterministic when supplied a clock, so the logic
/// can be unit tested without timers.
public final class Scanner {
    public enum State: String, Sendable {
        case idle
        case scanning
        case holding
    }

    public private(set) var state: State = .idle
    public private(set) var currentIndex = 0
    public var dwellSeconds: TimeInterval = 0.5
    public var resumeSeconds: TimeInterval = 3.0
    public var squelchDBFS: Float = -55
    public var scanList: ScanList

    private var lastChange = Date.distantPast
    private var holdUntil: Date?

    public init(scanList: ScanList) {
        self.scanList = scanList
    }

    public var current: ScanChannel? {
        guard scanList.channels.indices.contains(currentIndex) else { return nil }
        return scanList.channels[currentIndex]
    }

    public func start(now: Date = Date()) {
        state = .scanning
        lastChange = now
        currentIndex = firstScannableIndex(from: currentIndex)
    }

    public func stop() {
        state = .idle
        holdUntil = nil
    }

    public func hold(now: Date = Date()) {
        guard current != nil else { return }
        state = .holding
        holdUntil = now.addingTimeInterval(resumeSeconds)
    }

    public func next(now: Date = Date()) {
        currentIndex = firstScannableIndex(from: currentIndex + 1)
        lastChange = now
    }

    /// Advances the scanner based on the measured channel power.
    @discardableResult
    public func tick(signalDBFS: Float, now: Date = Date()) -> ScanDecision {
        guard let channel = current else { return .idle }
        switch state {
        case .idle:
            return .idle
        case .scanning:
            if signalDBFS > squelchDBFS {
                state = .holding
                holdUntil = now.addingTimeInterval(resumeSeconds)
                return .hold(channel)
            }
            if now.timeIntervalSince(lastChange) >= dwellSeconds {
                next(now: now)
                if let nextChannel = current { return .tune(nextChannel) }
                return .idle
            }
            return .stay(channel)
        case .holding:
            if let until = holdUntil, now >= until {
                state = .scanning
                next(now: now)
                if let nextChannel = current { return .tune(nextChannel) }
                return .idle
            }
            // One `.hold` marks the start of a detection; the rest of the
            // dwell is `.stay`, so the log counts channels once per encounter.
            return .stay(channel)
        }
    }

    private func firstScannableIndex(from start: Int) -> Int {
        let count = scanList.channels.count
        guard count > 0 else { return 0 }
        for offset in 0..<count {
            let index = (start + offset) % count
            if !scanList.channels[index].skip { return index }
        }
        return 0
    }
}
