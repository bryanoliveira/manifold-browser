import AppKit
import Combine
import WebKit

// Manifold: extensions see the pages that are open, in every space of a
// window.
//
// Upstream shows an extension the whole row of the space on screen, asleep
// tabs too. Two costs grew with that row.
// - Switching spaces swaps the row, so each extension was told that every tab
//   of the space left had closed and every tab of the space entered had
//   opened. With 10 extensions and a space of 1,700 tabs, one switch sent
//   about 17,000 events and held the window for 8 to 14 seconds
//   (`Tests/extension_spaces.py --measure`).
// - Each time an extension asks for tabs (tabs.query), WebKit checks every
//   tab of the window, and for each one asks for the window's whole list
//   again to find the active tab. The cost grows with the square of the row:
//   with 1,700 tabs and 10 extensions that ask on each page load, the window
//   stood still for seconds at every load.
//
// So the tabs an extension sees are the ones holding a page, the pins outside
// folders, and the one on screen, page or not, from every space of the
// window: in a space you use, a few dozen at most. A pin in a folder, which
// can be one of hundreds (GroupsAsFolders.swift), is shown while it holds a
// page, as any tab. A switch closes and opens nothing for them, as in
// Zen, where a workspace is shown or hidden: they hear only that another tab
// is active. A tab that sleeps is closed for them, and opened again when it
// wakes; it keeps its id. An extension asking for every tab doesn't see the
// sleeping ones, where Chrome lists them as discarded: a tab manager would
// miss them, which nothing else needs. Their pages hold nothing to run in.
//
// The spaces come in the order of the strip, each row in its own order, and
// each tab once (a pin several spaces share is where it first shows). What
// an extension does to a tab of a space not on screen:
//   - made active (tabs.update, tabs.highlight): its space comes on screen
//     with it in front (Browser.activateForExtension);
//   - closed: it leaves its space's row, as a tab left alone too long does
//     (Closing.swift); a pin is put down, as ⌘W puts one down;
//   - reloaded, sent to an address, slept: as on screen, in the background;
//   - moved, pinned, put in a group or out, or its group changed: refused,
//     since each of those is the row on screen's own work. A tab of the space
//     on screen moves only among that space's tabs.
//
// No tab is followed while no extension is loaded: no record of the rows, no
// watch on any tab. The first one that loads reads every window from
// WebKit's questions, and the record starts from what it was told.
//
// The setting `manifold.extensionSpaces`, on in Manifold (ManifoldDefaults),
// off in a test run, read at launch.

@MainActor
enum ExtensionSpaces {
    nonisolated static let key = "manifold.extensionSpaces"

    /// As it was when this run started: turned on or off mid-run, what WebKit
    /// was told of every window would have to be told again.
    static let on: Bool = Store.settings.bool(forKey: key)

    /// Whether a tab is shown to extensions at all (Extensions.seen).
    static var sees: (Tab) -> Bool = { _ in true }
    /// Told of every change, once an extension is loaded (Extensions.queueSpaces).
    static var heard: (() -> Void)?

    /// One window's tabs as extensions see them, with where each is.
    final class Listing {
        /// Every tab an extension let into private tabs sees.
        let tabs: [Tab]
        init(_ tabs: [Tab]) { self.tabs = tabs }
        /// Every tab one not let into private tabs sees.
        private(set) lazy var open: [Tab] = tabs.contains(where: \.shy) ? tabs.filter { !$0.shy } : tabs
        private lazy var places = Listing.places(tabs)
        private lazy var openPlaces = Listing.places(open)

        func tabs(privateToo: Bool) -> [Tab] { privateToo ? tabs : open }
        func index(of id: Tab.ID, privateToo: Bool) -> Int? { privateToo ? places[id] : openPlaces[id] }

        static func places(_ tabs: [Tab]) -> [Tab.ID: Int] {
            var out = [Tab.ID: Int](minimumCapacity: tabs.count)
            for (index, tab) in tabs.enumerated() { out[tab.id] = index }
            return out
        }
    }

