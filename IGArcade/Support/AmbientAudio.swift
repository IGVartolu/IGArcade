import AVFoundation

/// All of IG Arcade's sounds, synthesized live (nothing is loaded from files):
/// a background sound, a tick when moving between games, a launch sound and a startup sound,
/// each in a few styles you choose in Settings.
final class AmbientAudio {
    static let shared = AmbientAudio()

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var padEnabled = false
    private var effectsEnabled = true
    /// Loudness of the navigation, launch and startup sounds (0…1), from Settings.
    var effectsVolume: Double = 1
    private var isSuspended = false
    private var sampleRate: Double = 44_100

    /// Background sound style (set from Settings).
    var toneStyle: AmbientTone = .warmPad

    // Background sound
    private let padFrequencies: [Double] = [110.0, 164.81, 220.0, 329.63]
    private let droneFrequencies: [Double] = [55.0, 82.41, 110.0, 164.81]
    private var phases: [Double] = [0, 0, 0, 0]
    private var lfo: Double = 0
    private var padLevel: Double = 0
    private var tonePreviewSamples = 0
    private var rainLowpass: Double = 0
    private var dropSamples = 0
    private var dropPhase: Double = 0

    // Tick when moving between games
    private var tickKind = 0          // 0 thock, 1 click, 2 bubble, 3 blip
    private var tickPhase: Double = 0
    private var tickSamples = 0
    private var tickLength = 1
    private var tickLowpass: Double = 0

    // Whoosh
    private var whooshSamples = 0
    private var whooshLength = 1
    private var noiseState: UInt32 = 22_222
    private var lowpass: Double = 0
    private var lowpass2: Double = 0

    // Melodic voices for chimes and jingles
    private struct Voice {
        var frequency: Double = 0
        var phase: Double = 0
        var delay = 0
        var remaining = 0
        var length = 1
        var amplitude: Double = 0
        var square = false
    }
    private var voices = [Voice](repeating: Voice(), count: 12)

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

    /// Background sound on or off.
    func setEnabled(_ enabled: Bool) {
        padEnabled = enabled
        if !enabled { padLevel = 0 }
        updateEngine()
    }

    /// Navigation and launch sounds on or off.
    func setEffectsEnabled(_ enabled: Bool) {
        effectsEnabled = enabled
        updateEngine()
    }

    // MARK: - Triggers

    /// Tick when the selection moves (style from Settings). `high` plays the launch sound instead.
    func click(high: Bool = false, force: Bool = false) {
        guard force || effectsEnabled, !isSuspended else { return }
        if high { launch(force: force); return }
        startIfNeeded()
        let style = NavSound(rawValue: UserDefaults.standard.string(forKey: AppSettings.navSoundStyle) ?? "") ?? .thock
        switch style {
        case .thock: tickKind = 0; tickLength = Int(0.07 * sampleRate)
        case .click: tickKind = 1; tickLength = Int(0.018 * sampleRate)
        case .bubble: tickKind = 2; tickLength = Int(0.07 * sampleRate)
        case .blip: tickKind = 3; tickLength = Int(0.05 * sampleRate)
        }
        tickPhase = 0
        tickLowpass = 0
        tickSamples = tickLength
    }

    /// Sound when a game starts (style from Settings).
    func launch(force: Bool = false) {
        guard force || effectsEnabled, !isSuspended else { return }
        let style = LaunchSound(rawValue: UserDefaults.standard.string(forKey: AppSettings.launchSoundStyle) ?? "") ?? .whoosh
        switch style {
        case .whoosh:
            whoosh(force: true)
        case .powerUp:
            play([(523.25, 0.00, 0.12, 0.05), (659.25, 0.06, 0.12, 0.05), (783.99, 0.12, 0.12, 0.05),
                  (1046.50, 0.18, 0.35, 0.05)], square: true)
        case .chime:
            play([(783.99, 0.00, 0.9, 0.06), (1174.66, 0.08, 0.9, 0.05), (1567.98, 0.16, 1.1, 0.04)], square: false)
        }
    }

