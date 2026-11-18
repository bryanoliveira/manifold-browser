import Foundation

// Manifold: the New Tab row stands for the empty tab, as Arc's and Zen's do.
// With new tabs at the top of the column, an empty tab has no row of its
// own: the New Tab row is its row. On the empty tab, that row is lit and
// takes what you type, as the tab's own row would. It has no cross and
// can't be carried. What you type there opens in the tab, which then gets
// a row of its own, first under the New Tab row. ⌘W on it, with no other
// tab to go to, leaves it where it is: upstream closed the window then.
//
// Settings › Tabs › The New Tab row is the new tab; on by default
// (ManifoldDefaults.swift), and off in a test run, so upstream's tests see
// upstream's rows.

@MainActor
enum NewTabRow {
    nonisolated static let key = "manifold.newTabRow"

    /// On, in the column with titles, with new tabs at the top.
    static func on(_ browser: Browser) -> Bool {
        let prefs = browser.prefs
        return Store.settings.bool(forKey: key) && prefs.sidebar && !prefs.iconColumn && prefs.newTabPlace == .top
    }

    /// An empty tab the New Tab row stands for: in no group and no pair,
    /// not pinned, not private, not a script's.
    static func standsFor(_ tab: Tab, in browser: Browser) -> Bool {
        on(browser) && tab.isBlank && tab.pin == nil && !tab.shy && !tab.bench
            && browser.split(for: tab) == nil
            && !(browser.prefs.usesTabGroups && browser.group(of: tab) != nil)
    }

    /// The column's tabs in no group, without those the row stands for.
    static func rows(_ loose: [Tab], in browser: Browser) -> [Tab] {
        guard on(browser) else { return loose }
        return loose.filter { !standsFor($0, in: browser) }
    }

    /// The empty tab in front, drawn as the New Tab row; nil when the row
    /// is the button that makes one.
    static func lit(in browser: Browser) -> Tab? {
        guard let tab = browser.active, standsFor(tab, in: browser) else { return nil }
        return tab
    }

    /// Browser.close: true when closing `tab` is to leave it be, as the
    /// New Tab row with no other tab beside it, which upstream answered by
    /// closing the window.
    static func keeps(_ tab: Tab, in browser: Browser) -> Bool {
        guard standsFor(tab, in: browser) else { return false }
        if browser.tabs.contains(where: { $0.id != tab.id && $0.pin == nil }) { return false }
        tab.draft = ""
        browser.typed = ""
        return true
    }
}

extension NewTabRow {
    /// A place among the rows drawn, as a place among all the tabs in no
    /// group, the empty ones the row stands for counted: where upstream's
    /// moves count from. Past the last row drawn, the end.
    static func place(_ at: Int, drawn: [Tab], all: [Tab]) -> Int {
        guard drawn.count != all.count else { return at }
        guard drawn.indices.contains(at) else { return all.count }
        return all.firstIndex { $0.id == drawn[at].id } ?? at
    }

    /// The same, worked out from the browser, for a pin let go among the
    /// rows (PickedActions.landPicked).
    static func place(_ at: Int, in browser: Browser) -> Int {
        guard on(browser) else { return at }
        let all = browser.displayedTabs.filter { $0.pin == nil && (!browser.prefs.usesTabGroups || browser.group(of: $0) == nil) }
        return place(at, drawn: rows(all, in: browser), all: all)
    }
}
