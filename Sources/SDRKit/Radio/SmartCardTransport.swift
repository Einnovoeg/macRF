import Foundation

/// A USB CCID smart-card / NFC reader, reached through the system smart-card
/// service (PC/SC under CryptoTokenKit).
public struct SmartCardTransport: NearFieldTransport {
    public let kind: NearFieldReaderKind = .smartCard
    public let displayName: String
    public let connection: String
    private let slot: String
    private let source: NearFieldCardSource

    public init(slot: String, source: NearFieldCardSource) {
        self.slot = slot
        self.source = source
        self.displayName = slot
        self.connection = "PC/SC slot"
    }

    public var capability: ReaderCapability {
        ReaderCapability(identify: true,
                         raw: source is APDUChannel,
                         note: "Reads the card answer and UID over PC/SC. Memory dumps need a Proxmark-class reader.")
    }

    public func identify() async throws -> NearFieldTag {
        let card = try await source.card(inSlot: slot)
        guard let uid = card.uid, !uid.isEmpty else {
            // A card with an ATR but no UID is still a card; report it rather
            // than call the reader broken.
            throw NearFieldTransportError.unsupported(
                "The reader answered (ATR \(card.atr)) but returned no UID. Some contact-only cards do not have one.")
        }
        return NearFieldTag(uid: uid,
                            chip: NearFieldChipID.fromATR(card.atr, uid: uid),
                            atr: card.atr,
                            reader: displayName,
                            transport: connection)
    }

    /// Raw APDU exchange, for the serial monitor and for ISO 7816 work the
    /// screen does not model. The bytes are sent as one APDU; the card's answer
    /// comes back unchanged.
    public func sendRaw(_ bytes: [UInt8]) async throws -> [UInt8] {
        guard let channel = source as? APDUChannel else {
            throw NearFieldTransportError.unsupported("This reader has no APDU channel.")
        }
        return [UInt8](try await channel.transmit(Data(bytes), inSlot: slot))
    }
}

/// A smart-card source that can also exchange raw APDUs.
public protocol APDUChannel: Sendable {
    func transmit(_ apdu: Data, inSlot slot: String) async throws -> Data
}

/// What each reader kind offers, without opening a port. The screen calls this
/// while it draws a row, so it must stay free of side effects.
public enum NearFieldCapabilities {
    public static func of(_ reader: NearFieldReader,
                          smartCards: NearFieldCardSource = SmartCardSource()) -> ReaderCapability {
        switch reader.kind {
        case .smartCard:
            return SmartCardTransport(slot: reader.name, source: smartCards).capability
        case .chameleon:
            return ReaderCapability(identify: true, raw: true,
                                    note: "ISO 14443-A identify over the documented serial frames; no block reading in this build.")
        case .flipper:
            return ReaderCapability(identify: true, raw: true,
                                    note: "CLI path: tries `nfc detect`, then `rfid read`. Firmware decides which answers.")
        case .proxmark:
            return ReaderCapability(identify: true, memoryDump: true, keyCheck: true, magicCheck: true,
                                    note: "Runs the installed client: 14a/15 identify, block dump, default-key check and magic-card check.")
        }
    }
}

/// Builds a transport for a reader the discovery step found. Returns nil when
/// the reader's port cannot be opened, so the row can say why instead of
/// offering a button that will fail.
public enum NearFieldTransportFactory {
    public typealias LinkFactory = @Sendable (String) throws -> ByteLink

    public static func make(_ reader: NearFieldReader,
                            smartCards: NearFieldCardSource = SmartCardSource(),
                            runner: CommandRunner = ProcessRunner(),
                            linkFactory: LinkFactory = { try SerialByteLink(path: $0) }) -> NearFieldTransport? {
        switch reader.kind {
        case .smartCard:
            return SmartCardTransport(slot: reader.name, source: smartCards)
        case .chameleon:
            guard let path = reader.path, let link = try? linkFactory(path) else { return nil }
            return ChameleonTransport(link: link, connection: path)
        case .flipper:
            guard let path = reader.path, let link = try? linkFactory(path) else { return nil }
            return FlipperTransport(link: link, connection: path)
        case .proxmark:
            guard let path = reader.path else { return nil }
            return ProxmarkTransport(executable: path, runner: runner)
        }
    }
}
