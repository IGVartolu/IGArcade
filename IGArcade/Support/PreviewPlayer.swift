import AVFoundation
import SwiftUI
import Combine

/// One shared, looping player for all game previews (muted unless Preview sound is on).
/// Only one video decodes at a time, which keeps memory, battery and heat low.
final class PreviewPlayer: ObservableObject {
    static let shared = PreviewPlayer()

    /// The game whose video is actually showing frames (used to fade the video in).
    @Published private(set) var readyGameID: UUID?

    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var statusObservation: NSKeyValueObservation?
    private var currentGameID: UUID?
    private var currentURL: URL?
    private var isSuspended = false

    private init() {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.automaticallyWaitsToMinimizeStalling = true
    }

    func setSound(_ enabled: Bool) {
        player.isMuted = !enabled
    }

    func play(_ url: URL, for gameID: UUID) {
        if currentGameID == gameID, currentURL == url {
            if !isSuspended { player.play() }
            return
        }
        stop()
        currentGameID = gameID
        currentURL = url

        let item = AVPlayerItem(asset: AVURLAsset(url: url))
        // Previews sit behind the UI, so 720p is plenty and saves data and decoding power.
        item.preferredPeakBitRate = 3_000_000
        item.preferredMaximumResolution = CGSize(width: 1280, height: 720)
        looper = AVPlayerLooper(player: player, templateItem: item)

        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            guard player.timeControlStatus == .playing else { return }
            DispatchQueue.main.async {
                guard let self, self.currentGameID == gameID, self.readyGameID != gameID else { return }
                self.readyGameID = gameID
            }
        }
        if !isSuspended { player.play() }
    }

    /// Stops unless this game is already the one playing.
    func stop(unless gameID: UUID) {
        if currentGameID != gameID { stop() }
    }

    func stop() {
        statusObservation?.invalidate()
        statusObservation = nil
        looper?.disableLooping()
        looper = nil
        player.pause()
        player.removeAllItems()
        currentGameID = nil
        currentURL = nil
        if readyGameID != nil { readyGameID = nil }
    }

    /// App went to the background or a game launched.
    func suspend() {
        isSuspended = true
        player.pause()
    }

    func resume() {
        isSuspended = false
        if currentGameID != nil { player.play() }
    }
}

/// Shows an AVPlayer's video, filling the view.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    static func dismantleUIView(_ view: PlayerUIView, coordinator: ()) {
        view.playerLayer.player = nil
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// Plays the game's preview video behind the UI, fading in once frames arrive.
/// Stops the previous video straight away when another game is selected.
struct VideoPreviewLayer: View {
    let game: Game
    var delay: Double = 0.8
    /// Changing this restarts the preview (for example after the detail screen closes).
    var token: Int = 0

    @ObservedObject private var preview = PreviewPlayer.shared

    var body: some View {
        let showing = preview.readyGameID == game.uuid

        ZStack {
            if showing {
                PlayerLayerView(player: preview.player)
                    .transition(.opacity)
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.85), location: 0),
                    .init(color: .black.opacity(0.35), location: 0.4),
                    .init(color: .black.opacity(0.1), location: 0.7),
                    .init(color: .black.opacity(0.45), location: 1),
                ], startPoint: .bottom, endPoint: .top)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: showing)
        .allowsHitTesting(false)
        .task(id: "\(game.uuid.uuidString)-\(token)") {
            let player = PreviewPlayer.shared
            player.stop(unless: game.uuid)
            guard let url = game.videoURL else {
                player.stop()
                return
            }
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            player.play(url, for: game.uuid)
        }
    }
}
