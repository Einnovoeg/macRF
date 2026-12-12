import AVFoundation
import SDRKit

/// Pre-allocated render scratch. Allocating inside the audio callback causes
/// dropouts, so the node reads into this fixed buffer instead.
private final class RenderScratch {
    var samples = [Float](repeating: 0, count: 16_384 * 2)
}

/// Plays the engine's interleaved stereo audio with AVAudioEngine.
final class AudioOutput {
    /// What the output device has actually consumed. Counted in the render
    /// callback, so a silent app (no device, a stalled engine) reads zero
    /// instead of implying playback.
    struct Stats {
        var callbacks = 0
        var frames = 0
        var peak: Float = 0
    }

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var ring: AudioRingBuffer?
    private var sampleRate: Double = 48_000
    private var volume: Float = 0.8
    private let statsLock = NSLock()
    private var stats = Stats()

    /// Snapshot of the counters above, safe to read while audio runs.
    func statsSnapshot() -> Stats {
        statsLock.lock()
        defer { statsLock.unlock() }
        return stats
    }

    func attach(ring: AudioRingBuffer, sampleRate: Double) {
        self.ring = ring
        self.sampleRate = sampleRate
    }

    func start() {
        guard !engine.isRunning else { return }
        // AVAudioSourceNode feeds the mixer as deinterleaved float. Asking for
        // an interleaved format makes the mixer's input bus reject the
        // connection with kAudioUnitErr_FormatNotSupported (-10868), which
        // arrives as an Objective-C exception no Swift catch can stop.
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: sampleRate,
                                         channels: 2,
                                         interleaved: false) else { return }

        let ring = self.ring
        let scratch = RenderScratch()
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let frames = Int(frameCount)
            let bufferList = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let total = frames * 2

            guard total <= scratch.samples.count else {
                for index in 0..<bufferList.count {
                    let buffer = bufferList[index]
                    guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                    for i in 0..<count { data[i] = 0 }
                }
                return noErr
            }

            if let ring {
                scratch.samples.withUnsafeMutableBufferPointer { pointer in
                    _ = ring.read(into: pointer, maxCount: total)
                }
            } else {
                for i in 0..<total { scratch.samples[i] = 0 }
            }

            if bufferList.count >= 2,
               let left = bufferList[0].mData?.assumingMemoryBound(to: Float.self),
               let right = bufferList[1].mData?.assumingMemoryBound(to: Float.self) {
                // Non-interleaved output: split the interleaved ring buffer.
                for i in 0..<frames {
                    left[i] = scratch.samples[i * 2]
                    right[i] = scratch.samples[i * 2 + 1]
                }
            } else if let interleaved = bufferList[0].mData?.assumingMemoryBound(to: Float.self) {
                for i in 0..<total {
                    interleaved[i] = scratch.samples[i]
                }
            }

            // One addition and one compare per callback: cheap enough for the
            // render thread, and it is the only honest proof of playback.
            var peak: Float = 0
            for i in 0..<total where abs(scratch.samples[i]) > peak {
                peak = abs(scratch.samples[i])
            }
            self.record(frames: frames, peak: peak)
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = volume
        do {
            try engine.start()
            sourceNode = node
        } catch {
            engine.detach(node)
        }
    }

    func stop() {
        if engine.isRunning { engine.stop() }
        if let node = sourceNode {
            engine.detach(node)
        }
        sourceNode = nil
    }

    private func record(frames: Int, peak: Float) {
        statsLock.lock()
        stats.callbacks += 1
        stats.frames += frames
        if peak > stats.peak { stats.peak = peak }
        statsLock.unlock()
    }

    func setVolume(_ value: Float) {
        volume = value
        engine.mainMixerNode.outputVolume = value
    }
}
