import AVFoundation
import SDRKit

/// Pre-allocated render scratch. Allocating inside the audio callback causes
/// dropouts, so the node reads into this fixed buffer instead.
private final class RenderScratch {
    var samples = [Float](repeating: 0, count: 16_384 * 2)
}

/// Plays the engine's interleaved stereo audio with AVAudioEngine.
final class AudioOutput {
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var ring: AudioRingBuffer?
    private var sampleRate: Double = 48_000
    private var volume: Float = 0.8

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

    func setVolume(_ value: Float) {
        volume = value
        engine.mainMixerNode.outputVolume = value
    }
}
