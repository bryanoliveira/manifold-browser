import SwiftUI

// Manifold: a long row of tabs costs only what is on screen. The column draws
// its tabs in a plain stack, which builds, measures and lays out every row on
// every change: with 1,700 tabs in a space (a Zen space's pinned tabs brought
// in as tabs) selecting one held the main thread for 370 to 460 ms, against 8
// with 50 (Tests/many_tabs.py). Past `lazyAbove` rows the stack is lazy, and
// only the rows in sight are made, as Zen and Firefox lay out only the tabs
// that show (a collapsed folder's are out of layout). Below it the plain stack
// stays, so a short row animates as upstream's does.

enum LongLists {
    static let lazyAbove = 100
}

struct MaybeLazyVStack<Content: View>: View {
    let count: Int
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if count > LongLists.lazyAbove {
            LazyVStack(spacing: spacing, content: content)
        } else {
            VStack(spacing: spacing, content: content)
        }
    }
}
