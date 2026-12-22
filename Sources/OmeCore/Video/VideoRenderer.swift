import AVFoundation
import CoreMedia
import Foundation

/// Off the main thread: during an AppKit modal mode, such as the green button's tiling menu, it stops serving tasks.
public actor VideoRenderer {
    /// The layer's renderer accepts frames from a queue other than the main one, which is how AVFoundation feeds it.
    public struct Layer: @unchecked Sendable {
        let value: AVSampleBufferDisplayLayer
        public init(_ value: AVSampleBufferDisplayLayer) { self.value = value }
    }

    private nonisolated(unsafe) let layer: AVSampleBufferDisplayLayer
    private var format: CMVideoFormatDescription?
    private var waitingForKeyFrame = true
    private var reveal = LaunchReveal()
    private let clock = ContinuousClock()
    private lazy var start = clock.now
    private let onVideoSizeChange: @Sendable (CGSize) -> Void
    private var onReady: (@Sendable () -> Void)?

    public init(layer: Layer, onVideoSizeChange: @escaping @Sendable (CGSize) -> Void,
                onReady: (@Sendable () -> Void)? = nil) {
        self.layer = layer.value
        self.onReady = onReady
        self.onVideoSizeChange = onVideoSizeChange
    }

    public func handle(_ event: StreamEvent) {
        switch event {
        case let .session(width, height, _):
            waitingForKeyFrame = true
            onVideoSizeChange(CGSize(width: Int(width), height: Int(height)))
        case let .packet(_, isConfig, isKeyFrame, payload):
            if isConfig {
                updateFormat(from: payload)
            } else {
                enqueue(payload, isKeyFrame: isKeyFrame)
            }
        case .deviceName, .codec, .audioCodec, .audioUnavailable:
            break
        }
    }

    public func revealWhenSettled(_ onReady: @escaping @Sendable () -> Void) {
        reveal = LaunchReveal(armedAt: elapsedMs)
        self.onReady = onReady
        if !watchingReveal { watchReveal() }
    }

    public func showDisconnected() {
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }

    private func updateFormat(from payload: Data) {
        let nals = AnnexB.nalUnits(payload)
        guard let sps = nals.first(where: { ($0.first ?? 0) & 0x1f == 7 }),
              let pps = nals.first(where: { ($0.first ?? 0) & 0x1f == 8 }),
              let format = try? AnnexB.formatDescription(sps: sps, pps: pps) else { return }
        self.format = format
        waitingForKeyFrame = true
    }

    private func enqueue(_ payload: Data, isKeyFrame: Bool) {
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed {
            renderer.flush()
            waitingForKeyFrame = true
        }
        if waitingForKeyFrame {
            guard isKeyFrame else { return }
            waitingForKeyFrame = false
        }
        guard let format, let sample = Self.sampleBuffer(AnnexB.toAVCC(payload), format: format, isKeyFrame: isKeyFrame) else {
            return
        }
        renderer.enqueue(sample)
        guard onReady != nil else { return }
        reveal.frame(at: elapsedMs, bytes: payload.count, isKey: isKeyFrame)
        if !watchingReveal { watchReveal() }
    }

    private var watchingReveal = false

    private var elapsedMs: Int {
        let elapsed = clock.now - start
        return Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
    }

    /// Frames may stop altogether once the app is still, so readiness is checked on a clock, not only per frame.
    private func watchReveal() {
        watchingReveal = true
        Task {
            while let onReady {
                if reveal.shouldReveal(at: elapsedMs) {
                    self.onReady = nil
                    watchingReveal = false
                    onReady()
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            watchingReveal = false
        }
    }

    private static func sampleBuffer(_ avcc: Data, format: CMVideoFormatDescription, isKeyFrame: Bool) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: avcc.count,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
            dataLength: avcc.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        ) == noErr, let block else { return nil }
        let copied = avcc.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: avcc.count)
        }
        guard copied == noErr else { return nil }

        var sample: CMSampleBuffer?
        var size = avcc.count
        guard CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
            sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
            sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample
        ) == noErr, let sample else { return nil }

        // Without timing, DisplayImmediately shows each frame on arrival instead of scheduling it by PTS.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            if !isKeyFrame {
                CFDictionarySetValue(dict,
                                     Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                                     Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
        }
        return sample
    }
}
