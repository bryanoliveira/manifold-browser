import SwiftUI

// Manifold: with the page edge to edge (Settings › Tabs › Layout, cards off),
// upstream draws a hairline between the column and the page. On a column of
// glass or a space's colour that light line reads as a white border. Here the
// page casts a soft shadow into the column instead: darkest at the column's
// inner edge, gone 10 points in, a little stronger in dark mode, where a
// shadow on a dark ground needs more to be seen.

struct PageShadow: View {
    /// The column's side that touches the page.
    let edge: Alignment
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        LinearGradient(colors: [.black.opacity(dark ? 0.32 : 0.10), .black.opacity(dark ? 0.12 : 0.035), .clear],
                       startPoint: edge == .trailing ? .trailing : .leading,
                       endPoint: edge == .trailing ? .leading : .trailing)
            .frame(width: 10)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
