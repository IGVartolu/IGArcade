import SwiftUI

/// Measures the window and scales the whole interface to it: bigger covers, buttons and text
/// on an external display (USB-C, extended mode / Stage Manager), smaller in a small window.
/// A standard iPad (about 1194 × 834 points, either orientation) stays at 1×.
struct ScaledWindow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geo in
            // The whole window, safe areas included: the status bar showing or hiding (Settings,
            // Control Center) must not change the scale. If it did, the screen would be rebuilt,
            // Settings would close, and the status bar change would start it all over again.
            let insets = geo.safeAreaInsets
            let window = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                                height: geo.size.height + insets.top + insets.bottom)
            let scale = Self.scale(for: window)
            content()
                .environment(\.uiScale, scale)
                .modifier(TextSizeForScale(scale: scale))
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea(.keyboard)
    }

    /// Long side compared with 1194, short side with 834; the smaller ratio wins so nothing overflows.
    static func scale(for size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let long = max(size.width, size.height)
        let short = min(size.width, size.height)
        let ratio = min(long / 1194, short / 834)
        // Round to steps so tiny window changes don't keep re-laying out the screen.
        let stepped = (ratio * 20).rounded() / 20
        return min(max(stepped, 0.75), 1.7)
    }
}

/// Text styles (headline, body…) grow and shrink with the window as well.
/// Around 1× the text size from iPad Settings is left alone.
private struct TextSizeForScale: ViewModifier {
    let scale: CGFloat

    /// Changes the environment only, never the view tree: an if/else here would rebuild
    /// the whole app (and close anything open) each time the scale crossed a step.
    func body(content: Content) -> some View {
        content.transformEnvironment(\.dynamicTypeSize) { size in
            if let textSize { size = textSize }
        }
    }

    private var textSize: DynamicTypeSize? {
        switch scale {
        case ..<0.85: return .medium
        case ..<1.12: return nil
        case ..<1.3: return .xLarge
        case ..<1.5: return .xxLarge
        default: return .xxxLarge
        }
    }
}
