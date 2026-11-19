import SwiftUI
import SwiftData
import UIKit

@main
struct IGArcadeApp: App {
    @StateObject private var controller = ControllerManager()
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(AppSettings.bootAnimation) private var bootAnimation = true
    @AppStorage(AppSettings.ambientSounds) private var ambientSounds = false
    @AppStorage(AppSettings.navigationSounds) private var navigationSounds = true
    @AppStorage(AppSettings.previewSound) private var previewSound = true
    @AppStorage(AppSettings.trailerIgnoresSilent) private var trailerIgnoresSilent = true
    @AppStorage(AppSettings.uiVolume) private var uiVolume = 1.0
    @AppStorage(AppSettings.previewVolume) private var previewVolume = 1.0
    @AppStorage(AppSettings.ambientToneStyle) private var toneRaw = AmbientTone.warmPad.rawValue
    @State private var showBoot = true

    init() {
        let sound = UserDefaults.standard.object(forKey: AppSettings.previewSound) as? Bool ?? true
        let ignoresSilent = UserDefaults.standard.object(forKey: AppSettings.trailerIgnoresSilent) as? Bool ?? true
        AmbientAudio.shared.configureSession(previewSound: sound && ignoresSilent)
        AmbientAudio.shared.effectsVolume = UserDefaults.standard.object(forKey: AppSettings.uiVolume) as? Double ?? 1
        PreviewPlayer.shared.setSound(sound)
    }

    var body: some Scene {
        WindowGroup {
            ScaledWindow {
                ZStack {
                    HomeView()
                        .environmentObject(controller)

                    if showBoot && bootAnimation {
                        BootView { showBoot = false }
                            .transition(.opacity)
                            .zIndex(1)
                    }
                }
            }
            .preferredColorScheme(.dark)
            .tint(Theme.accent)
            .onAppear {
                AmbientAudio.shared.toneStyle = AmbientTone(rawValue: toneRaw) ?? .warmPad
                PreviewPlayer.shared.setVolume(previewVolume)
                AmbientAudio.shared.setEffectsEnabled(navigationSounds)
                AmbientAudio.shared.setEnabled(ambientSounds)
            }
            .onChange(of: navigationSounds) { _, enabled in AmbientAudio.shared.setEffectsEnabled(enabled) }
            .onChange(of: toneRaw) { _, raw in AmbientAudio.shared.toneStyle = AmbientTone(rawValue: raw) ?? .warmPad }
            .onChange(of: previewVolume) { _, value in PreviewPlayer.shared.setVolume(value) }
            .onChange(of: ambientSounds) { _, enabled in AmbientAudio.shared.setEnabled(enabled) }
            .onChange(of: uiVolume) { _, value in AmbientAudio.shared.effectsVolume = value }
            .onChange(of: trailerIgnoresSilent) { _, ignores in
                AmbientAudio.shared.configureSession(previewSound: previewSound && ignores)
            }
            .onChange(of: previewSound) { _, enabled in
                AmbientAudio.shared.configureSession(previewSound: enabled && trailerIgnoresSilent)
                PreviewPlayer.shared.setSound(enabled)
            }
            .onChange(of: scenePhase) { _, phase in
                // Video and sound only run while IG Arcade is on screen.
                switch phase {
                case .active:
                    PreviewPlayer.shared.resume()
                    AmbientAudio.shared.resume()
                case .inactive, .background:
                    PreviewPlayer.shared.suspend()
                    AmbientAudio.shared.suspend()
                @unknown default:
                    break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                MediaStore.purgeMemory()
            }
        }
        .modelContainer(for: [Game.self, GameFolder.self, PlatformLogo.self])
    }
}
