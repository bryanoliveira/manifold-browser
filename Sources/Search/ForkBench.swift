import AppKit
import SwiftUI
import WebKit

// Manifold: the bench's `space` actions of the fork's own, on a test run only
// (Bench.swift hands them here). Nil goes on to the space's usual answer.
//   "profile"  moves the space on screen to the profile named `name`
//   "strip"    turns the buttons for spaces on or off (`on`), and says
//              which spaces have a button (SpaceStrip.swift)
//   "move-profile" another profile's spaces offered, a tab moved there, and
//              each tab's store (CrossProfileMove.swift)
//   "nav-middle" where the middle button's catcher over Back or Forward is
//              (NavMiddleClick.swift)
//   "sleep-wait" how long tabs wait to sleep, Low Power Mode played
//              (LowPowerSleep.swift)
//   "memory"   macOS's word that memory is short played, with the choice of
//              when tabs sleep for it (MemorySleep.swift)
//   "shared"   every window's row and which of its pages it holds live, for
//              One page in every window (SharedPages.swift)
//   "extensions" how many tabs the extensions' record follows and holds
//              (ExtensionSpaces.swift)
//   "frames"   what a script gives in every frame of a tab's page, the
//              extensions' framed pages too (Tests/scholar_reader.py)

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
            if let on = request["on"] as? Bool { browser.prefs.spaceButtons = on }
            return ["shown": browser.prefs.showsSpaceButtons,
                    "buttons": browser.prefs.showsSpaceButtons ? SpaceStrip.listed(browser).map(\.name) : [],
                    "count": SpaceButtons.count(browser.prefs, browser.spaces)]
        case "move-profile":
            // Move to Space into another profile's space (CrossProfileMove.swift):
            // with no `id`, the spaces offered, each profile's; with `id` (a
            // tab of this window) and `to` (a space's id), the move.
            // `stores`: which store each tab of this window keeps its cookies in.
            if request["stores"] as? Bool == true {
                return ["stores": Dictionary(browser.tabs.map { (Bench.short($0), $0.store.identifier?.uuidString ?? "default") },
                                             uniquingKeysWith: { a, _ in a })]
            }
            guard let id = request["id"] as? String else {
                return ["targets": CrossProfileMove.targets(for: browser).map { target -> [String: Any] in
                    ["profile": target.profile.name,
                     "spaces": target.spaces.map { ["id": $0.id.uuidString, "name": $0.name] }]
                }]
            }
            guard let tab = browser.tabs.first(where: { Bench.short($0) == id.prefix(8).lowercased() }),
                  let to = (request["to"] as? String).flatMap(UUID.init(uuidString:)),
                  let space = Spaces.read().first(where: { $0.id == to }) else { return ["moved": false] }
            CrossProfileMove.move([tab], from: browser, to: space)
            return ["moved": true]
        case "nav-middle":
            // Where the catcher over Back (`back`: true) or Forward lies, as
            // the bench's "hit" takes a point: from the window's top left
            // (NavMiddleClick.swift).
            func find(_ view: NSView?) -> NSView? {
                guard let view else { return nil }
                if view.identifier == NavMiddleClick.id(back: request["back"] as? Bool ?? true) { return view }
                return view.subviews.lazy.compactMap(find).first
            }
            guard let window = browser.window, let view = find(window.contentView?.superview) else { return ["found": false] }
            let rect = view.convert(view.bounds, to: nil)
            return ["found": true, "x": rect.midX, "y": window.frame.height - rect.midY]
        case "sleep-wait":
            // How long a tab waits to sleep, with Low Power Mode played
            // (`lowPower`) and the switch set (`switch`; null unsets it), for
            // Tests/low_power_sleep.py (LowPowerSleep.swift).
            if let low = request["lowPower"] as? Bool { Motion.testLowPower = low }
            if request.keys.contains("switch") {
                if let on = request["switch"] as? Bool { Store.settings.set(on, forKey: LowPowerSleep.key) }
                else { Store.settings.removeObject(forKey: LowPowerSleep.key) }
            }
            return ["wait": Browser.sleepAfter, "lightMotion": Motion.light]
        case "memory":
            // macOS's word that memory is short played (`critical` or a
            // warning), with the choice set first (`choice`; null unsets
            // it), for Tests/memory_sleep.py (MemorySleep.swift).
            guard Store.testing else { return ["error": "memory only works on a test run"] }
            if request.keys.contains("choice") {
                if let choice = request["choice"] as? String { Store.settings.set(choice, forKey: MemorySleep.key) }
                else { Store.settings.removeObject(forKey: MemorySleep.key) }
            }
            if let critical = request["critical"] as? Bool { MemorySleep.pressed(browser, critical: critical) }
            return ["choice": MemorySleep.chosen.rawValue]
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
                    // The pages whose clicks, menus and fields this window handles.
                    "answers": other.tabs.filter { ($0.delegate as AnyObject?) === other }.map(Bench.short),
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
            // space at `index`, from 1), "idle" (nothing).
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
                // The column scrolled down 30 steps of 40 points and back, one
                // step a frame, as a trackpad does.
                if let scroll = window(of: browser).flatMap(columnScroll) {
                    var step = 0
                    Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
                        MainActor.assumeIsolated {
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
                // The pointer drawn down the rows on screen, one a frame.
                let ids = browser.tabs.map(\.id).filter { Bench.hoverRows[$0] != nil }
                var step = 0
                Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
                    MainActor.assumeIsolated {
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
            // `split pick`): `op` pin, square, unpin (as the menu bar's Pin
            // Tab), drag (to `to` in the column's order), land, place.
            guard let ref = (request["id"] as? String)?.lowercased(),
                  let tab = browser.tabs.first(where: { Bench.short($0).hasPrefix(ref) }) else { return ["error": "no tab"] }
            switch request["op"] as? String {
            case "pin": browser.pinPicked(tab, listed: true)
            case "square": browser.pinPicked(tab, listed: false)
            case "unpin": browser.unpinPicked(tab)
            case "drag": browser.moveDisplayedTab(tab, to: request["to"] as? Int ?? 0)
            case "land", "place":
                // Let go across the line ("land": `onto` squares, listed or
                // loose, at `at`) or among the pinned rows ("place"), into the
                // folder whose id is `folder`, beside the tab `anchor` (`after`).
                let folder = browser.pinFolders.first { $0.id.uuidString == request["folder"] as? String }?.id
                let anchor = (request["anchor"] as? String).flatMap { ref in browser.tabs.first { Bench.short($0).hasPrefix(ref) }?.id }
                let place = PinTree.Place(folder: folder, anchor: anchor, after: request["after"] as? Bool ?? false)
                let at = request["at"] as? Int ?? 0
                if request["op"] as? String == "place" { browser.movePin(tab, to: place); break }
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
        case "extensions":
            // What the extensions' record follows (ExtensionSpaces.swift).
            if #available(macOS 15.4, *) { return Extensions.shared.spacesStatus }
            return ["on": false]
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
        case "frames":
            // Every frame of the tab `id`'s page, with what `js` gives in
            // each, for Tests/scholar_reader.py: `eval` reaches only the top
            // frame, and an extension's page framed in a website's tab is out
            // of its reach. WebKit's frame tree is on its private side. The
            // answer is the last round's; each call starts the next one.
            guard let id = request["id"] as? String,
                  let web = browser.tabs.first(where: { Bench.short($0) == id })?.built else { return ["error": "no such tab"] }
            evaluateInFrames(request["js"] as? String ?? "location.href", in: web)
            return ["frames": framesSeen]
        default:
            return nil
        }
    }

    private static var framesSeen: [[String: Any]] = []

    private static func evaluateInFrames(_ js: String, in web: WKWebView) {
        let ask = NSSelectorFromString("_frames:")
        guard web.responds(to: ask), let imp = web.method(for: ask) else {
            framesSeen = [["error": "this WebKit has no frame tree"]]
            return
        }
        typealias Reply = @convention(block) (AnyObject?) -> Void
        typealias Ask = @convention(c) (AnyObject, Selector, Reply) -> Void
        let reply: Reply = { root in
            MainActor.assumeIsolated {
                var infos: [WKFrameInfo] = []
                func walk(_ node: AnyObject?) {
                    guard let node = node as? NSObject else { return }
                    if let info = node.value(forKey: "info") as? WKFrameInfo { infos.append(info) }
                    for child in node.value(forKey: "childFrames") as? [AnyObject] ?? [] { walk(child) }
                }
                walk(root)
                var out = infos.map { ["url": $0.request.url?.absoluteString ?? "", "main": $0.isMainFrame] as [String: Any] }
                var left = infos.count
                if left == 0 { framesSeen = [] }
                for (n, info) in infos.enumerated() {
                    web.evaluateJavaScript(js, in: info, in: .page) { result in
                        switch result {
                        case .success(let value): out[n]["value"] = (value as? String) ?? String(describing: value)
                        case .failure(let error): out[n]["error"] = error.localizedDescription
                        }
                        left -= 1
                        if left == 0 { framesSeen = out }
                    }
                }
            }
        }
        unsafeBitCast(imp, to: Ask.self)(web, ask, reply)
    }

    /// Whether the view holds `browser`'s page on show: its ContentView's
    /// stage is in this view.
    private static func hosts(_ browser: Browser, in view: NSView?) -> Bool {
        guard let view, let page = browser.active?.built else { return false }
        return page.isDescendant(of: view)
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
