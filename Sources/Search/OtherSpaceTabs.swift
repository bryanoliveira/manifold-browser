import Darwin
import Foundation

// Manifold: the open tabs the field offers come from every space of the
// window's profile, not only the one on screen. Upstream's ⌘K and "⌘T finds
// your open tabs" list the space on screen alone, so a page open in another
// space was offered as a place to load, and opened a second time.
//
// Under the space's own tabs, up to three more, each saying its space. A
// space some window holds (on screen, or put aside) is read from its tabs;
// one no window has opened since launch, from its file, read again only
// when the file changes. Picking one goes to its space and to that tab.
// Pins stay out: a space's pins are its own, and shared pins are already in
// every space.

@MainActor
enum OtherSpaceTabs {
    private struct Page {
        let space: UUID
        let spaceName: String
        let tab: Tab?
        let url: URL
        let label: String
        let touched: Date
        let words: Words
    }

    /// A page's name and address as the typed words are matched against
    /// them, worked out once and kept as bytes: worked out at every key,
    /// 2,000 pages in other spaces took 20 ms a key, and compared as
    /// Unicode strings, 9 ms. Lowercased first, so comparing the bytes finds
    /// what comparing the strings would.
    private struct Words {
        /// The name, a space, the address.
        let text: [UInt8]
        /// Where the address starts in `text`.
        let address: Int
        /// Each run of letters and digits in `text`.
        let parts: [Range<Int>]

        init(label: String, url: URL) {
            let name = label.lowercased()
            let line = name + " " + Address.pretty(url).lowercased()
            text = Array(line.utf8)
            address = name.utf8.count + 1
            var parts: [Range<Int>] = []
            var offset = 0, start: Int?
            for character in line {
                let size = character.utf8.count
                if character.isLetter || character.isNumber {
                    if start == nil { start = offset }
                } else if let begun = start {
                    parts.append(begun..<offset)
                    start = nil
                }
                offset += size
            }
            if let begun = start { parts.append(begun..<offset) }
            self.parts = parts
        }

        /// Whether `word` is at `at`, within `limit`.
        func has(_ word: [UInt8], at: Int, limit: Int) -> Bool {
            guard limit - at >= word.count else { return false }
            return text.withUnsafeBufferPointer { all in
                word.withUnsafeBufferPointer { memcmp(all.baseAddress! + at, $0.baseAddress!, word.count) == 0 }
            }
        }

        func contains(_ word: [UInt8]) -> Bool {
            text.withUnsafeBufferPointer { all in
                word.withUnsafeBufferPointer { memmem(all.baseAddress!, all.count, $0.baseAddress!, word.count) != nil }
            }
        }
    }

    /// The rows of spaces no window holds, as their files have them.
    private static var files: [UUID: (date: Date, name: String, pages: [Page])] = [:]
    /// The words of tabs in rows some window holds, kept while their name
    /// and address stay the same.
    private static var live: [Tab.ID: (label: String, url: URL, words: Words)] = [:]
    /// Pages only in a file, by the id their offer carries.
    private static var unbuilt: [UUID: (space: UUID, url: URL)] = [:]

