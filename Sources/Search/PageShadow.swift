import SwiftUI

// Manifold: with the page edge to edge (Settings › Tabs › Layout, cards off),
// upstream draws a hairline between the column and the page. On a column of
// glass or a space's colour that light line reads as a white border. Here the
// page casts a soft shadow into the column instead: darkest at the column's
// inner edge, gone 10 points in, a little stronger in dark mode, where a
// shadow on a dark ground needs more to be seen. A test run keeps upstream's
// hairline.
//
// The side panel beside the page, edge to edge, is set off by upstream's
// hairline too: near white in light mode, a white border beside a dark page
// or panel. Here it is a seam of shadow instead (PageShadow.Seam), a soft
// grey between white pages and lost between dark ones.

struct PageShadow: View {
    /// The column's side that touches the page.
    let edge: Alignment
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Upstream's hairline in a test run, whose pictures of the column
        // count its pixels up to there.
        if Store.testing { Rectangle().fill(Palette.hairline).frame(width: 1) } else { shadow }
    }

    /// The line between the page and the side panel, edge to edge
    /// (SidePanel.swift), in place of upstream's hairline.
    struct Seam: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            Rectangle().fill(Store.testing ? Palette.hairline : .black.opacity(scheme == .dark ? 0.45 : 0.12))
        }
    }

    private var shadow: some View {
        let dark = scheme == .dark
        return LinearGradient(colors: [.black.opacity(dark ? 0.32 : 0.10), .black.opacity(dark ? 0.12 : 0.035), .clear],
                       startPoint: edge == .trailing ? .trailing : .leading,
                       endPoint: edge == .trailing ? .leading : .trailing)
            .frame(width: 10)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
