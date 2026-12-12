import Foundation

/// One tag seen and read. History keeps these newest-first and bounds the list,
/// so a long session does not grow without limit.
public struct TagRecord: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(uid)-\(seenAt.timeIntervalSince1970)" }
    public var uid: String
    public var chip: NearFieldChip
    public var reader: String
    public var seenAt: Date
    public var count: Int
    /// Memory image as hex, when the read produced one.
    public var memory: String?

    public init(uid: String, chip: NearFieldChip, reader: String, seenAt: Date = Date(), count: Int = 1, memory: String? = nil) {
        self.uid = uid
        self.chip = chip
        self.reader = reader
        self.seenAt = seenAt
        self.count = count
        self.memory = memory
    }

    public var spacedUID: String {
        stride(from: 0, to: uid.count, by: 2).map { index -> String in
            let start = uid.index(uid.startIndex, offsetBy: index)
            let end = uid.index(start, offsetBy: min(2, uid.count - index))
            return String(uid[start..<end])
        }.joined(separator: " ")
    }
}

/// What has been read in this session. A repeat read of the same UID bumps its
/// count and its time instead of adding a duplicate row.
public struct TagHistory: Codable, Sendable, Equatable {
    public private(set) var records: [TagRecord]
    public var capacity: Int

    public init(records: [TagRecord] = [], capacity: Int = 200) {
        self.records = records
        self.capacity = capacity
    }

    @discardableResult
    public mutating func record(_ tag: NearFieldTag, at date: Date = Date()) -> TagRecord {
        if let index = records.firstIndex(where: { $0.uid == tag.uid }) {
            var existing = records.remove(at: index)
            existing.seenAt = date
            existing.count += 1
            existing.reader = tag.reader
            if let memory = tag.memory { existing.memory = memory.hexString }
            records.insert(existing, at: 0)
            return existing
        }
        let fresh = TagRecord(uid: tag.uid,
                              chip: tag.chip,
                              reader: tag.reader,
                              seenAt: date,
                              memory: tag.memory?.hexString)
        records.insert(fresh, at: 0)
        if records.count > capacity { records.removeLast(records.count - capacity) }
        return fresh
    }

    public mutating func clear() { records.removeAll() }

    public var uniqueUIDs: Int { Set(records.map(\.uid)).count }
}

/// A card the operator chose to keep, with an optional memory image so a later
/// read can be compared with it.
public struct SavedCard: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var label: String
    public var uid: String
    public var chip: NearFieldChip
    public var savedAt: Date
    public var memory: String?

    public init(id: UUID = UUID(), label: String, uid: String, chip: NearFieldChip, savedAt: Date = Date(), memory: String? = nil) {
        self.id = id
        self.label = label
        self.uid = uid
        self.chip = chip
        self.savedAt = savedAt
        self.memory = memory
    }
}

/// The saved-card list. Comparison is by UID and chip; a remembered memory
/// image is compared byte for byte when both sides have one.
public struct CardDatabase: Codable, Sendable, Equatable {
    public private(set) var cards: [SavedCard]

    public init(cards: [SavedCard] = []) { self.cards = cards }

    @discardableResult
    public mutating func save(_ tag: NearFieldTag, label: String, at date: Date = Date()) -> SavedCard {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let card = SavedCard(label: name.isEmpty ? "Card \(cards.count + 1)" : name,
                             uid: tag.uid,
                             chip: tag.chip,
                             savedAt: date,
                             memory: tag.memory?.hexString)
        if let index = cards.firstIndex(where: { $0.uid == tag.uid }) {
            cards[index] = card
        } else {
            cards.insert(card, at: 0)
        }
        return card
    }

    public mutating func remove(id: UUID) { cards.removeAll { $0.id == id } }

    public func card(uid: String) -> SavedCard? { cards.first { $0.uid == uid } }

    public func compare(_ tag: NearFieldTag, with card: SavedCard) -> CardComparison {
        CardComparison(uidMatches: card.uid == tag.uid,
                       chipMatches: card.chip == tag.chip,
                       savedChip: card.chip,
                       seenChip: tag.chip,
                       dumpDifference: Self.dumpDifference(saved: card.memory, seen: tag.memory?.hexString))
    }

    /// Byte difference between two hex dumps, or nil when either side has none.
    public static func dumpDifference(saved: String?, seen: String?) -> Int? {
        guard let saved, let seen, !saved.isEmpty, !seen.isEmpty else { return nil }
        let a = stride(from: 0, to: saved.count, by: 2).compactMap { offset -> UInt8? in
            let start = saved.index(saved.startIndex, offsetBy: offset)
            guard let end = saved.index(start, offsetBy: 2, limitedBy: saved.endIndex) else { return nil }
            return UInt8(saved[start..<end], radix: 16)
        }
        let b = stride(from: 0, to: seen.count, by: 2).compactMap { offset -> UInt8? in
            let start = seen.index(seen.startIndex, offsetBy: offset)
            guard let end = seen.index(start, offsetBy: 2, limitedBy: seen.endIndex) else { return nil }
            return UInt8(seen[start..<end], radix: 16)
        }
        let length = max(a.count, b.count)
        var difference = 0
        for index in 0..<length where index >= a.count || index >= b.count || a[index] != b[index] {
            difference += 1
        }
        return difference
    }
}

public struct CardComparison: Sendable, Equatable {
    public var uidMatches: Bool
    public var chipMatches: Bool
    public var savedChip: NearFieldChip
    public var seenChip: NearFieldChip
    /// Nil when one side has no memory image.
    public var dumpDifference: Int?

    public var summary: String {
        if !uidMatches { return "A different card." }
        var parts = ["Same UID"]
        parts.append(chipMatches ? "same chip" : "chip differs (\(savedChip.displayName) → \(seenChip.displayName))")
        if let dumpDifference {
            parts.append(dumpDifference == 0 ? "memory identical" : "\(dumpDifference) byte(s) differ")
        }
        return parts.joined(separator: ", ") + "."
    }
}

/// The bytes a serial monitor shows: one hex line per direction, newest last.
public struct RawExchange: Identifiable, Sendable, Equatable {
    public enum Direction: String, Sendable { case sent = "→", received = "←" }
    public var id: UUID
    public var direction: Direction
    public var hex: String
    public var at: Date
    public var note: String?

    public init(id: UUID = UUID(), direction: Direction, hex: String, at: Date = Date(), note: String? = nil) {
        self.id = id
        self.direction = direction
        self.hex = hex
        self.at = at
        self.note = note
    }
}
