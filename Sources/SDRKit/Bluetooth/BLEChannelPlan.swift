import Foundation

/// One of the 40 Bluetooth LE RF channels. Data channels are 0–36; the three
/// advertising channels are 37 (2402 MHz), 38 (2426 MHz) and 39 (2480 MHz).
public struct BLEChannel: Identifiable, Sendable, Equatable {
    public enum Kind: String, Sendable {
        case data
        case advertising
    }

    public var index: Int
    public var frequency: Double
    public var kind: Kind

    public var id: Int { index }

    public var label: String {
        "\(kind == .advertising ? "ADV" : "DATA") \(index)"
    }
}

public enum BLEChannelPlan {
    public static let advertisingChannels: [BLEChannel] = [
        BLEChannel(index: 37, frequency: 2_402_000_000, kind: .advertising),
        BLEChannel(index: 38, frequency: 2_426_000_000, kind: .advertising),
        BLEChannel(index: 39, frequency: 2_480_000_000, kind: .advertising)
    ]

    /// Data channels fill 2404–2478 MHz in 2 MHz steps, stepping around the
    /// advertising channels at 2426 and 2480 MHz. Channel 11 is therefore
    /// 2428 MHz, not 2426 MHz.
    public static let dataChannels: [BLEChannel] = (0...36).map { index in
        let base = 2_404_000_000 + Double(index) * 2_000_000
        return BLEChannel(index: index,
                          frequency: base + (index >= 11 ? 2_000_000 : 0),
                          kind: .data)
    }

    public static let all: [BLEChannel] = dataChannels + advertisingChannels

    public static func channel(forFrequency frequency: Double) -> BLEChannel? {
        all.first { abs($0.frequency - frequency) < 100_000 }
    }

    public static func advertisingChannel(forFrequency frequency: Double) -> BLEChannel? {
        advertisingChannels.first { abs($0.frequency - frequency) < 100_000 }
    }

    public static func dataChannel(index: Int) -> BLEChannel? {
        guard index >= 0, index < dataChannels.count else { return nil }
        return dataChannels[index]
    }

    /// Bluetooth 4.0 channel selection algorithm #1. `lastChannel` is the last
    /// *unmapped* channel (0–36) and `hopIncrement` is 5–16 on real links.
    /// Channels absent from `usedChannels` are skipped.
    public static func nextDataChannelCSA1(lastChannel: Int,
                                           hopIncrement: Int,
                                           usedChannels: Set<Int> = Set(0...36)) -> Int {
        let hop = min(max(hopIncrement, 1), 36)
        let used = usedChannels.isEmpty
            ? Array(0...36)
            : usedChannels.filter { (0...36).contains($0) }.sorted()
        guard !used.isEmpty else { return 0 }
        let unmapped = (((lastChannel % 37) + 37) % 37 + hop) % 37
        if used.contains(unmapped) { return unmapped }
        // CSA#1 remaps by indexing the used-channel list with
        // unmappedChannel modulo the number of used channels.
        return used[unmapped % used.count]
    }

    /// Converts an absolute frequency to the channel plan entry nearest to it,
    /// without the tight tolerance used by `channel(forFrequency:)`.
    public static func nearestChannel(to frequency: Double) -> BLEChannel? {
        all.min { abs($0.frequency - frequency) < abs($1.frequency - frequency) }
    }
}
