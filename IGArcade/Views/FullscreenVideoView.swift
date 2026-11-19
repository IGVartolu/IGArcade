import SwiftUI
import AVFoundation

/// Plays a game's preview video full screen. Tap to show or hide the controls.
/// Controller: A pauses or plays, B closes.
struct FullscreenVideoView: View {
    @Environment(\.uiScale) private var ui
    let game: Game
    let onPlayGame: (Game) -> Void
    /// Keep the video running after closing (the detail screen's banner keeps showing it).
    var keepPlayingOnClose: Bool = false

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var controller: ControllerManager
    @ObservedObject private var preview = PreviewPlayer.shared
    @State private var showControls = true
    @State private var paused = false
    @State private var fill = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerLayerView(player: preview.player, gravity: fill ? .resizeAspectFill : .resizeAspect)
                .ignoresSafeArea()

            if showControls {
                controls.transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.25)) { showControls.toggle() }
        }
        .statusBarHidden(!showControls)
        .persistentSystemOverlays(showControls ? .automatic : .hidden)
        .task {
            if let url = game.videoURL { PreviewPlayer.shared.play(url, for: game.uuid, loop: false) }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.easeInOut(duration: 0.4)) { showControls = false }
        }
        // The trailer plays once, then closes.
        .onReceive(PreviewPlayer.shared.$finishedGameID) { finished in
            if finished == game.uuid { close() }
        }
        .onReceive(controller.events) { input in
            switch input {
            case .a: togglePause()
            case .b: close()
            default: withAnimation { showControls = true }
            }
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                GlassIconButton(symbol: "xmark", label: "Close", action: close)
                    .tint(GamePalette.buttonColor(for: game))
                Spacer()
                GlassIconButton(symbol: fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                label: fill ? "Fit video" : "Fill screen") {
                    withAnimation(.easeInOut(duration: 0.3)) { fill.toggle() }
                }
            }
            .padding(20)

            Spacer()

            Button(action: togglePause) {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .font(.system(size: (34) * ui, weight: .bold))
                    .frame(width: 84, height: 84)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(paused ? "Play video" : "Pause video")

            Spacer()

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(game.name)
                        .font(.system(size: (32) * ui, weight: .bold, design: .rounded))
                    if !game.platform.trimmed.isEmpty {
                        Text(game.platform).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    close()
                    onPlayGame(game)
                } label: {
                    Label("Play game", systemImage: "gamecontroller.fill")
                        .font(.headline)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(GamePalette.buttonColor(for: game))
            }
            .padding(24)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
        }
    }

    private func togglePause() {
        PreviewPlayer.shared.togglePause()
        paused = !PreviewPlayer.shared.isPlaying
        withAnimation { showControls = true }
    }

    private func close() {
        if keepPlayingOnClose {
            if paused { PreviewPlayer.shared.togglePause() }
        } else {
            PreviewPlayer.shared.stop()
        }
        dismiss()
    }
}
