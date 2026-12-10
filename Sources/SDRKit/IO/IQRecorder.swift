import Foundation

public enum RecordingFormat: String, Codable, Sendable {
    case cf32
    case ci16
    case cu8

    public var sigmfDataType: String {
        switch self {
        case .cf32: return "cf32_le"
        case .ci16: return "ci16_le"
        case .cu8: return "cu8"
        }
    }

    public var bytesPerSample: Int {
        switch self {
        case .cf32: return 8
        case .ci16: return 4
        case .cu8: return 2
        }
    }
}

/// Recording metadata using the SigMF field names, with a small macRF
/// extension namespace. Files are playable by SigMF-aware tools.
public struct IQRecordingMeta: Codable, Sendable {
    public var centerFrequency: Double
    public var sampleRate: Double
    public var sampleCount: Int
    public var gainDB: Double
    public var datatype: String
    public var createdAt: Date
    public var format: RecordingFormat
}

/// Writes raw IQ with a SigMF sidecar for later replay and sharing.
public final class IQRecorder {
    public let dataURL: URL
    public let metaURL: URL
    private let handle: FileHandle
    private let format: RecordingFormat
    private let centerFrequency: Double
    private let sampleRate: Double
    private let gainDB: Double
    private var sampleCount = 0
    private var finished = false

    public init(directory: URL,
                name: String,
                centerFrequency: Double,
                sampleRate: Double,
                gain: Double,
                format: RecordingFormat = .cf32) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let base = Self.sanitize(name)
        self.dataURL = directory.appendingPathComponent("\(base).sigmf-data")
        self.metaURL = directory.appendingPathComponent("\(base).sigmf-meta")
        self.format = format
        self.centerFrequency = centerFrequency
        self.sampleRate = sampleRate
        self.gainDB = gain
        guard FileManager.default.createFile(atPath: dataURL.path, contents: nil) else {
            throw SDRDeviceError.ioFailure("Could not create \(dataURL.lastPathComponent)")
        }
        guard let handle = try? FileHandle(forWritingTo: dataURL) else {
            throw SDRDeviceError.ioFailure("Could not open \(dataURL.lastPathComponent) for writing")
        }
        self.handle = handle
    }

    private static func sanitize(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let text = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return text.isEmpty ? "capture" : text
    }

    public func append(_ block: IQBlock) throws {
        guard !finished else { return }
        var data = Data(capacity: block.count * format.bytesPerSample)
        for sample in block {
            switch format {
            case .cf32:
                var i = sample.i, q = sample.q
                withUnsafeBytes(of: &i) { data.append(contentsOf: $0) }
                withUnsafeBytes(of: &q) { data.append(contentsOf: $0) }
            case .ci16:
                var i = Int16(clamping: Int(sample.i * 32767))
                var q = Int16(clamping: Int(sample.q * 32767))
                withUnsafeBytes(of: &i) { data.append(contentsOf: $0) }
                withUnsafeBytes(of: &q) { data.append(contentsOf: $0) }
            case .cu8:
                var i = UInt8(clamping: Int(sample.i * 127 + 127))
                var q = UInt8(clamping: Int(sample.q * 127 + 127))
                withUnsafeBytes(of: &i) { data.append(contentsOf: $0) }
                withUnsafeBytes(of: &q) { data.append(contentsOf: $0) }
            }
        }
        try handle.write(contentsOf: data)
        sampleCount += block.count
    }

    @discardableResult
    public func finish() throws -> URL {
        guard !finished else { return dataURL }
        finished = true
        try handle.close()
        let meta = IQRecordingMeta(centerFrequency: centerFrequency,
                                   sampleRate: sampleRate,
                                   sampleCount: sampleCount,
                                   gainDB: gainDB,
                                   datatype: format.sigmfDataType,
                                   createdAt: Date(),
                                   format: format)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(meta).write(to: metaURL)
        return dataURL
    }

    public static func read(url: URL) throws -> (meta: IQRecordingMeta, samples: IQBlock) {
        let reader = try IQRecordingReader(url: url)
        defer { reader.close() }
        var samples = IQBlock()
        samples.reserveCapacity(reader.meta.sampleCount)
        while true {
            let chunk = try reader.read(maxSamples: 65_536)
            guard !chunk.isEmpty else { break }
            samples.append(contentsOf: chunk)
        }
        return (reader.meta, samples)
    }

    fileprivate static func decode(_ data: Data, format: RecordingFormat) -> IQBlock {
        var samples = IQBlock()
        switch format {
        case .cf32:
            var index = 0
            while index + 8 <= data.count {
                let i = data.subdata(in: index..<(index + 4)).withUnsafeBytes {
                    $0.load(as: Float.self)
                }
                let q = data.subdata(in: (index + 4)..<(index + 8)).withUnsafeBytes {
                    $0.load(as: Float.self)
                }
                samples.append(IQSample(i: i, q: q))
                index += 8
            }
        case .ci16:
            var index = 0
            while index + 4 <= data.count {
                let i = data.subdata(in: index..<(index + 2)).withUnsafeBytes {
                    $0.load(as: Int16.self)
                }
                let q = data.subdata(in: (index + 2)..<(index + 4)).withUnsafeBytes {
                    $0.load(as: Int16.self)
                }
                samples.append(IQSample(i: Float(i) / 32768, q: Float(q) / 32768))
                index += 4
            }
        case .cu8:
            var index = 0
            while index + 2 <= data.count {
                let i = data[index], q = data[index + 1]
                samples.append(IQSample(i: (Float(i) - 127.5) / 127.5,
                                        q: (Float(q) - 127.5) / 127.5))
                index += 2
            }
        }
        return samples
    }
}

/// Streams a SigMF capture in bounded chunks. This is what the recording
/// analyser uses: a long capture is never loaded into memory just to replay it.
public final class IQRecordingReader {
    public let meta: IQRecordingMeta
    private let handle: FileHandle
    private var finished = false
    private var closed = false

    public init(url: URL) throws {
        let baseURL = url.deletingPathExtension()
        let metaURL = baseURL.appendingPathExtension("sigmf-meta")
        let dataURL = baseURL.appendingPathExtension("sigmf-data")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.meta = try decoder.decode(IQRecordingMeta.self, from: Data(contentsOf: metaURL))
        guard FileManager.default.fileExists(atPath: dataURL.path) else {
            throw SDRDeviceError.ioFailure("Missing \(dataURL.lastPathComponent).")
        }
        self.handle = try FileHandle(forReadingFrom: dataURL)
    }

    public func read(maxSamples: Int) throws -> IQBlock {
        guard !finished, maxSamples > 0 else { return [] }
        let byteCount = maxSamples * meta.format.bytesPerSample
        guard let data = try handle.read(upToCount: byteCount), !data.isEmpty else {
            finished = true
            return []
        }
        return IQRecorder.decode(data, format: meta.format)
    }

    public func close() {
        guard !closed else { return }
        closed = true
        finished = true
        try? handle.close()
    }

    deinit {
        try? handle.close()
    }
}
