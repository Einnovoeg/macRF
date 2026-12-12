import Foundation

/// Proxmark3 through the client binary.
///
/// Every operation is one `proxmark3 -c "<command>"` run with a deadline, so a
/// wedged client cannot freeze the RFID screen. The parsers read the client's
/// text output, which is stable across the Iceman fork's recent releases; when
/// the client's words change the error quotes its first line instead of
/// inventing a tag.
public struct ProxmarkTransport: NearFieldTransport {
    public let kind: NearFieldReaderKind = .proxmark
    public let displayName: String
    public let connection: String
    private let runner: CommandRunner
    private let executable: String
    /// Serial port to hand the client, when the transport knows it.
    private let port: String?
    private let timeout: TimeInterval

    public init(executable: String,
                port: String? = nil,
                name: String = "Proxmark3",
                runner: CommandRunner = ProcessRunner(),
                timeout: TimeInterval = 12) {
        self.executable = executable
        self.port = port
        self.displayName = name
        self.connection = executable
        self.runner = runner
        self.timeout = timeout
    }

    public var capability: ReaderCapability {
        ReaderCapability(identify: true,
                         memoryDump: true,
                         keyCheck: true,
                         magicCheck: true,
                         note: "Runs the installed client: 14a/15 identify, block dump, default-key check and magic-card check.")
    }

    public func identify() async throws -> NearFieldTag {
        let isoA = try await command("hf 14a info")
        if let tag = ProxmarkOutput.tag(isoA, reader: displayName, connection: connection) {
            return tag
        }
        let isoV = try? await command("hf 15 info")
        if let text = isoV, let tag = ProxmarkOutput.tag(text, reader: displayName, connection: connection) {
            return tag
        }
        if ProxmarkOutput.reportsNoTag(isoA) {
            throw NearFieldTransportError.noTag
        }
        throw NearFieldTransportError.protocolError(firstLine(isoA))
    }

    /// Reads blocks 0…63 with the client's block reader. Blocks that need a key
    /// stay empty, so a dump of a locked Classic card still shows what was
    /// readable and says how many blocks came back.
    public func readMemory() async throws -> NearFieldTag {
        var base = try await identify()
        let readable = try? await command("hf mf rdbl -b 0")
        guard let first = ProxmarkOutput.hexBlock(readable ?? "") else {
            throw NearFieldTransportError.unsupported("The Proxmark client returned no block data. Start with `hf 14a info` in the client to check the tag.")
        }
        var memory = first
        for block in 1..<64 {
            guard let text = try? await command("hf mf rdbl -b \(block)"),
                  let bytes = ProxmarkOutput.hexBlock(text),
                  bytes.count == 16 else { continue }
            memory.append(bytes)
        }
        base.memory = memory
        return base
    }

    /// Asks the client to authenticate sector 0 with each default key. A key
    /// that works is reported as such; a failure is not an error of the reader.
    public func checkDefaultKeys() async throws -> [KeyCheckOutcome] {
        var outcomes: [KeyCheckOutcome] = []
        for key in DefaultMifareKeys.keys {
            let text = (try? await command("hf mf rdbl -b 0 -k \(key)")) ?? ""
            let worked = ProxmarkOutput.blockReadSucceeded(text)
            outcomes.append(KeyCheckOutcome(key: key, block: 0, worked: worked))
            if worked { break }   // one working key answers the question
        }
        guard !outcomes.isEmpty else { throw NearFieldTransportError.deviceError("no key attempt ran") }
        return outcomes
    }

    public func checkMagic() async throws -> MagicCheck {
        let text = try await command("hf mf info")
        return ProxmarkOutput.magic(text)
    }

    private func command(_ command: String) async throws -> String {
        var arguments = ["-c", command]
        if let port { arguments.insert(port, at: 0) }
        let result = try await runner.run(executable: executable,
                                          arguments: arguments,
                                          timeout: timeout,
                                          workingDirectory: nil)
        guard result.status == 0 else {
            throw NearFieldTransportError.deviceError(firstLine(result.stderr.isEmpty ? result.stdout : result.stderr))
        }
        return result.stdout + "\n" + result.stderr
    }

