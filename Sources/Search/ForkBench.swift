import AppKit

// Manifold: the bench's `space` actions of the fork's own, on a test run only
// (Bench.swift hands them here). Nil goes on to the space's usual answer.
//   "profile"  moves the space on screen to the profile named `name`
//   "strip"    turns the row of spaces on or off (`on`)
//   "shared"   every window's row and which of its pages it holds live, for
//              One page in every window (SharedPages.swift)

@MainActor
enum ForkBench {
    private static var measuring: LoopClock?
    static func space(_ request: [String: Any], _ browser: Browser) -> [String: Any]? {
        guard Store.testing else { return nil }
        switch request["action"] as? String {
        case "profile":
            guard let name = request["name"] as? String,
                  let profile = Profiles.shared.list.first(where: { $0.name == name }) else { return nil }
            browser.moveSpace(browser.spaceID, toProfile: profile.id)
            return nil
        case "strip":
            SpaceStrip.on = request["on"] as? Bool ?? true
            browser.prefs.objectWillChange.send()
            return nil
        case "shared":
            return ["on": SharedPages.on, "windows": Browsers.all.enumerated().map { n, other -> [String: Any] in
                let pictures = other.window.map { pictureCount(in: $0.contentView) } ?? 0
                return [
                    "n": n + 1,
                    "space": other.space.name,
                    "tabs": other.tabs.map(Bench.short),
                    "active": other.active.map(Bench.short) ?? "",
                    "live": other.tabs.filter { $0.built?.window != nil && $0.built?.window === other.window }.map(Bench.short),
                    "pictures": pictures,
                    "key": other.window?.isKeyWindow == true,
                ]
            }]
        case "measure":
            // What one thing costs the main thread, for a column with many
            // rows. "measure" starts a clock on every pass of the run loop and
            // does `op`; "measured", a moment later, stops it and says each
            // pass in ms and how many rows were drawn again. `op`: "select"
            // (the tab at `index` of the row), "open" (a new tab), "switch" (to
            // the space at `index`, from 1), "idle" (nothing).
            measuring?.stop()
            let clock = LoopClock()
            measuring = clock
            Bench.bodies = [:]
            clock.start()
            let started = CFAbsoluteTimeGetCurrent()
            switch request["op"] as? String {
            case "select":
                let at = request["index"] as? Int ?? 0
                if browser.tabs.indices.contains(at) { browser.select(browser.tabs[at]) }
            case "open": browser.newTab()
            case "switch": browser.switchSpace(index: (request["index"] as? Int ?? 1) - 1)
            default: break
            }
            return ["callMs": (CFAbsoluteTimeGetCurrent() - started) * 1000, "tabs": browser.tabs.count]
        case "measured":
            guard let clock = measuring else { return ["error": "measure first"] }
            clock.stop()
            measuring = nil
            return ["passes": LoopClock.summary(clock.unmarked + clock.marked), "bodies": Bench.bodies, "tabs": browser.tabs.count]
        case "pingroup":
            // A tab group, by its name, made a folder of pinned rows; "all" every one.
            if request["name"] as? String == "all" { browser.pinEveryGroupAsFolder() }
            else if let group = browser.tabGroups.first(where: { $0.name == request["name"] as? String }) {
                browser.pinGroupAsFolder(group.id)
            }
            return ["groups": browser.tabGroups.map(\.name), "folders": browser.pinFolders.map(\.name),
                    "rows": browser.listedPins.count, "tabs": browser.tabs.count]
        case "picked":
            // A tab menu's item, opened on the tab `id` (picked first with
            // `split pick`): `op` pin, square, unpin, delete, row, folder,
            // space (to the space at `index`, from 1), window, duplicate,
            // mute, sleep, drag (to `to` in the column's order), land, place.
            guard let ref = (request["id"] as? String)?.lowercased(),
                  let tab = browser.tabs.first(where: { Bench.short($0).hasPrefix(ref) }) else { return ["error": "no tab"] }
            switch request["op"] as? String {
            case "pin": browser.pinPicked(tab, listed: true)
            case "square": browser.pinPicked(tab, listed: false)
            case "unpin": browser.unpinPicked(tab)
            case "delete": browser.deletePicked(tab)
            case "row": browser.setListedPicked(tab, !tab.listed)
            case "folder": browser.newPinFolderPicked(holding: tab)
            case "space":
                let at = (request["index"] as? Int ?? 1) - 1
                if browser.spaces.indices.contains(at) { browser.movePicked(tab, toSpace: browser.spaces[at].id) }
            case "window": browser.movePickedToWindow(tab, nil)
            case "duplicate": browser.duplicatePicked(tab)
            case "mute": browser.toggleMutePicked(tab)
            case "sleep": browser.sleepPicked(tab)
            case "drag": browser.moveDisplayedTab(tab, to: request["to"] as? Int ?? 0)
            case "land", "place":
                // Let go across the line ("land": `onto` squares, listed or
                // loose, at `at`) or among the pinned rows ("place"), into the
                // folder whose id is `folder`, beside the tab `anchor` (`after`).
                let folder = browser.pinFolders.first { $0.id.uuidString == request["folder"] as? String }?.id
                let anchor = (request["anchor"] as? String).flatMap { ref in browser.tabs.first { Bench.short($0).hasPrefix(ref) }?.id }
                let place = PinTree.Place(folder: folder, anchor: anchor, after: request["after"] as? Bool ?? false)
                let at = request["at"] as? Int ?? 0
                if request["op"] as? String == "place" { browser.movePinPicked(tab, to: place); break }
                let onto: PinDrop.Target = switch request["onto"] as? String {
                case "squares": .squares(at)
                case "loose": .loose(at)
                default: .listed(at)
                }
                browser.landPicked(tab, onto: onto, folderPlace: folder == nil && anchor == nil ? nil : place)
            default: return ["error": "no such op"]
            }
            return ["title": browser.pickedTitle("Pin", "Pin", with: tab)]
        case "newtabrow":
            // The New Tab row (NewTabRow.swift): `op` button (its click),
            // close (⌘W), go (the tab in front to `url`), or none; then what
            // the column draws: the lit row's tab, the rows in no group, and
            // the windows open.
            switch request["op"] as? String {
            case "button": if NewTabRow.on(browser) { browser.newTab() } else { browser.launch() }
            case "close": browser.closeFront()
            case "go":
                if let url = (request["url"] as? String).flatMap(URL.init(string:)) { browser.active?.go(to: url) }
            default: break
            }
            let all = browser.displayedTabs.filter { $0.pin == nil && (!browser.prefs.usesTabGroups || browser.group(of: $0) == nil) }
            return ["on": NewTabRow.on(browser), "lit": NewTabRow.lit(in: browser).map(Bench.short) ?? "",
                    "rows": NewTabRow.rows(all, in: browser).map(Bench.short),
                    "active": browser.active.map(Bench.short) ?? "", "blank": browser.active?.isBlank ?? false,
                    "open": browser.isOpen, "windows": Browsers.all.filter { $0.isOpen && !$0.isPopup }.count,
                    "tabs": browser.tabs.count]
        case "fullscreen":
            // Full screen as the profile switch sees it (FullScreenProfiles),
            // with `on`; and, either way, the window each browser is in.
            if let on = request["on"] as? Bool { FullScreenProfiles.pretend = on }
            let id = { (window: NSWindow?) -> String in window.map { String(UInt(bitPattern: ObjectIdentifier($0).hashValue), radix: 16) } ?? "" }
            return ["pretend": FullScreenProfiles.pretend, "windows": Browsers.all.enumerated().map { n, other -> [String: Any] in
                [
                    "n": n + 1,
                    "profile": Profiles.shared.profile(other.profileID).name,
                    "window": id(other.window),
                    "scene": other.inScene,
                    "tucked": other.tucked,
                    "front": other === Browsers.front,
                    "inWindowMenu": !(other.window?.isExcludedFromWindowsMenu ?? true),
                    // The window its page on show is drawn in, and the window
                    // its own view is in: both its window once it has moved.
                    "page": id(other.active?.built?.window),
                    "view": id(other.window.flatMap { window in hosts(other, in: window.contentView) ? window : nil }),
                    "tabs": other.tabs.map { $0.address?.absoluteString ?? "" },
                ]
            }]
        case "pins":
            // Every row this window holds, by space, with its pins' tabs.
            var rows: [String: [String]] = [browser.space.name: browser.tabs.filter { $0.pin != nil }.map(Bench.short)]
            for (id, row) in browser.parked {
                rows[browser.spaces.first { $0.id == id }?.name ?? id.uuidString] = row.tabs.filter { $0.pin != nil }.map(Bench.short)
            }
            return ["rows": rows, "shared": Pins.shared(browser.profileID).map(\.home),
                    "own": Dictionary(uniqueKeysWithValues: browser.spaces.map { space in
                        (space.name, Pins.defs(space.id).map { $0.listed == true ? "row " + $0.home : $0.home })
                    })]
        default:
            return nil
        }
    }

    /// Whether the view holds `browser`'s page on show: its ContentView's
    /// stage is in this view.
    private static func hosts(_ browser: Browser, in view: NSView?) -> Bool {
        guard let view, let page = browser.active?.built else { return false }
        return page.isDescendant(of: view)
    }

    private static func pictureCount(in view: NSView?) -> Int {
        guard let view else { return 0 }
        return (view is PagePicture ? 1 : 0) + view.subviews.reduce(0) { $0 + pictureCount(in: $1) }
    }
}
