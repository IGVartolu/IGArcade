import AVFoundation

/// A soft synthesized background pad plus short navigation clicks.
/// Uses the .ambient session: mixes with your music and respects the silent switch.
final class AmbientAudio {
    static let shared = AmbientAudio()

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var isEnabled = false
    private var isSuspended = false

    // Synth state, only touched on the audio thread (and reset from main while stopped).
    private let padFrequencies: [Double] = [110.0, 164.81, 220.0, 329.63]
    private var phases: [Double] = [0, 0, 0, 0]
    private var lfo: Double = 0
    private var padLevel: Double = 0
    private var clickPhase: Double = 0
    private var clickFrequency: Double = 880
    private var clickSamplesLeft = 0
    private var sampleRate: Double = 44_100

    private init() {}

    /// With preview sound on, uses .playback so video sound plays even in silent mode.
    /// Otherwise .ambient: mixes with your music and follows the silent switch.
    func configureSession(previewSound: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        if previewSound {
            try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        } else {
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
        try? session.setActive(true)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled {
            start()
        } else {
            engine.pause()
        }
    }

    /// Short click when moving between games; higher pitch when launching.
    func click(high: Bool = false) {
        guard isEnabled, !isSuspended else { return }
        clickFrequency = high ? 1320 : 880
        clickPhase = 0
        clickSamplesLeft = Int(0.05 * sampleRate)
    }

    func suspend() {
        isSuspended = true
        engine.pause()
    }

    func resume() {
        isSuspended = false
        if isEnabled { start() }
    }

    private func start() {
        guard !isSuspended else { return }
        if sourceNode == nil { buildGraph() }
        if !engine.isRunning {
            try? AVAudioSession.sharedInstance().setActive(true)
            try? engine.start()
        }
    }

    private func buildGraph() {
        let output = engine.outputNode.inputFormat(forBus: 0)
        sampleRate = output.sampleRate > 0 ? output.sampleRate : 44_100
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }

        let node = AVAudioSourceNode(format: mono) { [unowned self] _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let rate = self.sampleRate
            for frame in 0..<Int(frameCount) {
                // Fade the pad in gently instead of starting abruptly.
                self.padLevel = min(1, self.padLevel + 1 / (3 * rate))
                self.lfo += 0.07 / rate
                if self.lfo > 1 { self.lfo -= 1 }
                let swell = 0.55 + 0.45 * sin(2 * .pi * self.lfo)

                var sample = 0.0
                for i in 0..<self.padFrequencies.count {
                    self.phases[i] += self.padFrequencies[i] * (1 + 0.0015 * Double(i)) / rate
                    if self.phases[i] > 1 { self.phases[i] -= 1 }
                    sample += sin(2 * .pi * self.phases[i])
                }
                sample *= 0.016 * swell * self.padLevel

                if self.clickSamplesLeft > 0 {
                    let envelope = Double(self.clickSamplesLeft) / (0.05 * rate)
                    self.clickPhase += self.clickFrequency / rate
                    sample += sin(2 * .pi * self.clickPhase) * 0.07 * envelope * envelope
                    self.clickSamplesLeft -= 1
                }

                for buffer in buffers {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = Float(sample)
                }
            }
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: mono)
        engine.prepare()
        sourceNode = node
    }
}
