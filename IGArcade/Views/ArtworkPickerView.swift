import SwiftUI
import UIKit
import WebKit

/// Gallery of covers, box art, banners and screenshots found online. Tap one to use it.
/// Google, Bing, DuckDuckGo and nintendo.com open in a small browser where tapping a picture uses it.
struct ArtworkPickerView: View {
    enum Target: String, Identifiable {
        case cover, background
        var id: String { rawValue }
    }

    let name: String
    let platform: String
    let target: Target
    let onPick: (Data) -> Void
    var onSkip: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.sourceAppStore) private var includeAppStore = false

    @State private var query: String
    @State private var results: [ArtworkCandidate] = []
    @State private var isLoading = false
    @State private var failed: Set<String> = []
    @State private var sourceFilter: String?
    @State private var picking: String?
    @State private var message: String?
    @State private var web: WebImageSearch.Engine?
    @State private var sizes: [String: CGSize] = [:]
    @State private var sharpOnly = true

    init(name: String, platform: String, target: Target, onPick: @escaping (Data) -> Void,
         onSkip: (() -> Void)? = nil) {
        self.onSkip = onSkip
        self.name = name
        self.platform = platform
        self.target = target
        self.onPick = onPick
        _query = State(initialValue: name)
    }

    private var preferredShape: ArtworkCandidate.Shape { target == .cover ? .tall : .wide }

    private var minimumSide: CGFloat {
        target == .background ? ImageQuality.minimumBackground : ImageQuality.minimumCover
    }

    private func isSmall(_ candidate: ArtworkCandidate) -> Bool {
        guard let size = sizes[candidate.url] else { return false }
        return max(size.width, size.height) < minimumSide
    }

    private var hiddenSmall: Int {
        sharpOnly ? results.filter { !failed.contains($0.url) && isSmall($0) }.count : 0
    }

    private var visible: [ArtworkCandidate] {
        results.filter {
            !failed.contains($0.url) && (sourceFilter == nil || $0.source == sourceFilter) && !(sharpOnly && isSmall($0))
        }
    }

    private var best: [ArtworkCandidate] { visible.filter { $0.shape == preferredShape } }
    private var others: [ArtworkCandidate] { visible.filter { $0.shape != preferredShape } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    searchBar
                    webRow
                    sourceChips
                    Toggle(isOn: $sharpOnly) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sharp images only").font(.subheadline.weight(.semibold))
                            Text(hiddenSmall > 0
                                 ? "\(hiddenSmall.counted("small image")) hidden (under \(Int(minimumSide)) px)."
                                 : "Hides images under \(Int(minimumSide)) px, so nothing looks blurry.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    if isLoading && visible.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Searching Steam, Nintendo, Wikipedia and more…").foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 160)
                    } else if !isLoading && visible.isEmpty {
                        ContentUnavailableView("No images found",
                                               systemImage: "photo.on.rectangle.angled",
                                               description: Text("Try a shorter or different name, or search the web above."))
                    }
                    if !best.isEmpty {
                        section(target == .cover ? "Covers" : "Backgrounds", items: best, shape: preferredShape)
                    }
                    if !others.isEmpty {
                        section("Other images", items: others, shape: nil)
                    }
                }
                .padding(20)
            }
            .navigationTitle(target == .cover ? "Find cover" : "Find background image")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if let onSkip {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Skip") {
                            onSkip()
                            dismiss()
                        }
                    }
                }
            }
            .navigationDestination(item: $web) { engine in
                WebImageSearch(engine: engine,
                               query: query.trimmed + (target == .cover ? " cover art" : " wallpaper")) { data in
                    use(data)
                }
            }
        }
        .task { await load() }
    }

    // MARK: - Parts

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Game name", text: $query)
                .textInputAutocapitalization(.words)
                .submitLabel(.search)
                .onSubmit { Task { await load() } }
            if isLoading { ProgressView() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var webRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Search the web")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(WebImageSearch.Engine.allCases) { engine in
                        Button {
                            web = engine
                        } label: {
                            Label(engine.title, systemImage: engine.icon)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(.white.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var sourceChips: some View {
        let counts = Dictionary(grouping: results.filter { !failed.contains($0.url) }, by: \.source).mapValues(\.count)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", count: counts.values.reduce(0, +), selected: sourceFilter == nil) { sourceFilter = nil }
                ForEach(ArtworkFinder.sources.filter { counts[$0] != nil }, id: \.self) { source in
                    chip(source, count: counts[source] ?? 0, selected: sourceFilter == source) {
                        sourceFilter = sourceFilter == source ? nil : source
                    }
                }
            }
        }
    }

    private func chip(_ title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)").foregroundStyle(.secondary)
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.white.opacity(selected ? 0.24 : 0.07), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0.35 : 0.1)))
        }
        .buttonStyle(.plain)
    }

    private func section(_ title: String, items: [ArtworkCandidate], shape: ArtworkCandidate.Shape?) -> some View {
        let minimum: CGFloat = shape == .tall ? 130 : (shape == .wide ? 260 : 180)
        return VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 12)], spacing: 12) {
                ForEach(items) { candidate in
                    Button {
                        pick(candidate)
                    } label: {
                        ArtworkTile(candidate: candidate, isPicking: picking == candidate.url,
                                    size: sizes[candidate.url], minimumSide: minimumSide,
                                    onSize: { sizes[candidate.url] = $0 }) {
                            failed.insert(candidate.url)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(picking != nil)
                }
            }
        }
    }

    // MARK: - Actions

    private func load() async {
        let text = query.trimmed
        guard !text.isEmpty else { return }
        isLoading = true
        message = nil
        failed = []
        sourceFilter = nil
        results = await ArtworkFinder.search(name: text, platform: platform, includeAppStore: includeAppStore)
        isLoading = false
    }

    private func pick(_ candidate: ArtworkCandidate) {
        picking = candidate.url
        message = nil
        Task {
            if let data = await ArtworkFinder.download(candidate.url, fallback: candidate.fallbackURL),
               UIImage(data: data) != nil {
                use(data)
            } else {
                message = "That image couldn't be downloaded. Try another one."
            }
            picking = nil
        }
    }

    private func use(_ data: Data) {
        onPick(data)
        dismiss()
    }
}

