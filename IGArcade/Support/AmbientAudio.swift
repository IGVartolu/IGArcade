import AVFoundation

/// Synthesized sounds: an optional soft background pad, a deep "thock" when moving
/// between games, and a whoosh when a game launches. Nothing is loaded from files.
final class AmbientAudio {
    static let shared = AmbientAudio()

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var padEnabled = false
    private var effectsEnabled = true
    private var isSuspended = false

    // Synth state, used on the audio thread.
    private let padFrequencies: [Double] = [110.0, 164.81, 220.0, 329.63]
    private var phases: [Double] = [0, 0, 0, 0]
    private var lfo: Double = 0
    private var padLevel: Double = 0
    private var sampleRate: Double = 44_100

    // "Thock": low sine with a quick pitch drop and soft attack.
    private var thockPhase: Double = 0
    private var thockSamples = 0
    private var thockLength = 1

    // Whoosh: filtered noise whose brightness rises and falls.
    private var whooshSamples = 0
    private var whooshLength = 1
    private var noiseState: UInt32 = 22_222
    private var lowpass: Double = 0
    private var lowpass2: Double = 0

    // Startup chime: a few bell-like voices that start one after another.
    private struct Voice {
        var frequency: Double = 0
        var phase: Double = 0
        var delay = 0
        var remaining = 0
        var length = 1
        var amplitude: Double = 0
    }
    private var voices = [Voice](repeating: Voice(), count: 8)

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

    /// Soft background tone.
    func setEnabled(_ enabled: Bool) {
        padEnabled = enabled
        if !enabled { padLevel = 0 }
        updateEngine()
    }

    /// Thock and whoosh.
    func setEffectsEnabled(_ enabled: Bool) {
        effectsEnabled = enabled
        updateEngine()
    }

    /// Soft, deep tick when the selection moves.
    func click(high: Bool = false) {
        guard effectsEnabled, !isSuspended else { return }
        if high { whoosh(); return }
        startIfNeeded()
        thockPhase = 0
        thockLength = Int(0.07 * sampleRate)
        thockSamples = thockLength
    }

    /// Short rising chime in time with the boot animation: a low swell, then the logo note,
    /// then a bright chord as "ARCADE" appears. Plays even when navigation sounds are off.
    func startupChime() {
        guard !isSuspended else { return }
        startIfNeeded()
        // (frequency, start, length, volume) — C major, timed to the ring, logo and word.
        let notes: [(Double, Double, Double, Double)] = [
            (130.81, 0.00, 2.2, 0.09),
            (196.00, 0.15, 1.8, 0.06),
            (523.25, 0.40, 1.4, 0.06),
            (659.25, 0.80, 1.4, 0.05),
            (783.99, 0.82, 1.4, 0.045),
            (1046.50, 0.86, 1.2, 0.03),
        ]
        for (index, note) in notes.enumerated() where index < voices.count {
            let length = Int(note.2 * sampleRate)
            voices[index] = Voice(frequency: note.0, phase: 0, delay: Int(note.1 * sampleRate),
                                  remaining: length, length: length, amplitude: note.3)
        }
    }

    /// Air sweep when a game launches (or at the end of the startup animation with `force`).
    func whoosh(force: Bool = false) {
        guard force || effectsEnabled, !isSuspended else { return }
        startIfNeeded()
        lowpass = 0
        lowpass2 = 0
        whooshLength = Int(0.55 * sampleRate)
        whooshSamples = whooshLength
    }

    func suspend() {
        isSuspended = true
        engine.pause()
    }

    func resume() {
        isSuspended = false
        updateEngine()
    }

    private func updateEngine() {
        if padEnabled || effectsEnabled {
            startIfNeeded()
        } else {
            engine.pause()
        }
    }

    private func startIfNeeded() {
        guard !isSuspended else { return }
        if sourceNode == nil { buildGraph() }
        if !engine.isRunning { try? engine.start() }
    }

    private func buildGraph() {
        let output = engine.outputNode.inputFormat(forBus: 0)
        sampleRate = output.sampleRate > 0 ? output.sampleRate : 44_100
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }

        let node = AVAudioSourceNode(format: mono) { [unowned self] _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let rate = self.sampleRate
            for frame in 0..<Int(frameCount) {
                var sample = 0.0

                if self.padEnabled {
                    self.padLevel = min(1, self.padLevel + 1 / (3 * rate))
                    self.lfo += 0.07 / rate
                    if self.lfo > 1 { self.lfo -= 1 }
                    let swell = 0.55 + 0.45 * sin(2 * .pi * self.lfo)
                    var pad = 0.0
                    for i in 0..<self.padFrequencies.count {
                        self.phases[i] += self.padFrequencies[i] * (1 + 0.0015 * Double(i)) / rate
                        if self.phases[i] > 1 { self.phases[i] -= 1 }
                        pad += sin(2 * .pi * self.phases[i])
                    }
                    sample += pad * 0.016 * swell * self.padLevel
                }

                if self.thockSamples > 0 {
                    let t = 1 - Double(self.thockSamples) / Double(self.thockLength)   // 0 → 1
                    let frequency = 190 - 90 * t                                       // drops from 190 Hz to 100 Hz
                    self.thockPhase += frequency / rate
                    let attack = min(1, t * 25)
                    let decay = pow(1 - t, 3)
                    sample += sin(2 * .pi * self.thockPhase) * 0.22 * attack * decay
                    self.thockSamples -= 1
                }

                if self.whooshSamples > 0 {
                    let t = 1 - Double(self.whooshSamples) / Double(self.whooshLength)
                    // White noise through two low-pass stages whose cutoff sweeps up then down.
                    self.noiseState = self.noiseState &* 1_664_525 &+ 1_013_904_223
                    let noise = Double(Int32(bitPattern: self.noiseState)) / Double(Int32.max)
                    let sweep = sin(.pi * t)
                    let amount = 0.02 + 0.25 * sweep * sweep
                    self.lowpass += amount * (noise - self.lowpass)
                    self.lowpass2 += amount * (self.lowpass - self.lowpass2)
                    let envelope = sin(.pi * pow(t, 0.7))
                    sample += self.lowpass2 * 0.9 * envelope
                    self.whooshSamples -= 1
                }

                for i in 0..<self.voices.count where self.voices[i].remaining > 0 {
                    if self.voices[i].delay > 0 {
                        self.voices[i].delay -= 1
                        continue
                    }
                    let t = 1 - Double(self.voices[i].remaining) / Double(self.voices[i].length)
                    let envelope = min(1, t * 60) * pow(1 - t, 2.2)
                    self.voices[i].phase += self.voices[i].frequency / rate
                    if self.voices[i].phase > 1 { self.voices[i].phase -= 1 }
                    let p = 2 * .pi * self.voices[i].phase
                    // Sine plus a soft octave overtone sounds like a bell.
                    sample += (sin(p) + 0.25 * sin(2 * p) * envelope) * self.voices[i].amplitude * envelope
                    self.voices[i].remaining -= 1
                }

                let value = Float(max(-1, min(1, sample)))
                for buffer in buffers {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = value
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
