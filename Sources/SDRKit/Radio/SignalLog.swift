import Foundation

/// One channel the scanner has actually heard above the squelch. This is the
/// listening-post record: what was heard, how strong, when, and how often.
public struct SignalHit: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var label: String
    public var frequency: Double
    public var mode: DemodulationMode
    public var peakDBFS: Float
    public var lastDBFS: Float
    public var firstHeard: Date
    public var lastHeard: Date
    public var hits: Int
}

/// Most-recent-first log of heard channels, persisted by the app.
public struct SignalLog: Codable, Sendable, Equatable {
    public private(set) var hits: [SignalHit]
    public var capacity: Int

    public init(hits: [SignalHit] = [], capacity: Int = 100) {
        self.hits = hits
        self.capacity = capacity
    }

    public mutating func record(_ channel: ScanChannel,
                                dBFS: Float,
                                at date: Date = Date()) {
        if let index = hits.firstIndex(where: { $0.id == channel.id }) {
            var hit = hits.remove(at: index)
            hit.hits += 1
            hit.peakDBFS = max(hit.peakDBFS, dBFS)
            hit.lastDBFS = dBFS
            hit.lastHeard = date
            hit.label = channel.label
            hit.frequency = channel.frequency
            hit.mode = channel.mode
            hits.insert(hit, at: 0)
        } else {
            hits.insert(SignalHit(id: channel.id,
                                  label: channel.label,
                                  frequency: channel.frequency,
                                  mode: channel.mode,
                                  peakDBFS: dBFS,
                                  lastDBFS: dBFS,
                                  firstHeard: date,
                                  lastHeard: date,
                                  hits: 1),
                        at: 0)
        }
        if hits.count > capacity { hits.removeLast(hits.count - capacity) }
    }

    public mutating func clear() {
        hits.removeAll()
    }

    public func mostRecent(limit: Int = 20) -> [SignalHit] {
        Array(hits.prefix(limit))
    }
}

public extension Scanner {
    /// Median of recent channel-power readings: a robust noise floor that a
    /// single strong burst will not drag upward.
    static func noiseFloor(_ samples: [Float]) -> Float? {
        let sorted = samples.sorted()
        guard !sorted.isEmpty else { return nil }
        return sorted[sorted.count / 2]
    }

    /// Squelch that sits `margin` dB above the measured noise floor, clamped to
    /// the range the UI exposes.
    static func recommendedSquelch(from samples: [Float], margin: Float = 8) -> Float? {
        guard let floor = noiseFloor(samples) else { return nil }
        return min(max(floor + margin, -110), -30)
    }
}
