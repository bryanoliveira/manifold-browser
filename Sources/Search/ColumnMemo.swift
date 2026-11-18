import Foundation

// Manifold: the column's lists worked out once per change, not once per
// question. Drawing the column asks for the squares, the pinned rows, the
// tabs on show and each group's tabs again and again, and every answer
// walked the whole row: in a space of 1,700 tabs, coming back to it spent
// most of its time there (Browser.grouping, visibleTabs, squarePins, Tab.pin's
// getter). Firefox and Zen lay out only what changed; here the answers are
// kept until anything they are made of changes.
//
// What they are made of: the row (Browser.tabs), its groups, its pairs, the
// tab in front (activeID), a tab's pin, row or group, and the settings that
// change the drawing (pinned rows, groups, Split View). Browser.active is
// kept the same way: found by walking the row, and asked for everywhere. Each of those says so
// (`changed`), and the kept answers go. Each pass of the run loop starts
// afresh too, so whatever this list misses is never older than one pass.
//
// Settings: `manifold.columnMemo`, on unless turned off; off in a test run
// unless a test turns it on, so upstream's tests read the row as upstream
// works it out.

@MainActor
enum ColumnMemo {
    /// Changed anything a kept answer depends on.
    private static var generation = 0
    private static var kept: [ObjectIdentifier: Entry] = [:]
    private static var watching = false

    private final class Entry {
        weak var browser: Browser?
        let generation: Int
        let settings: [Bool]
        var squarePins: [Tab]?
        var listedPins: [Tab]?
        var displayed: [Tab]?
        var grouping: [UUID?: [Tab]]?
        var loose: [Tab]?
        var order: [Tab.ID]?
        var active: Tab??
        var visible: [String: [Tab]] = [:]
        init(_ browser: Browser, generation: Int, settings: [Bool]) {
            self.browser = browser
            self.generation = generation
            self.settings = settings
        }
    }

    nonisolated static let key = "manifold.columnMemo"
    static var on: Bool { Store.settings.object(forKey: key) as? Bool ?? !Store.testing }

    /// Something a kept answer is made of changed: every window's answers go.
    static func changed() {
        generation &+= 1
        QuietMargins.used()  // the column is about to change
    }

    private static func entry(_ browser: Browser) -> Entry {
        if !watching {
            watching = true
            // Every pass of the run loop starts afresh.
            let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, 0) { _, _ in
                MainActor.assumeIsolated { generation &+= 1 }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        let prefs = browser.prefs
        let settings = [prefs.showsPinRows, prefs.usesTabGroups, prefs.splitView]
        let id = ObjectIdentifier(browser)
        if let entry = kept[id], entry.browser === browser, entry.generation == generation, entry.settings == settings {
            return entry
        }
        if kept.count > 16 { kept = kept.filter { $0.value.browser != nil } }
        let entry = Entry(browser, generation: generation, settings: settings)
        kept[id] = entry
        return entry
    }

    static func squarePins(_ browser: Browser, _ work: () -> [Tab]) -> [Tab] {
        guard on else { return work() }
        let entry = entry(browser)
        if let kept = entry.squarePins { return kept }
        let made = work()
        entry.squarePins = made
        return made
    }

    static func listedPins(_ browser: Browser, _ work: () -> [Tab]) -> [Tab] {
        guard on else { return work() }
        let entry = entry(browser)
        if let kept = entry.listedPins { return kept }
        let made = work()
        entry.listedPins = made
        return made
    }

    static func displayed(_ browser: Browser, _ work: () -> [Tab]) -> [Tab] {
        guard on else { return work() }
        let entry = entry(browser)
        if let kept = entry.displayed { return kept }
        let made = work()
        entry.displayed = made
        return made
    }

    /// The row's loose tabs by the group each is shown in (Browser.grouping
    /// of the whole row).
    static func grouping(_ browser: Browser, _ work: () -> [UUID?: [Tab]]) -> [UUID?: [Tab]] {
        guard on else { return work() }
        let entry = entry(browser)
        if let kept = entry.grouping { return kept }
        let made = work()
        entry.grouping = made
        return made
    }

    /// The tabs on show in no group and not pinned (the column's `looseTabs`).
    static func loose(_ browser: Browser, _ work: () -> [Tab]) -> [Tab] {
        guard on else { return work() }
        let entry = entry(browser)
        if let kept = entry.loose { return kept }
        let made = work()
        entry.loose = made
        return made
    }

    /// A group's tabs on show (Browser.visibleTabs(in:)): all of them, or
    /// folded, the one in front if it is there. By the group and whether it
    /// is folded, as the group asked about is a copy.
    static func visible(_ browser: Browser, _ group: TabGroup, _ work: () -> [Tab]) -> [Tab] {
        guard on else { return work() }
        let entry = entry(browser)
        let key = group.id.uuidString + (group.collapsed ? "-" : "+")
        if let kept = entry.visible[key] { return kept }
        let made = work()
        entry.visible[key] = made
        return made
    }

    /// The tab in front (Browser.active), which the window, its menus and
    /// the column each look for many times a drawing.
    static func active(_ browser: Browser, _ work: () -> Tab?) -> Tab? {
        guard on else { return work() }
        let entry = entry(browser)
        if let kept = entry.active { return kept }
        let made = work()
        entry.active = .some(made)
        return made
    }

    /// The row's order, by id, for the column's animation of it.
    static func order(_ browser: Browser) -> [Tab.ID] {
        guard on else { return browser.tabs.map(\.id) }
        let entry = entry(browser)
        if let kept = entry.order { return kept }
        let made = browser.tabs.map(\.id)
        entry.order = made
        return made
    }
}