    private final class Held {
        weak var browser: Browser?
        init(_ browser: Browser) { self.browser = browser }
    }

    // Worked out on the first question after a change, and kept until the
    // next. Changes come from the hooks: a window's row (Browser.tabs), its
    // parked rows (Browser.parked), its spaces, and the windows themselves.
    private static var known = false
    private static var listings: [ObjectIdentifier: Listing] = [:]
    /// The window each tab is in, for extensions.
    private static var homes: [Tab.ID: ObjectIdentifier] = [:]
    private static var browsers: [ObjectIdentifier: Held] = [:]
    /// The space whose row holds each tab, in its window.
    private static var spaceOf: [Tab.ID: UUID] = [:]
    private static var byID: [Tab.ID: Tab] = [:]

    /// A row changed somewhere. Kept cheap: this runs on every change of
    /// every row, extensions or not.
    static func changed() {
        guard on else { return }
        if known {
            known = false
            listings = [:]
            homes = [:]
            browsers = [:]
            spaceOf = [:]
            byID = [:]
        }
        heard?()
    }

    /// A window's rows, one per space: the strip's order, the space on
    /// screen's row where that space is. A row kept for a space the strip no
    /// longer has comes last, so its tabs aren't lost from sight meanwhile.
    static func rows(of window: Browser) -> [(space: UUID, tabs: [Tab])] {
        var out: [(UUID, [Tab])] = []
        var placed = Set<UUID>()
        if !window.spaces.contains(where: { $0.id == window.spaceID }) {
            placed.insert(window.spaceID)
            out.append((window.spaceID, window.tabs))
        }
        for space in window.spaces where placed.insert(space.id).inserted {
            out.append((space.id, space.id == window.spaceID ? window.tabs : window.parked[space.id]?.tabs ?? []))
        }
        for (id, row) in window.parked.sorted(by: { $0.key.uuidString < $1.key.uuidString }) where placed.insert(id).inserted {
            out.append((id, row.tabs))
        }
        return out
    }

    /// Every window's listing, worked out together: with One page in every
    /// window, two windows hold the same rows, and each tab is shown in one.
    /// The window showing it on screen has it; with none, the first window
    /// (the oldest) that holds it.
    private static func build() {
        guard !known else { return }
        known = true
        let windows = Browsers.all.filter { !$0.retired }
        let rows = windows.map { (ObjectIdentifier($0), self.rows(of: $0)) }
        for window in windows {
            let key = ObjectIdentifier(window)
            browsers[key] = Held(window)
            for tab in window.tabs where homes[tab.id] == nil { homes[tab.id] = key }
        }
        for (key, spaces) in rows {
            for (_, row) in spaces { for tab in row where homes[tab.id] == nil { homes[tab.id] = key } }
        }
        for (key, spaces) in rows { listings[key] = listing(spaces, in: key) }
    }

    private static func listing(_ spaces: [(space: UUID, tabs: [Tab])], in key: ObjectIdentifier) -> Listing {
        var list: [Tab] = []
        let window = browsers[key]?.browser
        let onScreen = window?.visibleTabIDs ?? []
        for (space, row) in spaces {
            for tab in row where homes[tab.id] == key && byID[tab.id] == nil {
                byID[tab.id] = tab
                spaceOf[tab.id] = space
                if sees(tab), shown(tab, onScreen: space == window?.spaceID && onScreen.contains(tab.id)) { list.append(tab) }
            }
        }
        return Listing(list)
    }

    /// Whether extensions are shown a tab: it holds a page, it is a pin
    /// outside any folder (the few pages you keep at hand), or it is on
    /// screen. A pin in a folder, which can be one of hundreds, is shown
    /// while it holds a page, as any tab.
    private static func shown(_ tab: Tab, onScreen: Bool) -> Bool {
        tab.built != nil || onScreen || (tab.pin != nil && tab.pinFolder == nil)
    }

