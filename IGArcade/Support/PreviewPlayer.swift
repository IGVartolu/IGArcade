import AVFoundation
import SwiftUI
import Combine
import UIKit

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
    private var soundEnabled = false
    private var fadeTimer: Timer?

    private init() {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
    }

    /// Trailer loudness from Settings (0…1).
    private var volumeScale: Float = 1

    func setVolume(_ value: Double) {
        volumeScale = Float(max(0, min(1, value)))
        if fadeTimer == nil || !(fadeTimer?.isValid ?? false) { player.volume = volumeScale }
    }

    func setSound(_ enabled: Bool) {
        soundEnabled = enabled
        player.isMuted = !enabled
        if !enabled { fadeTimer?.invalidate() }
        player.volume = volumeScale
    }

    /// Set when a video started with `loop: false` reaches its end.
    @Published private(set) var finishedGameID: UUID?
    private var endObserver: NSObjectProtocol?

    /// Plays a game's video. Previews loop; trailers (`loop: false`) play once and report the end.
    func play(_ url: URL, for gameID: UUID, loop: Bool = true) {
        if currentGameID == gameID, currentURL == url {
            if !isSuspended { player.play() }
            return
        }
        stop()
        currentGameID = gameID
        currentURL = url
        // A trailer and a theme song never play together.
        if Thread.isMainThread {
            MainActor.assumeIsolated { ThemePlayer.shared.stop() }
        } else {
            Task { @MainActor in ThemePlayer.shared.stop() }
        }

        let item = AVPlayerItem(asset: AVURLAsset(url: url))
        // Previews sit behind the UI, so 720p is plenty and saves data and decoding power.
        item.preferredPeakBitRate = 6_000_000
        item.preferredMaximumResolution = CGSize(width: 1920, height: 1080)
        // Start as soon as anything is decoded: local files immediately, streams with a short buffer.
        item.preferredForwardBufferDuration = url.isFileURL ? 0 : 2
        player.automaticallyWaitsToMinimizeStalling = !url.isFileURL
        player.volume = soundEnabled ? 0 : volumeScale
        if loop {
            looper = AVPlayerLooper(player: player, templateItem: item)
        } else {
            player.insert(item, after: nil)
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                                 object: item, queue: .main) { [weak self] _ in
                guard let self, self.currentGameID == gameID else { return }
                self.finishedGameID = gameID
            }
        }

        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            guard player.timeControlStatus == .playing else { return }
            DispatchQueue.main.async {
                guard let self, self.currentGameID == gameID, self.readyGameID != gameID else { return }
                self.readyGameID = gameID
                self.fadeInSound()
            }
        }
        if !isSuspended { player.play() }
    }

    /// Sound rises from silent to full over one second.
    private func fadeInSound() {
        fadeTimer?.invalidate()
        guard soundEnabled else {
            player.volume = volumeScale
            return
        }
        let start = Date()
        player.volume = 0
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            let progress = min(1, Date().timeIntervalSince(start) / 1.0)
            guard let self else { return }
            self.player.volume = Float(progress * progress) * self.volumeScale
            if progress >= 1 { timer.invalidate() }
        }
    }

    /// Stops unless this game is already the one playing.
    func stop(unless gameID: UUID) {
        if currentGameID != gameID { stop() }
    }

    func stop() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        if finishedGameID != nil { finishedGameID = nil }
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

    var isPlaying: Bool { player.rate != 0 }

    /// Pause and play from the full-screen player.
    func togglePause() {
        if player.rate == 0 {
            if !isSuspended { player.play() }
        } else {
            player.pause()
        }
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
    var gravity: AVLayerVideoGravity = .resizeAspectFill

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = gravity
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
        if view.playerLayer.videoGravity != gravity { view.playerLayer.videoGravity = gravity }
    }

    static func dismantleUIView(_ view: PlayerUIView, coordinator: ()) {
        view.playerLayer.player = nil
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// Plays the game's preview video, starting the moment the game is selected.
/// For your own videos the first frame shows instantly while the video loads.
struct VideoPreviewLayer: View {
    let game: Game
    var delay: Double = 0
    /// Changing this restarts the preview (for example after the detail screen closes).
    var token: Int = 0
    /// Dark fade for text on top; off when the caller draws its own.
    var showsGradient: Bool = true
    /// false plays the video once (trailer on the detail screen).
    var loop: Bool = true

    @ObservedObject private var preview = PreviewPlayer.shared
    @State private var poster: UIImage?

    var body: some View {
        let showing = preview.readyGameID == game.uuid

        ZStack {
            if let poster, !showing {
                Color.clear
                    .overlay { Image(uiImage: poster).resizable().scaledToFill() }
                    .clipped()
            }
            if showing {
                PlayerLayerView(player: preview.player)
                    .transition(.opacity)
            }
            if (showing || poster != nil) && showsGradient {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.85), location: 0),
                    .init(color: .black.opacity(0.35), location: 0.4),
                    .init(color: .black.opacity(0.1), location: 0.7),
                    .init(color: .black.opacity(0.45), location: 1),
                ], startPoint: .bottom, endPoint: .top)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: showing)
        .allowsHitTesting(false)
        .task(id: "\(game.uuid.uuidString)-\(token)") {
            let player = PreviewPlayer.shared
            player.stop(unless: game.uuid)
            poster = nil
            guard let url = game.videoURL else {
                player.stop()
                return
            }
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
            }
            player.play(url, for: game.uuid, loop: loop)
            if url.isFileURL {
                let frame = await MediaStore.posterFrame(for: url)
                if !Task.isCancelled { poster = frame }
            }
        }
    }
}