/// One image in the gallery; reports when it can't be loaded so it can be hidden.
private struct ArtworkTile: View {
    let candidate: ArtworkCandidate
    let isPicking: Bool
    var size: CGSize?
    var minimumSide: CGFloat = 800
    var onSize: (CGSize) -> Void = { _ in }
    let onFail: () -> Void

    @State private var image: UIImage?

    private var ratio: CGFloat {
        switch candidate.shape {
        case .tall: return 2 / 3
        case .square: return 1
        case .wide: return 16 / 9
        }
    }

    var body: some View {
        Color.white.opacity(0.06)
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ProgressView()
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(candidate.source.uppercased())
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.white.opacity(0.75))
                    Text(candidate.label)
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            }
            .overlay(alignment: .topTrailing) {
                if let size {
                    let sharp = max(size.width, size.height) >= minimumSide
                    Label(ImageQuality.label(for: size), systemImage: sharp ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(sharp ? Color.black.opacity(0.6) : Color.orange.opacity(0.85), in: Capsule())
                        .padding(6)
                }
            }
            .overlay {
                if isPicking {
                    ZStack {
                        Color.black.opacity(0.5)
                        ProgressView().tint(.white)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.1)))
            .contentShape(Rectangle())
            .task(id: candidate.url) {
                var loaded = await MediaStore.remoteImage(candidate.url, maxPixel: 700, persist: false)
                var source = candidate.url
                if loaded == nil, let fallback = candidate.fallbackURL {
                    loaded = await MediaStore.remoteImage(fallback, maxPixel: 700, persist: false)
                    source = fallback
                }
                guard !Task.isCancelled else { return }
                if let loaded {
                    image = loaded
                    if let pixels = MediaStore.remotePixelSize(source) { onSize(pixels) }
                } else {
                    onFail()
                }
            }
    }
}

// MARK: - Web search

/// A small browser for Google, Bing, DuckDuckGo or nintendo.com. Tap any picture, then "Use this image".
struct WebImageSearch: View {
    enum Engine: String, CaseIterable, Identifiable, Hashable {
        case google, bing, duckduckgo, nintendo
        var id: String { rawValue }

        var title: String {
            switch self {
            case .google: return "Google"
            case .bing: return "Bing"
            case .duckduckgo: return "DuckDuckGo"
            case .nintendo: return "Nintendo.com"
            }
        }

