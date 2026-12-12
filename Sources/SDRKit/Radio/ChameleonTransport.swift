import Foundation

/// Chameleon Ultra over its USB CDC serial port.
///
/// Frames follow the firmware protocol documented upstream
/// (RfidResearchGroup/ChameleonUltra, wiki "protocol"): SOF 0x11, its LRC 0xEF,
/// command and status and length as big-endian 16-bit values, a header LRC,
/// then the payload and a payload LRC. Both LRCs are additive: the bytes
/// covered by an LRC sum to zero with it included.
///
/// This build implements the documented identify path (HF14A_SCAN, 2000). The
/// other commands in the protocol (MIFARE block reads, key checks) need a slot
/// and key setup whose payload differs between firmware versions, so the
/// transport reports those as unsupported instead of guessing.
public struct ChameleonTransport: NearFieldTransport {
    public let kind: NearFieldReaderKind = .chameleon
    public let displayName: String
    public let connection: String
    private let link: ByteLink
    private let timeout: TimeInterval

    public init(path: String, name: String = "Chameleon Ultra", timeout: TimeInterval = 2.0) throws {
        self.link = try SerialByteLink(path: path)
        self.displayName = name
        self.connection = path
        self.timeout = timeout
    }

    /// For tests: a scripted link plays the device.
    public init(link: ByteLink, connection: String, name: String = "Chameleon Ultra (simulated)", timeout: TimeInterval = 2.0) {
        self.link = link
        self.displayName = name
        self.connection = connection
        self.timeout = timeout
    }

    public var capability: ReaderCapability {
        ReaderCapability(identify: true,
                         raw: true,
                         note: "ISO 14443-A identify and UID over the documented serial frames; no block reading in this build.")
    }

    public static let commandScan: UInt16 = 2000
    public static let commandVersion: UInt16 = 1000
    public static let commandRaw: UInt16 = 2010

    public func identify() async throws -> NearFieldTag {
        let response = try await exchange(command: Self.commandScan)
        guard response.status == 0 else {
            throw NearFieldTransportError.deviceError("scan status 0x\(String(format: "%04X", response.status))")
        }
        guard let tag = Self.parseScan(response.data, reader: displayName, atrPath: connection) else {
            throw NearFieldTransportError.protocolError("scan payload was \(response.data.count) bytes, too short for a tag")
        }
        return tag
    }

    public func sendRaw(_ bytes: [UInt8]) async throws -> [UInt8] {
        let response = try await exchange(command: Self.commandRaw, data: bytes)
        return response.data
    }

    /// Reads the firmware version, which also proves the link is alive before a
    /// scan. A device that does not answer is reported as a timeout, not as
    /// "no tag".
    public func firmwareVersion() async throws -> (major: UInt8, minor: UInt8) {
        let response = try await exchange(command: Self.commandVersion)
        guard response.status == 0, response.data.count >= 2 else {
            throw NearFieldTransportError.deviceError("version status 0x\(String(format: "%04X", response.status))")
        }
        return (response.data[0], response.data[1])
    }

    // MARK: Wire

    private struct Response {
        var command: UInt16
        var status: UInt16
        var data: [UInt8]
    }

    /// Sends one frame and waits for the matching answer, discarding anything
    /// else that arrives (a boot banner, a late answer to an earlier command).
    private func exchange(command: UInt16, data: [UInt8] = []) async throws -> Response {
        try await link.write(ChameleonProtocol.frame(command: command, data: data))
        var buffer: [UInt8] = []
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            buffer.append(contentsOf: try await link.read(timeout: 0.1))
            while let parsed = ChameleonProtocol.parse(buffer) {
                buffer.removeFirst(parsed.consumed)
                if parsed.command == command {
                    return Response(command: parsed.command, status: parsed.status, data: parsed.data)
                }
            }
            if buffer.count > 4096 {
                throw NearFieldTransportError.protocolError("the reader sent no valid frame inside 4096 bytes")
            }
        }
        if buffer.isEmpty {
            throw NearFieldTransportError.timeout(timeout)
        }
        throw NearFieldTransportError.protocolError("no complete frame in \(buffer.count) bytes")
    }

    /// Scan answer: uid_len(1), uid, atqa(2), sak(1), ats_len(1), ats.
    public static func parseScan(_ data: [UInt8], reader: String, atrPath: String) -> NearFieldTag? {
        guard data.count >= 5 else { return nil }
        let uidLength = Int(data[0])
        guard uidLength > 0, uidLength <= 10, data.count >= 1 + uidLength + 3 + 1 else { return nil }
        let uid = data[1..<(1 + uidLength)].map { String(format: "%02X", $0) }.joined()
        var offset = 1 + uidLength
        let atqa = UInt16(data[offset]) << 8 | UInt16(data[offset + 1])
        offset += 2
        let sak = data[offset]
        offset += 1
        let atsLength = Int(data[offset])
        let ats = atsLength > 0 && data.count >= offset + 1 + atsLength
            ? data[(offset + 1)..<(offset + 1 + atsLength)].map { String(format: "%02X", $0) }.joined()
            : nil
        return NearFieldTag(uid: uid,
                            chip: NearFieldChipID.from(sak: sak, atqa: atqa),
                            atr: ats,
                            atqa: String(format: "%04X", atqa),
                            sak: sak,
                            reader: reader,
                            transport: atrPath)
    }
}

/// The Chameleon Ultra frame format, kept separate so the framing rules can be
/// checked without a device.
public enum ChameleonProtocol {
    public static let sof: UInt8 = 0x11

    /// Additive checksum: the covered bytes plus the LRC are 0 mod 256.
    public static func lrc(_ bytes: [UInt8]) -> UInt8 {
        UInt8((256 - bytes.reduce(0) { ($0 + Int($1)) & 0xFF } % 256) % 256)
    }

    public static func frame(command: UInt16, status: UInt16 = 0, data: [UInt8] = []) -> [UInt8] {
        var bytes: [UInt8] = [sof]
        bytes.append(lrc([sof]))
        bytes.append(UInt8(command >> 8))
        bytes.append(UInt8(command & 0xFF))
        bytes.append(UInt8(status >> 8))
        bytes.append(UInt8(status & 0xFF))
        bytes.append(UInt8(data.count >> 8))
        bytes.append(UInt8(data.count & 0xFF))
        bytes.append(lrc(Array(bytes[2..<8])))
        bytes.append(contentsOf: data)
        bytes.append(lrc(bytes))
        return bytes
    }

    /// Returns the first complete valid frame in `buffer`, or nil when more
    /// bytes are needed or the bytes are not a frame.
    public static func parse(_ buffer: [UInt8]) -> (command: UInt16, status: UInt16, data: [UInt8], consumed: Int)? {
        guard buffer.count >= 10 else { return nil }
        guard buffer[0] == sof, buffer[1] == lrc([sof]) else { return nil }
        guard buffer[8] == lrc(Array(buffer[2..<8])) else { return nil }
        let command = UInt16(buffer[2]) << 8 | UInt16(buffer[3])
        let status = UInt16(buffer[4]) << 8 | UInt16(buffer[5])
        let length = Int(buffer[6]) << 8 | Int(buffer[7])
        let total = 10 + length
        guard length <= 512, buffer.count >= total else { return nil }
        guard buffer[total - 1] == lrc(Array(buffer[0..<(total - 1)])) else { return nil }
        return (command, status, Array(buffer[9..<(9 + length)]), total)
    }
}
