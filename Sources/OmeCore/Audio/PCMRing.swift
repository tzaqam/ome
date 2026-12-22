import Foundation
import os

/// s16le, 48 kHz, stereo. Preallocated, so rendering never allocates. Starts once ~50 ms are buffered (and again after
/// an underrun), and is capped at 150 ms by dropping the oldest frames.
public final class PCMRing: @unchecked Sendable {
    private static let channels = 2
    private static let bytesPerFrame = 4

    private let capacity: Int
    private let prebuffer: Int
    private let fadeFrames: Int
    private let lock = OSAllocatedUnfairLock()
    private var samples: [Int16]
    private var readFrame = 0
    private var count = 0
    private var playing = false
    private var fadeRemaining = 0
    private var partial = Data()

    public init(sampleRate: Int = 48_000, maxLatencyMs: Int = 150, prebufferMs: Int = 50, fadeMs: Int = 5) {
        capacity = sampleRate * maxLatencyMs / 1000
        prebuffer = sampleRate * prebufferMs / 1000
        fadeFrames = max(1, sampleRate * fadeMs / 1000)
        samples = [Int16](repeating: 0, count: capacity * Self.channels)
    }

    public var bufferedFrames: Int { lock.withLockUnchecked { count } }

    public func append(_ data: Data) {
        var bytes = partial
        bytes.append(data)
        let whole = bytes.count - bytes.count % Self.bytesPerFrame
        partial = Data(bytes[(bytes.startIndex + whole)...])
        let frames = whole / Self.bytesPerFrame
        guard frames > 0 else { return }
        bytes.withUnsafeBytes { raw in
            let incoming = raw.bindMemory(to: Int16.self)
            lock.withLockUnchecked {
                let skip = max(0, frames - capacity)
                for frame in skip..<frames {
                    if count == capacity {
                        readFrame = (readFrame + 1) % capacity
                        count -= 1
                    }
                    let slot = (readFrame + count) % capacity
                    samples[slot * 2] = Int16(littleEndian: incoming[frame * 2])
                    samples[slot * 2 + 1] = Int16(littleEndian: incoming[frame * 2 + 1])
                    count += 1
                }
            }
        }
    }

    /// Called from the audio render thread: no allocation, short lock.
    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        lock.withLockUnchecked {
            if !playing, count >= prebuffer {
                playing = true
                fadeRemaining = fadeFrames
            }
            var written = 0
            if playing {
                let available = min(frames, count)
                for i in 0..<available {
                    let slot = (readFrame + i) % capacity
                    var gain: Float = 1
                    if fadeRemaining > 0 {
                        gain = Float(fadeFrames - fadeRemaining) / Float(fadeFrames)
                        fadeRemaining -= 1
                    }
                    left[i] = Float(samples[slot * 2]) / 32768 * gain
                    right[i] = Float(samples[slot * 2 + 1]) / 32768 * gain
                }
                readFrame = (readFrame + available) % capacity
                count -= available
                written = available
                if available < frames { playing = false }
            }
            for i in written..<frames {
                left[i] = 0
                right[i] = 0
            }
        }
    }

    public func reset() {
        lock.withLockUnchecked {
            readFrame = 0
            count = 0
            playing = false
        }
    }
}
