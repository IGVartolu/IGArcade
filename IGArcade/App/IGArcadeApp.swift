import SwiftUI
import SwiftData
import UIKit

@main
struct IGArcadeApp: App {
    @StateObject private var controller = ControllerManager()
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(AppSettings.bootAnimation) private var bootAnimation = true
    @AppStorage(AppSettings.ambientSounds) private var ambientSounds = false
    @State private var showBoot = true

    init() {
        AmbientAudio.shared.configureSession()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                HomeView()
                    .environmentObject(controller)

                if showBoot && bootAnimation {
                    BootView { showBoot = false }
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .preferredColorScheme(.dark)
            .tint(Theme.accent)
            .onAppear { AmbientAudio.shared.setEnabled(ambientSounds) }
            .onChange(of: ambientSounds) { _, enabled in AmbientAudio.shared.setEnabled(enabled) }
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
        .modelContainer(for: Game.self)
    }
}