    /// Browser.tabOffers and ⌘K: the other spaces' tabs that answer to what
    /// is typed, best first and then the one looked at last, `room` at most.
    static func offers(for typed: String, in browser: Browser, room: Int) -> [Suggestion] {
        let whole = typed.trimmingCharacters(in: .whitespaces).lowercased()
        let words = whole.split(whereSeparator: \.isWhitespace).map(String.init)
        guard room > 0, !words.isEmpty else { return [] }
        let bytes = words.map { Array($0.utf8) }, wholeBytes = Array(whole.utf8)
        let long = whole.count >= 2
        var found: [(page: Page, score: Int)] = []
        for row in gathered(for: browser) {
            for page in row {
                let score = relevance(page.words, bytes, wholeBytes, long: long)
                if score > 0 { found.append((page, score)) }
            }
        }
        let ranked = found
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.page.touched > $1.page.touched }
        unbuilt = [:]
        return ranked.prefix(room).map { found in
            let page = found.page
            let id = page.tab?.id ?? UUID()
            if page.tab == nil { unbuilt[id] = (page.space, page.url) }
            return Suggestion(key: page.label, title: "\(page.spaceName) · \(Address.pretty(page.url))", url: page.url, kind: .open, tab: id)
        }
    }

    /// Browser.submit and take: an offer of another space's tab, taken. The
    /// window goes to that space, and the tab is handed back to be picked
    /// there. Nil for anything else.
    static func bring(_ offer: Suggestion, into browser: Browser) -> Tab? {
        guard offer.kind == .open, let id = offer.tab else { return nil }
        let space = unbuilt[id]?.space ?? holder(of: id, for: browser)
        guard let space, space != browser.spaceID, browser.spaces.contains(where: { $0.id == space }) else { return nil }
        browser.switchSpace(to: space)
        guard browser.spaceID == space else { return nil }
        return browser.tabs.first { $0.id == id }
            ?? browser.tabs.first { $0.pin == nil && Browser.samePage(offer.url, $0.address ?? $0.pending) }
    }

    /// The space whose row, in this window or another of the profile, holds
    /// the tab.
    private static func holder(of id: Tab.ID, for browser: Browser) -> UUID? {
        if let found = browser.parked.first(where: { $0.value.tabs.contains { $0.id == id } }) { return found.key }
        for window in windows(of: browser) where window !== browser {
            if window.tabs.contains(where: { $0.id == id }) { return window.spaceID }
            if let found = window.parked.first(where: { $0.value.tabs.contains { $0.id == id } }) { return found.key }
        }
        return nil
    }

    private static func windows(of browser: Browser) -> [Browser] {
        Browsers.all.filter { $0.profileID == browser.profileID && !$0.isPopup && !$0.retired }
    }

    /// The pages gathered for the last key, while the typing goes on: a key
    /// within three seconds of the last finds the same pages. Read afresh at
    /// every key, a tab's name and address through its published values,
    /// 2,000 tabs in other spaces took 4 ms a key; now the first key pays
    /// that, the rest only the matching.
    private static var last: (browser: ObjectIdentifier, space: UUID, at: TimeInterval, rows: [[Page]])?

    private static func gathered(for browser: Browser) -> [[Page]] {
        let now = ProcessInfo.processInfo.systemUptime
        if let last, last.browser == ObjectIdentifier(browser), last.space == browser.spaceID, now - last.at < 3 {
            self.last?.at = now
            return last.rows
        }
        let rows = pages(besides: browser)
        last = (ObjectIdentifier(browser), browser.spaceID, now, rows)
        return rows
    }

    /// Every other space's pages: the tabs of a row some window holds, else
    /// the row in the space's file, each space's as kept (copied into one
    /// list at every key, they cost 4 ms). Never from a private tab's field.
    private static func pages(besides browser: Browser) -> [[Page]] {
        guard browser.prefs.usesSpaces, !browser.isPopup, browser.active?.shy != true else { return [] }
        let windows = windows(of: browser)
        var out: [[Page]] = []
        var seen = Set<Tab.ID>()
        for space in browser.spaces where space.id != browser.spaceID {
            let row = browser.parked[space.id]?.tabs
                ?? windows.first(where: { $0.spaceID == space.id })?.tabs
                ?? windows.lazy.compactMap { $0.parked[space.id]?.tabs }.first
            if let row {
                var held: [Page] = []
                // The bench's own tabs only in a test run, which has no others.
                for tab in row where tab.pin == nil && !tab.isBlank && !tab.shy && (!tab.bench || Store.testing) {
                    guard let url = tab.address ?? tab.pending else { continue }
                    let label = tab.label
                    let words: Words
                    if let kept = live[tab.id], kept.label == label, kept.url == url { words = kept.words } else {
                        words = Words(label: label, url: url)
                        live[tab.id] = (label, url, words)
                    }
                    seen.insert(tab.id)
                    held.append(Page(space: space.id, spaceName: space.name, tab: tab, url: url, label: label, touched: tab.touched, words: words))
                }
                out.append(held)
            } else {
                out.append(saved(space))
            }
        }
        // Tabs closed or gone elsewhere since: their words go too.
        if live.count > seen.count * 2 + 64 { live = live.filter { seen.contains($0.key) } }
        return out
    }

    /// A space's row in its file, read again only when the file changed.
    private static func saved(_ space: Space) -> [Page] {
        let file = Store.file(space.id == Space.firstID ? "session.json" : "session-\(space.id.uuidString).json")
        let date = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date) ?? .distantPast
        if let kept = files[space.id], kept.date == date, kept.name == space.name { return kept.pages }
        let pages = Session.read(space: space.id).tabs.compactMap { entry -> Page? in
            guard entry.pin == nil, let url = URL(string: entry.url),
                  url.scheme == "http" || url.scheme == "https" || url.isFileURL else { return nil }
            let label = entry.name ?? (entry.title.isEmpty ? Address.pretty(url) : entry.title)
            return Page(space: space.id, spaceName: space.name, tab: nil, url: url, label: label,
                        touched: entry.touched ?? .distantPast, words: Words(label: label, url: url))
        }
        files[space.id] = (date, space.name, pages)
        return pages
    }

    /// How well what is typed names a page: Browser.relevance's rule, on
    /// the page's words worked out beforehand.
    private static func relevance(_ w: Words, _ words: [[UInt8]], _ whole: [UInt8], long: Bool) -> Int {
        if w.has(whole, at: 0, limit: w.address - 1) || w.has(whole, at: w.address, limit: w.text.count) { return 3 }
        if words.allSatisfy({ word in w.parts.contains { w.has(word, at: $0.lowerBound, limit: $0.upperBound) } }) { return 2 }
        if long, words.allSatisfy({ w.contains($0) }) { return 1 }
        return 0
    }
}