    /// Kept for older calls: the launch sound.
    func whoosh() { launch() }

    /// Startup sound in time with the boot animation (style from Settings).
    func startupChime(force: Bool = false) {
        guard !isSuspended else { return }
        let style = StartupSound(rawValue: UserDefaults.standard.string(forKey: AppSettings.startupSoundStyle) ?? "") ?? .chime
        switch style {
        case .chime:
            play([(130.81, 0.00, 2.2, 0.09), (196.00, 0.15, 1.8, 0.06), (523.25, 0.40, 1.4, 0.06),
                  (659.25, 0.80, 1.4, 0.05), (783.99, 0.82, 1.4, 0.045), (1046.50, 0.86, 1.2, 0.03)], square: false)
        case .arcade:
            play([(261.63, 0.00, 0.14, 0.045), (329.63, 0.12, 0.14, 0.045), (392.00, 0.24, 0.14, 0.045),
                  (523.25, 0.40, 0.14, 0.045), (659.25, 0.52, 0.14, 0.045), (783.99, 0.64, 0.14, 0.045),
                  (1046.50, 0.80, 0.6, 0.045), (783.99, 0.80, 0.6, 0.03), (523.25, 0.80, 0.6, 0.03)], square: true)
        case .boom:
            play([(55.0, 0.00, 2.4, 0.22), (82.41, 0.05, 2.2, 0.12), (110.0, 0.8, 1.6, 0.06),
                  (220.0, 0.82, 1.2, 0.03)], square: false)
        }
    }

    /// Air sweep (also used at the end of the startup animation with `force`).
    func whoosh(force: Bool) {
        guard force || effectsEnabled, !isSuspended else { return }
        startIfNeeded()
        lowpass = 0
        lowpass2 = 0
        whooshLength = Int(0.55 * sampleRate)
        whooshSamples = whooshLength
    }

    /// Plays a few seconds of a background sound style, for the ▶ button in Settings.
    func previewTone(_ style: AmbientTone) {
        guard !isSuspended else { return }
        toneStyle = style
        startIfNeeded()
        padLevel = 0
        tonePreviewSamples = Int(4 * sampleRate)
    }

    private func play(_ notes: [(Double, Double, Double, Double)], square: Bool) {
        startIfNeeded()
        for (index, note) in notes.enumerated() where index < voices.count {
            let length = Int(note.2 * sampleRate)
            voices[index] = Voice(frequency: note.0, phase: 0, delay: Int(note.1 * sampleRate),
                                  remaining: length, length: length, amplitude: note.3, square: square)
        }
    }

    // MARK: - Engine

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