    private func firstLine(_ text: String) -> String {
        let line = text.split(separator: "\n").first.map(String.init) ?? "no output"
        return String(line.prefix(140))
    }
}

public enum ProxmarkOutput {
    /// UID plus the name the client printed. `hf 14a info` prints a UID line
    /// and a "MIFARE Classic 1K" style line; `hf 15 info` prints the 8-byte
    /// vicinity UID and a "ICODE SLIX" style line.
    public static func tag(_ text: String, reader: String, connection: String) -> NearFieldTag? {
        guard let uid = uid(in: text) else { return nil }
        return NearFieldTag(uid: uid,
                            chip: NearFieldChipID.fromDescription(text),
                            reader: reader,
                            transport: connection)
    }

    public static func uid(in text: String) -> String? {
        for line in text.split(separator: "\n") {
            let upper = line.uppercased()
            guard let range = upper.range(of: "UID:") ?? upper.range(of: "UID :") else { continue }
            let hex = upper[range.upperBound...].prefix { $0.isHexDigit || $0 == " " }
                .filter { $0.isHexDigit }
            if [8, 14, 16, 20].contains(hex.count) { return String(hex) }
        }
        return nil
    }

    /// The Proxmark client prints block data as 16 hex bytes per line, often
    /// after the block number. Takes the first 16-byte run on any line.
    public static func hexBlock(_ text: String) -> Data? {
        for line in text.split(separator: "\n") {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "|" || $0 == "\t" })
            let bytes = tokens.compactMap { token -> UInt8? in
                guard token.count == 2 else { return nil }
                return UInt8(token, radix: 16)
            }
            if bytes.count >= 16 { return Data(bytes.prefix(16)) }
        }
        return nil
    }

    public static func blockReadSucceeded(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("auth") && lower.contains("fail") { return false }
        if lower.contains("wrong key") || lower.contains("cannot read") { return false }
        return lower.contains("isOk") || lower.contains("data:") || hexBlock(text) != nil
            || lower.contains("success")
    }

    /// The client's magic-card line. Newer clients print
    /// "Magic capabilities: Gen 1a / Gen 1b / Gen 2"; older ones print
    /// "Magic card: YES".
    public static func magic(_ text: String) -> MagicCheck {
        let lower = text.lowercased()
        let gen1a = lower.contains("gen 1a") || lower.contains("gen1a")
        let gen1b = lower.contains("gen 1b") || lower.contains("gen1b")
        let gen2 = lower.contains("gen 2") || lower.contains("gen2")
        if gen1a || gen1b || gen2 {
            return MagicCheck(gen1a: gen1a, gen1b: gen1b, gen2: gen2,
                              detail: "Proxmark3 reported magic capabilities.")
        }
        if lower.contains("magic card") && (lower.contains("yes") || lower.contains("true")) {
            return MagicCheck(gen1a: true, detail: "The client called this a magic card.")
        }
        return MagicCheck(detail: "The client reported no magic capability for this tag.")
    }

    public static func reportsNoTag(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("no tag found") || lower.contains("no known tag")
            || lower.contains("tag not found") || lower.contains("iso14443a card select failed")
    }
}

/// Well-known MIFARE Classic keys. These are published defaults, not a
/// cracking list: they show a blank or badly provisioned card.
public enum DefaultMifareKeys {
    public static let keys = [
        "FFFFFFFFFFFF",
        "000000000000",
        "A0A1A2A3A4A5",
        "D3F7D3F7D3F7",
        "4D3A99C351DD",
        "1A982C7E459A",
        "AABBCCDDEEFF",
        "714C5C886E97",
        "587EE5F9350F",
        "B0B1B2B3B4B5",
        "5C8FF9990DA2",
        "D01AFEEB890A",
        "75CCB59C9BED"
    ]
}
