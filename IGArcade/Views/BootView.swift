import SwiftUI

/// Startup logo animation: neon ring draws, "IG" pops in, "ARCADE" spreads out, then a flash.
/// Tap anywhere to skip.
struct BootView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue
    @AppStorage(AppSettings.startupSound) private var startupSound = true

    @State private var ring: CGFloat = 0
    @State private var logoIn = false
    @State private var wordIn = false
    @State private var glow = false
    @State private var flash = false
    @State private var leaving = false
    @State private var finished = false

    var body: some View {
        ZStack {
            Theme.backgroundBottom
            RadialGradient(colors: [Theme.accent.opacity(glow ? 0.5 : 0), .clear],
                           center: .center, startRadius: 0, endRadius: 460)

            VStack(spacing: 26) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.06), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: ring)
                        .stroke(Theme.accentGradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Theme.accentAlt.opacity(0.9), radius: glow ? 22 : 8)
                    Text("IG")
                        .font(.system(size: 92, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: Theme.accentAlt.opacity(0.9), radius: glow ? 24 : 0)
                        .scaleEffect(logoIn ? 1 : 0.3)
                        .opacity(logoIn ? 1 : 0)
                }
                .frame(width: 200, height: 200)

                Text("ARCADE")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .tracking(wordIn ? 14 : 0)
                    .foregroundStyle(Theme.accentGradient)
                    .opacity(wordIn ? 1 : 0)
            }
            .scaleEffect(leaving ? 1.3 : 1)

            Color.white.opacity(flash ? 0.25 : 0)
        }
        .ignoresSafeArea()
        .opacity(leaving ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityLabel("IG Arcade")
        .task { await run() }
    }

    private func run() async {
        let intensity = AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion)
        if startupSound { AmbientAudio.shared.startupChime() }
        if intensity == 0 {
            ring = 1; logoIn = true; wordIn = true
            try? await Task.sleep(for: .seconds(0.6))
            finish()
            return
        }
        withAnimation(.easeInOut(duration: 0.8)) { ring = 1 }
        try? await Task.sleep(for: .seconds(0.4))
        withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { logoIn = true }
        try? await Task.sleep(for: .seconds(0.4))
        withAnimation(.easeOut(duration: 0.7)) { wordIn = true; glow = true }
        try? await Task.sleep(for: .seconds(0.9))
        withAnimation(.easeOut(duration: 0.12)) { flash = true }
        if startupSound { AmbientAudio.shared.whoosh(force: true) }
        try? await Task.sleep(for: .seconds(0.12))
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        withAnimation(.easeIn(duration: 0.45)) {
            leaving = true
            flash = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { onFinish() }
    }
}
