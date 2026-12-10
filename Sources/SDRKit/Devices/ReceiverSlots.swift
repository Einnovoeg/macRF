import Foundation

/// Which radio each running engine holds.
///
/// A physical SDR can only be opened once. Claiming the device that another
/// slot already holds fails instead of silently producing a second engine
/// pointed at the same hardware, and the caller can then say which slot has it.
public struct ReceiverSlots: Sendable {
    public enum Slot: String, Sendable {
        case primary
        case secondary
        case remote

        public var title: String {
            switch self {
            case .primary: return "the main receiver"
            case .secondary: return "the second radio"
            case .remote: return "Remote Studio"
            }
        }
    }

    private var owners: [String: Slot] = [:]

    public init() {}

    /// Devices currently held by any slot.
    public var ids: Set<String> { Set(owners.keys) }

    public func holder(of deviceID: String) -> Slot? { owners[deviceID] }

    /// Claims `deviceID` for `slot`. Reclaiming the same slot is idempotent and
    /// replaces that slot's previous device. Returns false when another slot
    /// already holds the device; the claim is then not taken.
    @discardableResult
    public mutating func claim(_ deviceID: String, for slot: Slot) -> Bool {
        if let current = owners[deviceID], current != slot { return false }
        owners = owners.filter { $0.value != slot }
        owners[deviceID] = slot
        return true
    }

    public mutating func release(_ slot: Slot) {
        owners = owners.filter { $0.value != slot }
    }
}
