import Foundation

/// A tag family macRF can name. The list is deliberately short: it covers what
/// the four reader transports can actually report, not every chip on the market.
public enum NearFieldChip: String, Codable, CaseIterable, Sendable {
    case mifareClassic1K
    case mifareClassic4K
    case mifareClassicMini
    case mifareUltralight
    case mifareUltralightC
    case ntag213
    case ntag215
    case ntag216
    case ntag21x
    case iso14443A
    case iso14443B
    case iso15693
    case iso18092
    case unknown

    public var displayName: String {
        switch self {
        case .mifareClassic1K: return "MIFARE Classic 1K"
        case .mifareClassic4K: return "MIFARE Classic 4K"
        case .mifareClassicMini: return "MIFARE Classic Mini"
        case .mifareUltralight: return "MIFARE Ultralight"
        case .mifareUltralightC: return "MIFARE Ultralight C"
        case .ntag213: return "NTAG213"
        case .ntag215: return "NTAG215"
        case .ntag216: return "NTAG216"
        case .ntag21x: return "NTAG21x"
        case .iso14443A: return "ISO 14443-A"
        case .iso14443B: return "ISO 14443-B"
        case .iso15693: return "ISO 15693 (vicinity)"
        case .iso18092: return "ISO 18092 (NFC peer)"
        case .unknown: return "Unidentified tag"
        }
    }

    /// Where the family sits, for the card database grouping.
    public var standard: String {
        switch self {
        case .iso15693: return "ISO 15693"
        case .iso14443B: return "ISO 14443-B"
        case .iso18092: return "ISO 18092"
        default: return "ISO 14443-A"
        }
    }

    /// True for the 13.56 MHz memory tags macRF can try to read page by page.
    public var isMemoryTag: Bool {
        switch self {
        case .mifareUltralight, .mifareUltralightC, .ntag213, .ntag215, .ntag216, .ntag21x:
            return true
        default:
            return false
        }
    }
}

/// What a reader-and-transport pair can do. The RFID screen shows this exact
/// set on each row, so a row can never advertise a button that would fail.
public struct ReaderCapability: Sendable, Equatable {
    public var identify: Bool
    public var memoryDump: Bool
    public var keyCheck: Bool
    public var magicCheck: Bool
    public var raw: Bool
    /// One short line for the row, in plain words.
    public var note: String

    public init(identify: Bool = false,
                memoryDump: Bool = false,
                keyCheck: Bool = false,
                magicCheck: Bool = false,
                raw: Bool = false,
                note: String) {
        self.identify = identify
        self.memoryDump = memoryDump
        self.keyCheck = keyCheck
        self.magicCheck = magicCheck
        self.raw = raw
        self.note = note
    }
}

/// One card answer, in the shape every transport produces.
public struct NearFieldTag: Sendable, Equatable, Codable {
    public var uid: String
    public var chip: NearFieldChip
    public var atr: String?
    public var atqa: String?
    public var sak: UInt8?
    public var reader: String
    public var transport: String
    public var identifiedAt: Date
    /// Memory image when the transport could read it. Nil means "not read".
    public var memory: Data?

    public init(uid: String,
                chip: NearFieldChip,
                atr: String? = nil,
                atqa: String? = nil,
                sak: UInt8? = nil,
                reader: String,
                transport: String,
                identifiedAt: Date = Date(),
                memory: Data? = nil) {
        self.uid = uid
        self.chip = chip
        self.atr = atr
        self.atqa = atqa
        self.sak = sak
        self.reader = reader
        self.transport = transport
        self.identifiedAt = identifiedAt
        self.memory = memory
    }

    /// UID with spaces every byte, the form readers print.
    public var spacedUID: String {
        stride(from: 0, to: uid.count, by: 2).map { index -> String in
            let start = uid.index(uid.startIndex, offsetBy: index)
            let end = uid.index(start, offsetBy: min(2, uid.count - index))
            return String(uid[start..<end])
        }.joined(separator: " ")
    }
}

/// A card operation the screen can start on a reader.
public enum NearFieldAction: String, CaseIterable, Sendable, Identifiable {
    case identify
    case dump
    case keys
    case magic

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .identify: return "Identify tag"
        case .dump: return "Read memory"
        case .keys: return "Check default keys"
        case .magic: return "Check magic card"
        }
    }
}

public enum NearFieldTransportError: Error, Equatable, LocalizedError {
    /// The reader cannot do this operation over this connection. The message
    /// says what to use instead.
    case unsupported(String)
    /// The reader did not answer inside the time budget.
    case timeout(TimeInterval)
    /// The bytes did not match the reader's protocol.
    case protocolError(String)
    /// The reader answered with an error of its own.
    case deviceError(String)
    case noTag
    case noReader
    case linkClosed

    public var errorDescription: String? {
        switch self {
        case .unsupported(let detail): return detail
        case .timeout(let seconds): return "The reader did not answer within \(String(format: "%.1f", seconds)) s."
        case .protocolError(let detail): return "Unexpected answer from the reader: \(detail)"
        case .deviceError(let detail): return "The reader reported: \(detail)"
        case .noTag: return "No tag is on the reader."
        case .noReader: return "The reader is not connected."
        case .linkClosed: return "The reader closed the connection."
        }
    }
}

