import AVFoundation
import OmeCore

/// The engine runs only while streaming: a running output keeps the Mac awake.
@MainActor
final class AudioPlayer {
    private let ring = PCMRing()
    private var engine: AVAudioEngine?
    private var configObserver: NSObjectProtocol?
    private var active = false

    nonisolated var input: PCMRing { ring }

    func setActive(_ active: Bool) {
        guard active != self.active else { return }
        self.active = active
        ring.reset()
        active ? startEngine() : stopEngine()
    }

    private func startEngine() {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) else { return }
        let engine = AVAudioEngine()
        let source = Self.makeSource(ring: ring, format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        guard (try? engine.start()) != nil else { return }
        self.engine = engine
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.active else { return }
                self.stopEngine()
                self.startEngine()
            }
        }
    }

    /// Built outside the main actor: a closure created in a @MainActor method inherits that isolation, and
    /// Swift 6 traps when CoreAudio calls it from its realtime thread.
    private nonisolated static func makeSource(ring: PCMRing, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            ring.render(left: left, right: right, frames: Int(frameCount))
            return noErr
        }
    }

    private func stopEngine() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        engine?.stop()
        engine = nil
    }
}
