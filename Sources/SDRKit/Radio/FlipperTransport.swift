import Foundation

/// Flipper Zero over its USB serial CLI.
///
/// The CLI surface differs between firmware releases, so the transport sends a
/// small, ordered list of tag commands and parses whatever text comes back. The
/// row in the app states that this is a best-effort CLI path; anything the
/// parser does not understand is shown as a protocol error with the first line
/// of the answer, never as a card.
public struct FlipperTransport: NearFieldTransport {
    public let kind: NearFieldReaderKind = .flipper
    public let displayName: String
    public let connection: String
    private let link: ByteLink
    private let timeout: TimeInterval

    /// Commands tried in order. `nfc detect` exists on firmware with the NFC
    /// CLI app; `rfid read` covers the 125 kHz path on older builds.
    public static let commands = ["nfc detect", "rfid read"]

    public init(path: String, name: String = "Flipper Zero", timeout: TimeInterval = 3.0) throws {
        self.link = try SerialByteLink(path: path)
        self.displayName = name
        self.connection = path
        self.timeout = timeout
    }

    /// For tests: a scripted link plays the device.
    public init(link: ByteLink, connection: String, name: String = "Flipper Zero (simulated)", timeout: TimeInterval = 3.0) {
        self.link = link
        self.displayName = name
        self.connection = connection
        self.timeout = timeout
    }

    public var capability: ReaderCapability {
        ReaderCapability(identify: true,
                         raw: true,
                         note: "CLI path: tries `nfc detect`, then `rfid read`. Firmware decides which answers.")
    }

    public func identify() async throws -> NearFieldTag {
        var lastAnswer = ""
        for command in Self.commands {
            let answer = try await ask(command)
            lastAnswer = answer
            if let tag = FlipperOutput.parse(answer, reader: displayName, connection: connection) {
                return tag
            }
        }
        if FlipperOutput.reportsNoTag(lastAnswer) {
            throw NearFieldTransportError.noTag
        }
        let firstLine = lastAnswer.split(separator: "\n").first.map(String.init) ?? "empty answer"
        throw NearFieldTransportError.protocolError("Flipper said: \(firstLine.prefix(120))")
    }

    public func sendRaw(_ bytes: [UInt8]) async throws -> [UInt8] {
        try await link.write(bytes)
        return try await link.read(timeout: timeout)
    }

    /// Sends one CLI line and collects the answer until the shell prompt, the
    /// timeout, or a blank line after content.
    private func ask(_ command: String) async throws -> String {
        try await link.write(Array((command + "\r\n").utf8))
        var text = ""
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let chunk = try await link.read(timeout: 0.15)
            if chunk.isEmpty { continue }
            text += String(decoding: chunk, as: UTF8.self)
            if text.contains(">: ") || text.contains(">:") { break }
        }
        if text.isEmpty { throw NearFieldTransportError.timeout(timeout) }
        return text
    }
}

public enum FlipperOutput {
    /// Pulls a UID and a chip name out of the CLI text.
    ///
    /// UID forms seen in the CLI: "UID: 04 A2 24 8A", "UID:04A2248A",
    /// "  UID 04 A2 24 8A". The chip name is matched against the words Flipper
    /// prints ("Mifare Classic", "NTAG215", "ISO15693"). No UID means no tag.
    public static func parse(_ text: String, reader: String, connection: String) -> NearFieldTag? {
        guard let uid = uid(in: text) else { return nil }
        let chip = NearFieldChipID.fromDescription(text)
        return NearFieldTag(uid: uid,
                            chip: chip,
                            reader: reader,
                            transport: connection)
    }

    public static func uid(in text: String) -> String? {
        for line in text.split(separator: "\n") {
            let upper = line.uppercased()
            guard let range = upper.range(of: "UID") else { continue }
            let after = upper[range.upperBound...]
            let cleaned = after
                .drop { $0 == ":" || $0 == " " || $0 == "=" || $0 == "\t" }
                .prefix { $0.isHexDigit || $0 == " " || $0 == "-" }
            let hex = cleaned.filter { $0.isHexDigit }
            let count = hex.count
            if [8, 14, 16, 20].contains(count) {
                return String(hex)
            }
        }
        return nil
    }

    /// The CLI's own words for "the field is empty".
    public static func reportsNoTag(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("no tag") || lower.contains("not found") || lower.contains("nothing found")
    }
}