    private func nextNoise() -> Double {
        noiseState = noiseState &* 1_664_525 &+ 1_013_904_223
        return Double(Int32(bitPattern: noiseState)) / Double(Int32.max)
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

                // Background sound
                let toneOn = self.padEnabled || self.tonePreviewSamples > 0
                if toneOn {
                    self.padLevel = min(1, self.padLevel + 1 / (1.5 * rate))
                    var level = self.padLevel
                    if self.tonePreviewSamples > 0 {
                        self.tonePreviewSamples -= 1
                        if !self.padEnabled { level *= min(1, Double(self.tonePreviewSamples) / (0.8 * rate)) }
                    }
                    switch self.toneStyle {
                    case .warmPad, .spaceDrone:
                        let drone = self.toneStyle == .spaceDrone
                        self.lfo += (drone ? 0.04 : 0.07) / rate
                        if self.lfo > 1 { self.lfo -= 1 }
                        let swell = 0.55 + 0.45 * sin(2 * .pi * self.lfo)
                        let freqs = drone ? self.droneFrequencies : self.padFrequencies
                        var pad = 0.0
                        for i in 0..<freqs.count {
                            self.phases[i] += freqs[i] * (1 + (drone ? 0.004 : 0.0015) * Double(i)) / rate
                            if self.phases[i] > 1 { self.phases[i] -= 1 }
                            pad += sin(2 * .pi * self.phases[i])
                        }
                        sample += pad * (drone ? 0.022 : 0.016) * swell * level
                    case .rain:
                        let noise = self.nextNoise()
                        self.rainLowpass += 0.08 * (noise - self.rainLowpass)
                        sample += self.rainLowpass * 0.09 * level
                        // Now and then a single drop.
                        if self.dropSamples == 0, abs(self.nextNoise()) < 0.0006 {
                            self.dropSamples = Int(0.03 * rate)
                            self.dropPhase = 0
                        }
                        if self.dropSamples > 0 {
                            let t = 1 - Double(self.dropSamples) / (0.03 * rate)
                            self.dropPhase += (1800 - 900 * t) / rate
                            sample += sin(2 * .pi * self.dropPhase) * 0.025 * pow(1 - t, 3) * level
                            self.dropSamples -= 1
                        }
                    }
                }

                // Everything below is a sound effect, scaled by the effects volume.
                let backgroundPart = sample
                sample = 0

                // Tick
                if self.tickSamples > 0 {
                    let t = 1 - Double(self.tickSamples) / Double(self.tickLength)
                    switch self.tickKind {
                    case 1:   // crisp click: short bright noise burst
                        let noise = self.nextNoise()
                        self.tickLowpass += 0.3 * (noise - self.tickLowpass)
                        sample += (noise - self.tickLowpass) * 0.35 * pow(1 - t, 4)
                    case 2:   // bubble: rising sine
                        self.tickPhase += (320 + 630 * t) / rate
                        sample += sin(2 * .pi * self.tickPhase) * 0.18 * sin(.pi * t)
                    case 3:   // arcade blip: short square wave
                        self.tickPhase += 880 / rate
                        sample += (sin(2 * .pi * self.tickPhase) >= 0 ? 1 : -1) * 0.05 * (1 - t)
                    default:  // soft thock: low sine with a pitch drop
                        self.tickPhase += (190 - 90 * t) / rate
                        sample += sin(2 * .pi * self.tickPhase) * 0.22 * min(1, t * 25) * pow(1 - t, 3)
                    }
                    self.tickSamples -= 1
                }

                // Whoosh
                if self.whooshSamples > 0 {
                    let t = 1 - Double(self.whooshSamples) / Double(self.whooshLength)
                    let noise = self.nextNoise()
                    let sweep = sin(.pi * t)
                    let amount = 0.02 + 0.25 * sweep * sweep
                    self.lowpass += amount * (noise - self.lowpass)
                    self.lowpass2 += amount * (self.lowpass - self.lowpass2)
                    sample += self.lowpass2 * 0.9 * sin(.pi * pow(t, 0.7))
                    self.whooshSamples -= 1
                }

                // Melodic voices
                for i in 0..<self.voices.count where self.voices[i].remaining > 0 {
                    if self.voices[i].delay > 0 {
                        self.voices[i].delay -= 1
                        continue
                    }
                    let t = 1 - Double(self.voices[i].remaining) / Double(self.voices[i].length)
                    self.voices[i].phase += self.voices[i].frequency / rate
                    if self.voices[i].phase > 1 { self.voices[i].phase -= 1 }
                    let p = 2 * .pi * self.voices[i].phase
                    if self.voices[i].square {
                        let envelope = min(1, t * 200) * (1 - t)
                        sample += (sin(p) >= 0 ? 1 : -1) * self.voices[i].amplitude * envelope
                    } else {
                        let envelope = min(1, t * 60) * pow(1 - t, 2.2)
                        sample += (sin(p) + 0.25 * sin(2 * p) * envelope) * self.voices[i].amplitude * envelope
                    }
                    self.voices[i].remaining -= 1
                }

                sample = backgroundPart + sample * self.effectsVolume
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