/// The one interface the RFID screen uses. Every reader family implements it,
/// so a card operation looks the same whether the tag was read by a USB
/// smart-card reader, a Proxmark3, a Chameleon Ultra or a Flipper Zero.
public protocol NearFieldTransport: Sendable {
    var kind: NearFieldReaderKind { get }
    var displayName: String { get }
    /// The raw serial node or client path, for the row detail.
    var connection: String { get }
    var capability: ReaderCapability { get }

    func identify() async throws -> NearFieldTag
    func readMemory() async throws -> NearFieldTag
    func checkDefaultKeys() async throws -> [KeyCheckOutcome]
    func checkMagic() async throws -> MagicCheck
    /// Send bytes the transport does not model and return what came back.
    func sendRaw(_ bytes: [UInt8]) async throws -> [UInt8]
}

public extension NearFieldTransport {
    func readMemory() async throws -> NearFieldTag {
        throw NearFieldTransportError.unsupported("\(displayName) cannot dump tag memory over this connection.")
    }

    func checkDefaultKeys() async throws -> [KeyCheckOutcome] {
        throw NearFieldTransportError.unsupported("\(displayName) cannot test MIFARE keys over this connection.")
    }

    func checkMagic() async throws -> MagicCheck {
        throw NearFieldTransportError.unsupported("\(displayName) cannot test for magic cards over this connection.")
    }

    func sendRaw(_ bytes: [UInt8]) async throws -> [UInt8] {
        throw NearFieldTransportError.unsupported("\(displayName) has no raw channel in this build.")
    }
}

// MARK: - Byte links

/// A two-way byte pipe: a USB serial node in the app, a scripted stand-in in
/// tests. Transports only ever see this, so their framing is testable.
public protocol ByteLink: Sendable {
    /// Write all bytes, or throw.
    func write(_ bytes: [UInt8]) async throws
    /// Return whatever arrived within the timeout. Empty means silence, not an
    /// error, so callers can decide whether a partial frame is a timeout.
    func read(timeout: TimeInterval) async throws -> [UInt8]
    func close()
}

/// A real serial node: raw 8N1, no echo, no line editing. Used by the Chameleon
/// Ultra and Flipper Zero transports.
public final class SerialByteLink: ByteLink, @unchecked Sendable {
    private var descriptor: Int32 = -1
    private let lock = NSLock()

    public init(path: String, baud: speed_t = 115200) throws {
        let fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { throw NearFieldTransportError.noReader }
        var options = termios()
        guard tcgetattr(fd, &options) == 0 else {
            Darwin.close(fd)
            throw NearFieldTransportError.noReader
        }
        cfmakeraw(&options)
        cfsetispeed(&options, baud)
        cfsetospeed(&options, baud)
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)
        options.c_cc.16 = 0  // VMIN
        options.c_cc.17 = 0  // VTIME: non-blocking reads, the caller polls
        guard tcsetattr(fd, TCSANOW, &options) == 0 else {
            Darwin.close(fd)
            throw NearFieldTransportError.noReader
        }
        tcflush(fd, TCIOFLUSH)
        descriptor = fd
    }

    public func write(_ bytes: [UInt8]) async throws {
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else { throw NearFieldTransportError.linkClosed }
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { raw -> Int in
                Darwin.write(descriptor, raw.baseAddress!.advanced(by: offset), bytes.count - offset)
            }
            if written < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    usleep(2_000)
                    continue
                }
                throw NearFieldTransportError.linkClosed
            }
            offset += written
        }
    }

    public func read(timeout: TimeInterval) async throws -> [UInt8] {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 1024)
        while Date() < deadline {
            lock.lock()
            guard descriptor >= 0 else {
                lock.unlock()
                throw NearFieldTransportError.linkClosed
            }
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            lock.unlock()
            if count > 0 {
                return Array(buffer[0..<count])
            }
            if count < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
                throw NearFieldTransportError.linkClosed
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return []
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if descriptor >= 0 {
            Darwin.close(descriptor)
            descriptor = -1
        }
    }

    deinit { close() }
}

// MARK: - External client processes

public struct CommandResult: Sendable, Equatable {
    public var stdout: String
    public var stderr: String
    public var status: Int32

    public init(stdout: String, stderr: String = "", status: Int32 = 0) {
        self.stdout = stdout
        self.stderr = stderr
        self.status = status
    }
}

public protocol CommandRunner: Sendable {
    func run(executable: String,
             arguments: [String],
             timeout: TimeInterval,
             workingDirectory: String?) async throws -> CommandResult
}

/// Runs a client binary directly (never through a shell) and kills it on the
/// deadline, so a wedged client cannot hold the screen.
public struct ProcessRunner: CommandRunner {
    public init() {}

