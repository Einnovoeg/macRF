import Foundation
#if canImport(CryptoTokenKit)
import CryptoTokenKit
#endif

/// A reader that can act as an input device for macRF's RFID screen, next to
/// the SDR observation path. These are tools that energize the field and speak
/// the tag protocol themselves; macRF asks them for the card and keeps the RF
/// observation on the radio.
public enum NearFieldReaderKind: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Any USB CCID smart-card / NFC reader the system already knows about,
    /// reached through CryptoTokenKit. No vendor driver is needed.
    case smartCard
    /// Proxmark3 with its client installed. macRF hands the client a command.
    case proxmark
    /// Chameleon Ultra over its USB serial port.
    case chameleon
    /// Flipper Zero over its USB serial CLI.
    case flipper

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .smartCard: return "USB smart-card reader"
        case .proxmark: return "Proxmark3"
        case .chameleon: return "Chameleon Ultra"
        case .flipper: return "Flipper Zero"
        }
    }

    /// What this build can do with the reader today. Written out so the screen
    /// cannot promise more than the code delivers.
    public var capability: String {
        switch self {
        case .smartCard:
            return "Reads the card answer (ATR) and the UID over PC/SC."
        case .proxmark:
            return "Client path: identify, block dump, default-key check and magic-card check."
        case .chameleon:
            return "Serial frames: ISO 14443-A identify, and raw command frames."
        case .flipper:
            return "CLI path: identify through `nfc detect` / `rfid read`, and a raw line monitor."
        }
    }
}

/// One reader found on this Mac.
public struct NearFieldReader: Identifiable, Sendable, Equatable {
    public var id: String
    public var kind: NearFieldReaderKind
    public var name: String
    /// Serial node or executable path, when the reader was found that way.
    public var path: String?

    public init(id: String? = nil, kind: NearFieldReaderKind, name: String, path: String? = nil) {
        self.id = id ?? "\(kind.rawValue):\(path ?? name)"
        self.kind = kind
        self.name = name
        self.path = path
    }
}

/// The card a reader answered with.
public struct NearFieldCard: Sendable, Equatable {
    public var atr: String
    public var uid: String?
    public var protocolName: String?

    public init(atr: String, uid: String? = nil, protocolName: String? = nil) {
        self.atr = atr
        self.uid = uid
        self.protocolName = protocolName
    }
}

public enum NearFieldError: Error, LocalizedError, Equatable {
    case noReaderService
    case noSuchSlot
    case noCard
    case cardRefused

    public var errorDescription: String? {
        switch self {
        case .noReaderService: return "macOS did not offer the smart-card service. Is a reader plugged in?"
        case .noSuchSlot: return "That reader is no longer connected."
        case .noCard: return "No card is on the reader."
        case .cardRefused: return "The card answered, but not with a UID."
        }
    }
}

/// Anything that can answer "what card is on this reader?". Kept narrow so the
/// screen and its tests can use a stand-in instead of real hardware.
public protocol NearFieldCardSource: Sendable {
    func slotNames() -> [String]
    func card(inSlot slot: String) async throws -> NearFieldCard
}

/// PC/SC through CryptoTokenKit. USB CCID readers need no vendor driver.
public struct SmartCardSource: NearFieldCardSource, APDUChannel {
    public init() {}

    /// One APDU on the card in `slot`, with a fresh session. Used by the serial
    /// monitor and by any ISO 7816 work the screen does not model yet.
    public func transmit(_ apdu: Data, inSlot slotName: String) async throws -> Data {
        #if canImport(CryptoTokenKit)
        guard let manager = TKSmartCardSlotManager.default, let slot = await manager.getSlot(withName: slotName) else {
            throw NearFieldError.noSuchSlot
        }
        guard slot.state == .validCard, let card = slot.makeSmartCard() else {
            throw NearFieldError.noCard
        }
        try await Self.beginSession(card)
        defer { card.endSession() }
        return try await Self.transmit(card, apdu)
        #else
        throw NearFieldError.noReaderService
        #endif
    }

    public func slotNames() -> [String] {
        #if canImport(CryptoTokenKit)
        return TKSmartCardSlotManager.default?.slotNames ?? []
        #else
        return []
        #endif
    }

