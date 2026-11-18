import Foundation

// Manifold: closing the tab you're on, with no tab it came from to go back
// to, lands on a new tab rather than on its neighbour. The neighbour is
// whatever happened to sit beside it in the row: a page you weren't reading,
// which wakes and loads for nothing. Arc and Zen leave you on a new tab there.
//
// Where you go, in order:
// - the other half of its Split View, as upstream does;
// - the tab before it, when upstream would go there: Settings › Tabs ›
//   Closing a tab goes back to the one before, or one of Manifold's own pages
//   (History, Settings), or a page a link opened, while its page is the tab
//   you were on before;
// - the tab whose link opened it, wherever it is in the row (here, not
//   upstream);
// - a new tab, as ⌘T makes one (here, not upstream). With the New Tab row,
//   that row lights up. Not for an empty tab closed: it was the new tab, and
//   another would only take its place, so its neighbour it is.
//
// Settings › Tabs › Closing a tab with nothing to go back to opens a new tab;
// on by default (ManifoldDefaults.swift), off in a test run, so upstream's
// tests see upstream's neighbour.

@MainActor
enum CloseToNewTab {
    nonisolated static let key = "manifold.closeToNewTab"

    static var on: Bool { Store.settings.bool(forKey: key) }

    /// Browser.close, the tab you were on just closed and taken out of the
    /// row: where to go when upstream has no tab to go back to (`before`).
    /// The tab its link came from, if it is still in the row; nil for a new
    /// tab, which `land` then makes.
    static func ancestor(of closed: Tab, in browser: Browser) -> Tab? {
        guard on, let opener = closed.opener else { return nil }
        return browser.tabs.first { $0.id == opener && browser.standsInRow($0) }
    }

    /// Browser.close: go to `next`, or with nothing to go back to, to a new
    /// tab. Off, or `closed` was itself empty, upstream's neighbour.
    static func land(_ next: Tab?, neighbour: Tab, closed: Tab, in browser: Browser) {
        if let next { browser.select(next); return }
        guard on, !closed.isBlank else { browser.select(neighbour); return }
        browser.newTab()
    }
}