    /// A window's tabs as extensions see them. A window not yet among
    /// Browsers.all (being made for windows.create) is worked out alone.
    static func listing(of browser: Browser) -> Listing {
        build()
        let key = ObjectIdentifier(browser)
        if let known = listings[key] { return known }
        let spaces = rows(of: browser)
        browsers[key] = Held(browser)
        for (_, row) in spaces { for tab in row where homes[tab.id] == nil { homes[tab.id] = key } }
        let made = listing(spaces, in: key)
        listings[key] = made
        return made
    }

    /// Every window's, oldest first.
    static var windows: [(browser: Browser, listing: Listing)] {
        build()
        return Browsers.all.filter { !$0.retired }.map { ($0, listing(of: $0)) }
    }

    /// The window a tab is in, for extensions (Extensions.browser(of:)).
    static func home(of tab: Tab) -> Browser? {
        build()
        return homes[tab.id].flatMap { browsers[$0]?.browser }
    }

    /// A tab of any window's rows, by its id.
    static func tab(_ id: Tab.ID) -> Tab? {
        build()
        return byID[id]
    }

    /// Whether extensions are shown the tab now (see `shown`).
    static func listed(_ tab: Tab) -> Bool {
        build()
        guard let key = homes[tab.id], let listing = listings[key] else { return false }
        return listing.index(of: tab.id, privateToo: true) != nil
    }

    /// The space whose row holds the tab, in the window extensions see it in.
    static func space(of tab: Tab) -> UUID? {
        build()
        return spaceOf[tab.id]
    }

    /// Whether the tab is in the row on screen of its window; always, with
    /// the setting off, where extensions see no other.
    static func shown(_ tab: Tab, in browser: Browser) -> Bool {
        !on || browser.tabs.contains { $0 === tab }
    }

    // MARK: - what an extension does to a tab of another space

    struct Refused: LocalizedError {
        let errorDescription: String?
        init(_ why: String) { errorDescription = why }
    }

    static let elsewhere = "That tab is in a space that isn't on screen."

    /// For what only the row on screen can do (see the top).
    static func requireShown(_ tab: Tab, in browser: Browser) throws {
        guard shown(tab, in: browser) else { throw Refused(elsewhere) }
    }

    /// Browser.activateForExtension: a tab of another space brings its space
    /// on screen first, as Zen does.
    static func bringSpace(of tab: Tab, in browser: Browser) {
        guard on, !shown(tab, in: browser), let space = space(of: tab) ?? parkedSpace(of: tab, in: browser),
              space != browser.spaceID else { return }
        browser.switchSpace(to: space)
    }

    private static func parkedSpace(of tab: Tab, in browser: Browser) -> UUID? {
        rows(of: browser).first { $0.space != browser.spaceID && $0.tabs.contains { $0 === tab } }?.space
    }

    /// An extension closing a tab of a space not on screen. True when done
    /// here; false leaves it to Browser.close, the tab being on screen.
    static func close(_ tab: Tab, in browser: Browser) -> Bool {
        guard on, !shown(tab, in: browser), let space = parkedSpace(of: tab, in: browser) else { return false }
        // A pin is put down, as ⌘W puts one down: its row keeps it.
        if tab.pin != nil {
            tab.rest(at: browser.prefs.pinsGoHome || browser.prefs.pinsPeek ? tab.home : nil)
            return true
        }
        // Out of the row in every window that holds it (One page in every
        // window), then closed, and the row written.
        for window in [browser] + SharedPages.holders(of: space, profile: browser.profileID, except: browser) {
            guard var row = window.parked[space], row.tabs.contains(where: { $0 === tab }) else { continue }
            row.tabs.removeAll { $0 === tab }
            row.splits = row.splits.filter { Browser.holds($0, in: row.tabs) }
            if row.active == tab.id { row.active = row.tabs.first { $0.pin == nil }?.id ?? row.tabs.first?.id }
            window.parked[space] = row
            if window === browser { window.writeSession(now: true, space: space, row: row) }
        }
        tab.close()
        return true
    }

