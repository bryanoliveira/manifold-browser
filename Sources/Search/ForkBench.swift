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
            // pass in ms (with how many passed 16 ms) and how many rows were
            // drawn again. `op`: "select" (the tab at `index` of the row),
            // "open" (a new tab), "close" (a loose tab), "fold" (the group
            // named `name`, folded or opened), "scroll" (the column, down and
            // back), "hover" (the pointer down the rows), "switch" (to the
            // space at `index`, from 1), "idle" (nothing). Scroll and hover
            // count as use of the window, as their events would
            // (QuietMargins.swift).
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
            case "close":
                // The first tab in no group and not pinned, as ⌘W on it.
                if let tab = browser.tabs.first(where: { $0.pin == nil && $0.groupID == nil && $0.id != browser.activeID }) {
                    browser.close(tab)
                }
            case "fold":
                if let group = browser.tabGroups.first(where: { $0.name == request["name"] as? String }) {
                    browser.toggleTabGroup(group.id)
                }
            case "scroll":
                QuietMargins.used()  // as the scroll's own events would
                // The column scrolled down 30 steps of 40 points and back, one
                // step a frame, as a trackpad does.
                if let scroll = window(of: browser).flatMap(columnScroll) {
                    var step = 0
                    Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
                        MainActor.assumeIsolated {
                            QuietMargins.used()
                            let clip = scroll.contentView
                            let y = clip.bounds.origin.y + (step < 30 ? 40 : -40)
                            clip.scroll(to: NSPoint(x: 0, y: max(0, y)))
                            scroll.reflectScrolledClipView(clip)
                            step += 1
                            if step == 60 { timer.invalidate() }
                        }
                    }
                }
            case "hover":
                QuietMargins.used()  // as the pointer's own events would
                // The pointer drawn down the rows on screen, one a frame.
                let ids = browser.tabs.map(\.id).filter { Bench.hoverRows[$0] != nil }
                var step = 0
                Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
                    MainActor.assumeIsolated {
                        QuietMargins.used()
                        if step > 0, step - 1 < ids.count { Bench.hoverRows[ids[step - 1]]?(false) }
                        if step < ids.count { Bench.hoverRows[ids[step]]?(true) } else { timer.invalidate() }
                        step += 1
                    }
                }
            default: break
            }
            return ["callMs": (CFAbsoluteTimeGetCurrent() - started) * 1000, "tabs": browser.tabs.count]
        case "measured":
            guard let clock = measuring else { return ["error": "measure first"] }
            clock.stop()
            measuring = nil
            let passes = clock.unmarked + clock.marked
            var summary = LoopClock.summary(passes)
            summary["over16"] = Double(passes.filter { $0 > 16 }.count)
            return ["passes": summary, "bodies": Bench.bodies, "tabs": browser.tabs.count]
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

    private static func window(of browser: Browser) -> NSWindow? { browser.window }

    /// The column's scroll view: the tallest one on the window's left side.
    private static func columnScroll(_ window: NSWindow) -> NSScrollView? {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView, !(scroll.documentView is NSTextView) { found.append(scroll) }
            view.subviews.forEach(walk)
        }
        if let content = window.contentView { walk(content) }
        let left = found.filter { $0.convert($0.bounds, to: nil).minX < 40 }
        return left.max { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }
    }

    private static func pictureCount(in view: NSView?) -> Int {
        guard let view else { return 0 }
        return (view is PagePicture ? 1 : 0) + view.subviews.reduce(0) { $0 + pictureCount(in: $1) }
    }
}
