import Foundation

/// Lock-protected float ring buffer bridging the DSP thread and CoreAudio.
/// Drops the oldest audio on overflow so latency never grows without bound.
public final class AudioRingBuffer {
    private let capacity: Int
    private var storage: [Float]
    private var readIndex = 0
    private var writeIndex = 0
    private var count = 0
    private let lock = NSLock()

    public private(set) var overruns = 0

    public init(capacity: Int = 48_000 * 2) {
        self.capacity = max(capacity, 1024)
        self.storage = [Float](repeating: 0, count: self.capacity)
    }

    public var available: Int {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    public func write(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        for s in samples {
            if count == capacity {
                // Advance the reader to keep the stream live.
                readIndex = (readIndex + 1) % capacity
                count -= 1
                overruns += 1
            }
            storage[writeIndex] = s
            writeIndex = (writeIndex + 1) % capacity
            count += 1
        }
    }

    /// Reads up to `maxCount` samples; zero-fills the remainder of `out`.
    @discardableResult
    public func read(into out: UnsafeMutableBufferPointer<Float>, maxCount: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let n = min(maxCount, count)
        for k in 0..<n {
            out[k] = storage[readIndex]
            readIndex = (readIndex + 1) % capacity
        }
        if n < maxCount {
            for k in n..<maxCount { out[k] = 0 }
        }
        count -= n
        return n
    }

    public func read(maxCount: Int) -> [Float] {
        var out = [Float](repeating: 0, count: maxCount)
        out.withUnsafeMutableBufferPointer { buf in
            _ = read(into: buf, maxCount: maxCount)
        }
        return out
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        readIndex = 0
        writeIndex = 0
        count = 0
    }
}