    /// tabs.move: where in the row on screen the tab goes, as Browser.move
    /// takes it. Only among the tabs of its own space: an index past them
    /// stops at the space's first or last tab.
    static func place(for tab: Tab, at wanted: Int, among visible: [Tab], in browser: Browser) throws -> Int? {
        try requireShown(tab, in: browser)
        let here = Set(browser.tabs.map(\.id))
        guard let first = visible.firstIndex(where: { here.contains($0.id) }),
              let last = visible.lastIndex(where: { here.contains($0.id) }) else { return nil }
        let goal = wanted < 0 || wanted >= visible.count ? last : min(max(wanted, first), last)
        let target = visible[goal]
        return here.contains(target.id) ? browser.tabs.firstIndex { $0.id == target.id } : nil
    }

    // MARK: - groups

    /// The groups extensions are shown in a window: every space's that has a
    /// tab, in the spaces' order (ExtensionShims.listedGroups).
    static func groups(of browser: Browser) -> [TabGroup] {
        build()
        let key = ObjectIdentifier(browser)
        var out: [TabGroup] = []
        for (space, row) in rows(of: browser) {
            let kept = space == browser.spaceID ? browser.tabGroups : browser.parked[space]?.groups ?? []
            guard !kept.isEmpty else { continue }
            let used = Set(row.compactMap { $0.pin == nil && (homes[$0.id] ?? key) == key ? $0.groupID : nil })
            out += kept.filter { used.contains($0.id) }
        }
        return out
    }

    /// The group a tab is shown in, in whichever space's row it is
    /// (Browser.group(of:) knows only the row on screen's).
    static func group(of tab: Tab, in browser: Browser) -> UUID? {
        guard tab.pin == nil, let id = tab.groupID else { return nil }
        let space = space(of: tab) ?? browser.spaceID
        let kept = space == browser.spaceID ? browser.tabGroups : browser.parked[space]?.groups ?? []
        return kept.contains { $0.id == id } ? id : nil
    }
}

// MARK: - what WebKit is told

@available(macOS 15.4, *)
extension ExtensionSpaces {
    /// Whether the record is set aside: no extension loaded, so no row is
    /// recorded and no tab watched.
    static var resting = true
    /// A look at the rows is due on the next turn.
    static var queued = false
    /// The private tabs among those WebKit was last told of: an extension not
    /// let into them counted its indexes without them.
    static var recordedShy: Set<Tab.ID> = []
}

@available(macOS 15.4, *)
extension Extensions {
    /// The windows changed (attach, detach), and the first call sets up the
    /// hooks' answers.
    func spacesWindowsChanged() {
        guard ExtensionSpaces.on else { return }
        if ExtensionSpaces.heard == nil {
            ExtensionSpaces.sees = { [unowned self] in seen($0) }
            ExtensionSpaces.followed = { [unowned self] in followedWindows }
            ExtensionSpaces.heard = { [weak self] in self?.queueSpaces() }
        }
        ExtensionSpaces.changed()
    }

    /// A window's spaces reordered, added or removed.
    func followSpaces(_ browser: Browser) -> [AnyCancellable] {
        guard ExtensionSpaces.on else { return [] }
        return [browser.$spaces.dropFirst().sink { _ in ExtensionSpaces.changed() }]
    }

    private func queueSpaces() {
        guard !contexts.isEmpty, !ExtensionSpaces.queued else { return }
        ExtensionSpaces.queued = true
        DispatchQueue.main.async { [weak self] in
            guard ExtensionSpaces.queued else { return }
            self?.refreshSpaces()
        }
    }

