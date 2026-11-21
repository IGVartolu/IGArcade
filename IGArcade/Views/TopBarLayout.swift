import SwiftUI

/// Sizes for the home screen's top bar, portrait and landscape.
/// Order from big to small: tabs, filter chips, clock.
struct TopBarMetrics {
    let landscape: Bool
    var scale: CGFloat = 1
    var tabFont: CGFloat { (landscape ? 19 : 17) * scale }
    var tabHeight: CGFloat { (landscape ? 50 : 44) * scale }
    var button: CGFloat { (landscape ? 52 : 44) * scale }
    var buttonIcon: CGFloat { (landscape ? 22 : 19) * scale }
    var statusFont: CGFloat { (landscape ? 16 : 15) * scale }
}

enum TopBarRole { case leading, center, status, trailing }

struct TopBarRoleKey: LayoutValueKey {
    static let defaultValue = TopBarRole.leading
}

/// Logo on the left, buttons on the right, the tabs exactly in the middle of the screen,
/// and the clock centred in the space between the tabs (or the logo) and the buttons.
/// Its ideal width is what all of that needs, so ViewThatFits can fall back to a two-row bar.
struct TopBarLayout: Layout {
    var spacing: CGFloat = 16
    /// true: tabs in the middle of the screen. false: tabs right after the logo.
    var centered: Bool = true

    private func subview(_ role: TopBarRole, in subviews: Subviews) -> LayoutSubview? {
        subviews.first { $0[TopBarRoleKey.self] == role }
    }

    private func idealWidth(_ view: LayoutSubview?) -> CGFloat {
        view?.sizeThatFits(.unspecified).width ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let leading = idealWidth(subview(.leading, in: subviews))
        let center = idealWidth(subview(.center, in: subviews))
        let status = idealWidth(subview(.status, in: subviews))
        let trailing = idealWidth(subview(.trailing, in: subviews))
        let right = trailing + (status > 0 ? status + spacing * 2 : 0)
        let needed: CGFloat
        if center > 0 {
            needed = centered
                ? center + 2 * max(leading, right) + 2 * spacing
                : leading + center + right + 2.5 * spacing
        } else {
            needed = leading + right + spacing
        }
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        if let width = proposal.width, width.isFinite { return CGSize(width: width, height: height) }
        return CGSize(width: needed, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let midY = bounds.midY
        let centerView = subview(.center, in: subviews)
        let statusView = subview(.status, in: subviews)
        let trailingView = subview(.trailing, in: subviews)
        let center = idealWidth(centerView)
        let status = idealWidth(statusView)
        let trailing = idealWidth(trailingView)

        trailingView?.place(at: CGPoint(x: bounds.maxX, y: midY), anchor: .trailing, proposal: .unspecified)

        // The logo gets what's left, so a long title shrinks instead of overlapping.
        let right = trailing + (status > 0 ? status + spacing * 2 : 0)
        let logoRoom: CGFloat
        if center > 0 {
            logoRoom = centered ? (bounds.width - center) / 2 - spacing : bounds.width - center - right - 2.5 * spacing
        } else {
            logoRoom = bounds.width - right - spacing
        }
        var logoWidth: CGFloat = 0
        if let leadingView = subview(.leading, in: subviews) {
            let room = max(0, logoRoom)
            logoWidth = min(leadingView.sizeThatFits(ProposedViewSize(width: room, height: nil)).width, room)
            leadingView.place(at: CGPoint(x: bounds.minX, y: midY), anchor: .leading,
                              proposal: ProposedViewSize(width: room, height: nil))
        }

        var centerMaxX = bounds.minX + logoWidth
        if let centerView {
            if centered {
                centerView.place(at: CGPoint(x: bounds.midX, y: midY), anchor: .center, proposal: .unspecified)
                centerMaxX = bounds.midX + center / 2
            } else {
                let x = bounds.minX + logoWidth + spacing * 1.5
                centerView.place(at: CGPoint(x: x, y: midY), anchor: .leading, proposal: .unspecified)
                centerMaxX = x + center
            }
        }

        if let statusView {
            let left = centerMaxX
            let rightEdge = bounds.maxX - trailing
            var x = (left + rightEdge) / 2
            // Never closer than `spacing` to its neighbours.
            x = min(max(x, left + spacing + status / 2), rightEdge - spacing - status / 2)
            statusView.place(at: CGPoint(x: x, y: midY), anchor: .center, proposal: .unspecified)
        }
    }
}
