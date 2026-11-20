import SwiftUI
import WebKit

/// Plays a YouTube trailer in YouTube's own embedded player (privacy-enhanced mode).
/// YouTube decides whether to show ads; IG Arcade doesn't remove them.
struct YouTubePlayerView: UIViewRepresentable {
    let videoID: String
    var autoplay: Bool = true
    var muted: Bool = false
    var showsControls: Bool = true

    func makeUIView(context: Context) -> WKWebView {
        // A trailer and a theme song never play together.
        ThemePlayer.shared.stop()
        PreviewPlayer.shared.stop()
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        load(into: view)
        context.coordinator.loadedID = videoID
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.loadedID != videoID else { return }
        context.coordinator.loadedID = videoID
        load(into: view)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        // Stops the sound straight away when the player closes.
        view.loadHTMLString("", baseURL: nil)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loadedID = ""
    }

    private func load(into view: WKWebView) {
        let id = videoID.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let origin = "https://igarcade.app"
        let parameters = [
            "autoplay=\(autoplay ? 1 : 0)", "mute=\(muted ? 1 : 0)", "playsinline=1",
            "controls=\(showsControls ? 1 : 0)", "rel=0", "modestbranding=1", "iv_load_policy=3",
            "origin=\(origin)",
        ].joined(separator: "&")
        // YouTube needs a page with a referrer around the player, so it gets a tiny page of its own.
        let html = """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;padding:0;background:#000;height:100%;overflow:hidden}
        iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style>
        </head><body>
        <iframe src="https://www.youtube-nocookie.com/embed/\(id)?\(parameters)"
          allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
          referrerpolicy="strict-origin-when-cross-origin" allowfullscreen></iframe>
        </body></html>
        """
        view.loadHTMLString(html, baseURL: URL(string: origin))
    }
}