    /// Before WebKit loads an extension, which reads every window and tab
    /// itself: the record brought up to what it will read, so nothing it
    /// learns there is told to it again.
    func spacesBeforeLoad() {
        guard ExtensionSpaces.on else { return }
        if ExtensionSpaces.resting { primeSpaces() } else if ExtensionSpaces.queued { refreshSpaces() }
    }

    /// The windows extensions are told of: the ones followed.
    private var followedWindows: [(browser: Browser, listing: ExtensionSpaces.Listing)] {
        ExtensionSpaces.windows.filter { following[ObjectIdentifier($0.browser)] != nil }
    }

    /// The record taken up again as it is, with nothing told: the first
    /// extension to load reads it all from the windows.
    private func primeSpaces() {
        let now = followedWindows
        orders = Dictionary(now.map { (ObjectIdentifier($0.browser), $0.listing.tabs.map(\.id)) }, uniquingKeysWith: { a, _ in a })
        ExtensionSpaces.recordedShy = Set(now.flatMap { $0.listing.tabs.filter(\.shy).map(\.id) })
        var live = aside
        for (_, listing) in now {
            for tab in listing.tabs {
                live.insert(tab.id)
                if watching[tab.id] == nil { watch(tab) }
            }
        }
        // Adapters of tabs closed while nothing was recorded.
        adapters = adapters.filter { live.contains($0.key) && $0.value.tab != nil }
        ExtensionSpaces.resting = false
        ExtensionSpaces.queued = false
    }

    /// The last extension unloaded: no record, no watching, until one loads.
    func restSpaces() {
        ExtensionSpaces.queued = false
        guard ExtensionSpaces.on, !ExtensionSpaces.resting else { return }
        orders = [:]
        ExtensionSpaces.recordedShy = []
        watching = watching.filter { aside.contains($0.key) }
        ExtensionSpaces.resting = true
    }