        var icon: String {
            switch self {
            case .google: return "magnifyingglass"
            case .bing: return "magnifyingglass.circle"
            case .duckduckgo: return "shield.lefthalf.filled"
            case .nintendo: return "gamecontroller.fill"
            }
        }

        func url(for query: String) -> URL? {
            let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
            switch self {
            case .google: return URL(string: "https://www.google.com/search?tbm=isch&q=\(q)")
            case .bing: return URL(string: "https://www.bing.com/images/search?q=\(q)")
            case .duckduckgo: return URL(string: "https://duckduckgo.com/?q=\(q)&iax=images&ia=images")
            case .nintendo:
                // Nintendo's own site: search the game name only.
                let name = query.replacingOccurrences(of: " cover art", with: "").replacingOccurrences(of: " wallpaper", with: "")
                let n = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
                return URL(string: "https://www.nintendo.com/us/search/#q=\(n)&p=1&cat=gme&sort=df")
            }
        }
    }

    let engine: Engine
    let query: String
    let onUse: (Data) -> Void

    @State private var tapped: WebPicture?
    @State private var preview: UIImage?
    @State private var previewData: Data?
    @State private var isLoading = false
    @State private var failedMessage: String?

    var body: some View {
        WebImageView(url: engine.url(for: query)) { picture in
            tapped = picture
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle(engine.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .task(id: tapped?.src) { await loadPreview() }
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08))
                if let preview {
                    Image(uiImage: preview).resizable().scaledToFill()
                } else if isLoading {
                    ProgressView()
                } else {
                    Image(systemName: "hand.tap").foregroundStyle(.secondary)
                }
            }
            .frame(width: 84, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                if let preview {
                    Text("\(Int(preview.size.width * preview.scale)) × \(Int(preview.size.height * preview.scale))")
                        .font(.subheadline.weight(.semibold))
                    Text(preview.size.width * preview.scale < 500
                         ? "Small. Open the picture first and tap the big version."
                         : "Looks good.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(failedMessage ?? "Tap a picture to choose it")
                        .font(.subheadline.weight(.semibold))
                    Text("For full size, open a result and tap the big picture.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                if let previewData { onUse(previewData) }
            } label: {
                Text("Use this image").fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .disabled(previewData == nil)
        }
        .padding(14)
        .background(.ultraThinMaterial)
    }

    private func loadPreview() async {
        guard let src = tapped?.src else { return }
        isLoading = true
        failedMessage = nil
        preview = nil
        previewData = nil
        let data = await ArtworkFinder.download(src)
        guard !Task.isCancelled else { return }
        if let data, let image = UIImage(data: data) {
            preview = image
            previewData = data
        } else {
            failedMessage = "That picture can't be used. Try another."
        }
        isLoading = false
    }
}

struct WebPicture: Equatable {
    let src: String
}

/// WKWebView that reports the picture under every tap (without blocking the page's own clicks).
private struct WebImageView: UIViewRepresentable {
    let url: URL?
    let onTap: (WebPicture) -> Void

    private static let script = """
    (function () {
      function report(e) {
        var src = null, el = e.target;
        for (var i = 0; el && i < 4 && !src; i++, el = el.parentElement) {
          if (el.tagName === 'IMG') { src = el.currentSrc || el.src; break; }
          var bg = window.getComputedStyle(el).backgroundImage;
          if (bg && bg.indexOf('url(') === 0) { src = bg.slice(4, -1).replace(/["']/g, ''); }
        }
        if (!src && document.elementsFromPoint) {
          var hits = document.elementsFromPoint(e.clientX, e.clientY);
          for (var j = 0; j < hits.length; j++) {
            if (hits[j].tagName === 'IMG') { src = hits[j].currentSrc || hits[j].src; break; }
          }
        }
        if (src) { window.webkit.messageHandlers.picture.postMessage(src); }
      }
      document.addEventListener('click', report, true);
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        controller.add(context.coordinator, name: "picture")
        configuration.userContentController = controller
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = .black
        if let url { view.load(URLRequest(url: url)) }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onTap = onTap
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "picture")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var onTap: (WebPicture) -> Void
        init(onTap: @escaping (WebPicture) -> Void) { self.onTap = onTap }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let src = message.body as? String, !src.isEmpty else { return }
            onTap(WebPicture(src: src))
        }
    }
}