    public func run(executable: String,
                    arguments: [String],
                    timeout: TimeInterval,
                    workingDirectory: String?) async throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let workingDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        }
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err

        do {
            try process.run()
        } catch {
            throw NearFieldTransportError.deviceError(error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            throw NearFieldTransportError.timeout(timeout)
        }
        let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return CommandResult(stdout: stdout, stderr: stderr, status: process.terminationStatus)
    }
}

// MARK: - Shared chip inference

public enum NearFieldChipID {
    /// ISO 14443-A family from the SELECT answer. SAK is the authoritative byte
    /// for the MIFARE Classic sizes; ATQA separates Ultralight-class tags from
    /// a bare 14443-A card. An NTAG needs the GET_VERSION answer, which only
    /// some transports can ask for, so it falls back to `ntag21x`.
    public static func from(sak: UInt8, atqa: UInt16) -> NearFieldChip {
        switch sak {
        case 0x08: return .mifareClassic1K
        case 0x18: return .mifareClassic4K
        case 0x09: return .mifareClassicMini
        case 0x00:
            switch atqa {
            case 0x0044: return .ntag21x
            case 0x0004: return .mifareUltralight
            default: return .iso14443A
            }
        case 0x20: return .iso14443A   // ISO 14443-4 card (DESFire, Java Card…)
        default:
            return sak & 0x20 != 0 ? .iso14443A : .unknown
        }
    }

    /// NTAG products answer GET_VERSION (0x60) with eight bytes. Byte 0 is
    /// fixed 0, byte 6 is the storage size: 0F = 213, 11 = 215, 13 = 216.
    public static func fromVersion(_ version: Data) -> NearFieldChip? {
        guard version.count >= 8, version[0] == 0x00 else { return nil }
        switch version[6] {
        case 0x0F: return .ntag213
        case 0x11: return .ntag215
        case 0x13: return .ntag216
        case let size where size < 0x0F: return .mifareUltralight
        default: return .ntag21x
        }
    }

    /// The smart-card path has no SELECT answer, only the ATR. UID length is
    /// the reliable clue: 4, 7 and 10 bytes are ISO 14443-A, 8 bytes is the
    /// ISO 15693 vicinity UID.
    public static func fromATR(_ atr: String, uid: String) -> NearFieldChip {
        let bytes = uid.count / 2
        if bytes == 8 { return .iso15693 }
        if bytes == 4 || bytes == 7 || bytes == 10 { return .iso14443A }
        return .unknown
    }

    /// A text label from a reader's own words, matched loosely on purpose.
    public static func fromDescription(_ text: String) -> NearFieldChip {
        let lower = text.lowercased()
        if lower.contains("ultralight c") { return .mifareUltralightC }
        if lower.contains("ultralight") { return .mifareUltralight }
        if lower.contains("ntag213") { return .ntag213 }
        if lower.contains("ntag215") { return .ntag215 }
        if lower.contains("ntag216") { return .ntag216 }
        if lower.contains("ntag") { return .ntag21x }
        if lower.contains("classic 4k") || lower.contains("classic4k") { return .mifareClassic4K }
        if lower.contains("classic 1k") || lower.contains("classic1k") { return .mifareClassic1K }
        if lower.contains("classic mini") { return .mifareClassicMini }
        if lower.contains("classic") { return .mifareClassic1K }
        if lower.contains("15693") || lower.contains("vicinity") || lower.contains("iclass") { return .iso15693 }
        if lower.contains("14443-b") || lower.contains("14443b") { return .iso14443B }
        if lower.contains("14443") { return .iso14443A }
        if lower.contains("felica") || lower.contains("18092") { return .iso18092 }
        return .unknown
    }
}

// MARK: - Toolbox values

public extension Array where Element == UInt8 {
    /// Uppercase hex, the form the serial monitor prints.
    var hexString: String { map { String(format: "%02X", $0) }.joined() }
}

public struct KeyCheckOutcome: Sendable, Equatable, Codable, Identifiable {
    public var id: String { "\(key):\(block)" }
    public var key: String
    public var block: Int
    public var worked: Bool

    public init(key: String, block: Int, worked: Bool) {
        self.key = key
        self.block = block
        self.worked = worked
    }
}

public struct MagicCheck: Sendable, Equatable, Codable {
    /// Gen1a cards answer `40` with `0A`, the "magic wake-up".
    public var gen1a: Bool
    /// Gen1b and Gen2 are reported by the Proxmark client when it can tell.
    public var gen1b: Bool
    public var gen2: Bool
    public var detail: String

    public init(gen1a: Bool = false, gen1b: Bool = false, gen2: Bool = false, detail: String) {
        self.gen1a = gen1a
        self.gen1b = gen1b
        self.gen2 = gen2
        self.detail = detail
    }

    public var isMagic: Bool { gen1a || gen1b || gen2 }

    public var summary: String {
        if !isMagic { return "Not a magic card." }
        let kinds = [gen1a ? "Gen1a" : nil, gen1b ? "Gen1b" : nil, gen2 ? "Gen2" : nil]
            .compactMap { $0 }
        return "Magic card: " + kinds.joined(separator: ", ")
    }
}