    /// What upstream's `follow` does for one window, for every window at
    /// once: what WebKit was last told against the windows now. A tab gone
    /// from every window is closed; one in another window than before has
    /// moved there; a new one is opened; one whose place changed among those
    /// that stayed has moved. A space switch changes none of these, and is
    /// one look through the lists. `closing`: a window going for good, whose
    /// tabs close with it.
    func refreshSpaces(closing: ObjectIdentifier? = nil) {
        ExtensionSpaces.queued = false
        guard !contexts.isEmpty else { return restSpaces() }
        if ExtensionSpaces.resting { return primeSpaces() }
        refreshKeptToSites(closing: closing)
        // The others: every extension not kept to its sites.
        let everywhere = contexts.values.filter { !ExtensionSpaces.keptToItsSites($0) }
        let now = followedWindows
        let same = now.count == orders.count && now.allSatisfy { browser, listing in
            guard let old = orders[ObjectIdentifier(browser)], old.count == listing.tabs.count else { return false }
            return zip(old, listing.tabs).allSatisfy { $0 == $1.id }
        }
        if same { return }

        var was: [Tab.ID: ObjectIdentifier] = [:]
        for (key, ids) in orders { for id in ids { was[id] = key } }
        var isNow: [Tab.ID: ObjectIdentifier] = [:]
        for (browser, listing) in now {
            let key = ObjectIdentifier(browser)
            for tab in listing.tabs { isNow[tab.id] = key }
        }
        let shyBefore = ExtensionSpaces.recordedShy
        func before(_ key: ObjectIdentifier, privateToo: Bool) -> [Tab.ID] {
            let ids = orders[key] ?? []
            return privateToo || shyBefore.isEmpty ? ids : ids.filter { !shyBefore.contains($0) }
        }
        var oldPlaces: [String: [Tab.ID: Int]] = [:]
        func oldPlace(of id: Tab.ID, in key: ObjectIdentifier, privateToo: Bool) -> Int? {
            let name = "\(key.hashValue) \(privateToo)"
            if oldPlaces[name] == nil {
                var places: [Tab.ID: Int] = [:]
                for (index, id) in before(key, privateToo: privateToo).enumerated() { places[id] = index }
                oldPlaces[name] = places
            }
            return oldPlaces[name]?[id]
        }

        // Gone from every window: closed.
        let gone = was.keys.filter { isNow[$0] == nil }
        if !gone.isEmpty {
            let open = everywhere.map { ($0, $0.openTabs) }
            for id in gone {
                if let adapter = adapters[id] {
                    for (context, tabs) in open where tabs.contains(adapter) {
                        context.didCloseTab(adapter, windowIsClosing: was[id] == closing)
                    }
                }
                adapters[id] = nil
                watching[id] = nil
            }
        }

        // In a window it wasn't in: from another window, or new.
        for (browser, listing) in now {
            let key = ObjectIdentifier(browser)
            for tab in listing.tabs where was[tab.id] != key {
                if let from = was[tab.id], let other = windows[from] {
                    for context in everywhere where seen(tab, for: context) {
                        if let index = oldPlace(of: tab.id, in: from, privateToo: context.hasAccessToPrivateData) {
                            context.didMoveTab(adapter(for: tab), from: index, in: other)
                        }
                    }
                    continue
                }
                // Kept from a peek or a small window, as upstream's follow
                // has it: the windowless one goes without a word.
                if aside.remove(tab.id) != nil, let windowless = adapters.removeValue(forKey: tab.id) {
                    for context in everywhere where context.openTabs.contains(windowless) {
                        context.didCloseTab(windowless, windowIsClosing: false)
                    }
                    watching[tab.id] = nil
                }
                for context in everywhere where seen(tab, for: context) {
                    context.didOpenTab(adapter(for: tab))
                }
                watch(tab)
            }
        }

        // Moves among the tabs that stayed in a window, in each extension's
        // own count: with or without the private tabs.
        let anyShy = !shyBefore.isEmpty || now.contains { $0.listing.open.count != $0.listing.tabs.count }
        let kinds: [(privateToo: Bool, contexts: [WKWebExtensionContext])] = anyShy
            ? [true, false].map { kind in (kind, everywhere.filter { $0.hasAccessToPrivateData == kind }) }
            : [(true, everywhere)]
        for (browser, listing) in now {
            let key = ObjectIdentifier(browser)
            guard orders[key] != nil else { continue }
            let window = window(of: browser)
            for (privateToo, told) in kinds where !told.isEmpty {
                let stayed = before(key, privateToo: privateToo).filter { isNow[$0] == key }
                let kept = Set(stayed)
                let current = listing.tabs(privateToo: privateToo).lazy.map(\.id).filter(kept.contains)
                for (id, nowID) in zip(stayed, current) where id != nowID {
                    guard let from = oldPlace(of: id, in: key, privateToo: privateToo),
                          listing.index(of: id, privateToo: privateToo) != from, let adapter = adapters[id] else { continue }
                    for context in told { context.didMoveTab(adapter, from: from, in: window) }
                }
            }
        }

        orders = Dictionary(now.map { (ObjectIdentifier($0.browser), $0.listing.tabs.map(\.id)) }, uniquingKeysWith: { a, _ in a })
        ExtensionSpaces.recordedShy = Set(now.flatMap { $0.listing.tabs.filter(\.shy).map(\.id) })
        // A tab opened or closed can make a group or end one.
        ExtensionWatch.groups.changed()
    }

