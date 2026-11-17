import SwiftUI
import SwiftData

@main
struct IGArcadeApp: App {
    @StateObject private var controller = ControllerManager()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(controller)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        .modelContainer(for: Game.self)
    }
}