    public func card(inSlot slotName: String) async throws -> NearFieldCard {
        #if canImport(CryptoTokenKit)
        guard let manager = TKSmartCardSlotManager.default else {
            throw NearFieldError.noReaderService
        }
        guard let slot = await manager.getSlot(withName: slotName) else {
            throw NearFieldError.noSuchSlot
        }
        guard slot.state == .validCard, let card = slot.makeSmartCard() else {
            throw NearFieldError.noCard
        }
        return try await Self.read(card, atr: slot.atr?.bytes)
        #else
        throw NearFieldError.noReaderService
        #endif
    }

    #if canImport(CryptoTokenKit)
    private static func read(_ card: TKSmartCard, atr answer: Data?) async throws -> NearFieldCard {
        try await beginSession(card)
        defer { card.endSession() }
        let atr = (answer ?? Data()).hexString
        // PC/SC "Get Data" for the ISO 14443 UID. Readers that do not hold a
        // contactless card answer with an error status instead, which is not a
        // failure of the session: the ATR is still useful.
        guard let response = try? await transmit(card, Data([0xFF, 0xCA, 0x00, 0x00, 0x00])),
              response.count > 2 else {
            return NearFieldCard(atr: atr)
        }
        return NearFieldCard(atr: atr, uid: Self.uid(from: response))
    }

    /// UID from a PC/SC "Get Data" answer: the bytes before the two status
    /// bytes, and only when the status is success (90 00).
    public static func uid(from response: Data) -> String? {
        guard response.count > 2, response.suffix(2) == Data([0x90, 0x00]) else { return nil }
        let body = response.dropLast(2)
        return body.isEmpty ? nil : Data(body).hexString
    }

    private static func beginSession(_ card: TKSmartCard) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            card.beginSession { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? NearFieldError.cardRefused)
                }
            }
        }
    }

    private static func transmit(_ card: TKSmartCard, _ request: Data) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            card.transmit(request) { response, error in
                if let response {
                    continuation.resume(returning: response)
                } else {
                    continuation.resume(throwing: error ?? NearFieldError.cardRefused)
                }
            }
        }
    }
    #endif
}

/// Finds readers without pretending. Smart-card slots come from the system,
/// the Proxmark client from the usual install paths, and the two USB serial
/// boards from their device names.
public enum NearFieldDiscovery {
    /// USB serial nodes for the boards macRF knows how to name.
    public static func serialReaders(in ports: [String]) -> [NearFieldReader] {
        var found: [NearFieldReader] = []
        for port in ports {
            let name = (port as NSString).lastPathComponent.lowercased()
            if name.hasPrefix("cu.usbmodemflip") || name.contains("flipper") {
                found.append(NearFieldReader(kind: .flipper, name: "Flipper Zero", path: port))
            } else if name.contains("chameleon") {
                found.append(NearFieldReader(kind: .chameleon, name: "Chameleon Ultra", path: port))
            }
        }
        return found
    }

    /// Serial nodes in the system device folder, as absolute paths.
    public static func serialPorts(in directory: String = "/dev") -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return names
            .filter { $0.hasPrefix("cu.") || $0.hasPrefix("tty.") }
            .map { "\(directory)/\($0)" }
            .sorted()
    }

    /// Proxmark3 client binaries, most specific path first.
    public static func proxmarkClients(at paths: [String]) -> [NearFieldReader] {
        paths
            .filter { FileManager.default.isExecutableFile(atPath: $0) }
            .map { NearFieldReader(kind: .proxmark, name: "Proxmark3 client", path: $0) }
    }

    /// The usual places a Homebrew or source install puts the client.
    public static let proxmarkPaths = [
        "/opt/homebrew/bin/proxmark3",
        "/usr/local/bin/proxmark3",
        "/opt/homebrew/bin/pm3",
        "/usr/local/bin/pm3"
    ]

    /// Every reader found, smart-card slots first because they are the ones
    /// this build can read a card from.
    public static func readers(smartCard: NearFieldCardSource = SmartCardSource(),
                               ports: [String] = serialPorts(),
                               proxmarkPaths: [String] = proxmarkPaths) -> [NearFieldReader] {
        var found: [NearFieldReader] = []
        let slots = smartCard.slotNames()
        if !slots.isEmpty {
            for slot in slots {
                found.append(NearFieldReader(kind: .smartCard, name: slot, path: nil))
            }
        }
        found.append(contentsOf: serialReaders(in: ports))
        found.append(contentsOf: proxmarkClients(at: proxmarkPaths))
        return found
    }
}

extension Data {
    /// Uppercase hex, the form smart-card tools print.
    var hexString: String {
        map { String(format: "%02X", $0) }.joined()
    }
}