    /// Upstream's `activated`, for a tab of any space: a switch makes the
    /// tab in front of the space entered the active one, and the one left
    /// was the space left's. Nothing with no extension loaded.
    func activatedInSpaces(from old: Tab.ID?, to new: Tab.ID?) {
        guard !contexts.isEmpty, let new else { return }
        if ExtensionSpaces.queued { refreshSpaces() } else if !ExtensionSpaces.views.isEmpty { refreshKeptToSites() }
        guard let tab = ExtensionSpaces.tab(new), seen(tab), ExtensionSpaces.listed(tab) else { return }
        let previous = old.flatMap(ExtensionSpaces.tab).flatMap { ExtensionSpaces.listed($0) ? $0 : nil }
        for context in contexts.values where seen(tab, for: context) {
            let visiblePrevious = previous.flatMap { seen($0, for: context) ? adapter(for: $0) : nil }
            context.didActivateTab(adapter(for: tab), previousActiveTab: visiblePrevious)
        }
        actionsChanged += 1
    }

    /// A window going for good: its tabs another window holds move there,
    /// the rest close with it.
    func detachSpaces(_ key: ObjectIdentifier) {
        ExtensionSpaces.changed()
        if !contexts.isEmpty, !ExtensionSpaces.resting { refreshSpaces(closing: key) }
        orders[key] = nil
    }

    /// For the bench: how many tabs are watched and recorded.
    var spacesStatus: [String: Any] {
        ["on": ExtensionSpaces.on, "resting": ExtensionSpaces.resting,
         "followed": watching.keys.filter { !aside.contains($0) }.count,
         "recorded": orders.values.reduce(0) { $0 + $1.count }]
    }
}

// MARK: - each extension, its own sites

// An extension that runs only on some sites sees only the pages it may run
// on, and the tab on screen in each window, which any extension may act on
// when you click it. Every space's open pages are many more than it needs,
// and each one costs it something at every tabs.query. One that runs on
// every site, or holds the "tabs" permission (it lists your tabs, as a tab
// manager does), sees what every extension sees, as above.
//
// Whether a page is one it may run on is worked out once for each tab and
// address: when the tab first shows to extensions, and again when its
// address changes. A space switch costs nothing more, as the pages listed
// don't change with it. Each such extension keeps the lists it was last
// told, window by window, and is told the difference: a page that came
// onto its sites opens for it, one that left them closes.

@available(macOS 15.4, *)
extension ExtensionSpaces {
    /// What one extension kept to some sites was last told, window by window.
    final class View {
        var lists: [ObjectIdentifier: [Tab.ID]] = [:]
        var known: Set<Tab.ID> = []
        /// For each tab, at the address it was worked out at.
        var mayRun: [Tab.ID: (address: URL?, yes: Bool)] = [:]
    }

    /// By context.
    static var views: [ObjectIdentifier: View] = [:]
    private static var kept: [ObjectIdentifier: Bool] = [:]
    /// The windows the record follows (Extensions.followedWindows).
    static var followed: () -> [(browser: Browser, listing: Listing)] = { windows }
    private static let anySite = URL(string: "https://manifold-site-check.invalid/")!

    /// Whether the extension sees only its own sites' pages.
    static func keptToItsSites(_ context: WKWebExtensionContext) -> Bool {
        let key = ObjectIdentifier(context)
        if let known = kept[key] { return known }
        let tabs = context.permissionStatus(for: .tabs)
        let all = tabs == .grantedExplicitly || tabs == .grantedImplicitly || context.hasAccess(to: anySite)
        kept[key] = !all
        return !all
    }

    /// Its access changed (ExtensionSiteAccess): worked out again, from the
    /// next look at the rows.
    static func accessChanged(_ context: WKWebExtensionContext) {
        let key = ObjectIdentifier(context)
        kept[key] = nil
        views[key]?.mayRun = [:]
        heard?()
    }

    /// Whether it is told of the tab: one it was told of, or, before it
    /// was told anything, one it would be.
    static func told(_ tab: Tab, _ context: WKWebExtensionContext) -> Bool {
        guard on, keptToItsSites(context) else { return true }
        guard let view = views[ObjectIdentifier(context)] else { return admits(tab, context, nil) }
        return view.known.contains(tab.id)
    }

    static func admits(_ tab: Tab, _ context: WKWebExtensionContext, _ view: View?) -> Bool {
        if let window = home(of: tab), window.activeID == tab.id, shown(tab, in: window) { return true }
        if let kept = view?.mayRun[tab.id], kept.address == tab.address { return kept.yes }
        let yes = tab.address.map(context.hasAccess(to:)) ?? false
        view?.mayRun[tab.id] = (tab.address, yes)
        return yes
    }

    /// Its tabs in a window, as it was last told them: made the first time
    /// it asks, which is when WebKit loads it and reads every window.
    static func tabs(of browser: Browser, for context: WKWebExtensionContext) -> [Tab] {
        let view = view(for: context)
        return (view.lists[ObjectIdentifier(browser)] ?? []).compactMap(tab)
    }

    static func index(of id: Tab.ID, in browser: Browser, for context: WKWebExtensionContext) -> Int? {
        view(for: context).lists[ObjectIdentifier(browser)]?.firstIndex(of: id)
    }

    private static func view(for context: WKWebExtensionContext) -> View {
        let key = ObjectIdentifier(context)
        if let view = views[key] { return view }
        let view = View()
        view.lists = lists(for: context, view: view)
        view.known = Set(view.lists.values.joined())
        views[key] = view
        return view
    }

    static func lists(for context: WKWebExtensionContext, view: View) -> [ObjectIdentifier: [Tab.ID]] {
        var out: [ObjectIdentifier: [Tab.ID]] = [:]
        for (browser, listing) in followed() {
            out[ObjectIdentifier(browser)] = listing.tabs(privateToo: context.hasAccessToPrivateData)
                .filter { admits($0, context, view) }.map(\.id)
        }
        return out
    }
}

@available(macOS 15.4, *)
extension Extensions {
    /// The extensions kept to their sites: each told what changed in its own
    /// lists. Before the others, which skip them (see refreshSpaces).
    func refreshKeptToSites(closing: ObjectIdentifier? = nil) {
        let live = Set(contexts.values.map(ObjectIdentifier.init))
        ExtensionSpaces.views = ExtensionSpaces.views.filter { live.contains($0.key) }
        for context in contexts.values where ExtensionSpaces.keptToItsSites(context) {
            guard let view = ExtensionSpaces.views[ObjectIdentifier(context)] else { continue }
            let before = view.lists
            let after = ExtensionSpaces.lists(for: context, view: view)
            if before == after { continue }
            view.lists = after
            view.known = Set(after.values.joined())
            var was: [Tab.ID: ObjectIdentifier] = [:]
            for (key, ids) in before { for id in ids { was[id] = key } }
            var isNow: [Tab.ID: ObjectIdentifier] = [:]
            for (key, ids) in after { for id in ids { isNow[id] = key } }
            for (id, key) in was where isNow[id] == nil {
                if let adapter = adapters[id] { context.didCloseTab(adapter, windowIsClosing: key == closing) }
            }
            for (key, ids) in after {
                for id in ids where was[id] != key {
                    guard let tab = ExtensionSpaces.tab(id) else { continue }
                    if watching[id] == nil { watch(tab) }
                    if let from = was[id], let other = windows[from], let index = before[from]?.firstIndex(of: id) {
                        context.didMoveTab(adapter(for: tab), from: index, in: other)
                    } else {
                        context.didOpenTab(adapter(for: tab))
                    }
                }
                guard let old = before[key], let browser = ExtensionSpaces.windows.first(where: { ObjectIdentifier($0.browser) == key })?.browser else { continue }
                let stayed = old.filter { isNow[$0] == key }
                let current = ids.filter(Set(stayed).contains)
                for (id, nowID) in zip(stayed, current) where id != nowID {
                    guard let from = old.firstIndex(of: id), ids.firstIndex(of: id) != from, let adapter = adapters[id] else { continue }
                    context.didMoveTab(adapter, from: from, in: window(of: browser))
                }
            }
        }
    }
}
