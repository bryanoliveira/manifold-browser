import SwiftUI

// Manifold: Move to Space reaches the spaces of other profiles. Upstream's
// lists only the window's own profile, since a window belongs to one profile
// and each profile keeps its own cookies and sign-ins. Here another profile's
// spaces follow, under each profile's name. A page can't carry its cookies
// across, so it reopens there at its address, signed in as that profile is,
// as upstream's Move to Space already reopens a page in a space with other
// sign-ins. The tab left behind closes, so ⇧⌘T brings it back where it was.
//
// Where it lands: in the window showing that space, behind its tab; in the
// row a window of that profile holds aside for it; or, with no window
// holding the space, at the end of the space's file, for the next time a
// window opens it. Pins, private tabs and the bench's stay where they are.

@MainActor
enum CrossProfileMove {
    /// The other profiles' spaces, each profile's in the space menu's order.
    /// None with one profile.
    static func targets(for browser: Browser) -> [(profile: Profile, spaces: [Space])] {
        guard Profiles.shared.several else { return [] }
        let all = Spaces.read()
        return Profiles.shared.list.filter { $0.id != browser.profileID }.compactMap { profile in
            let spaces = all.filter { $0.profileID == profile.id }
            return spaces.isEmpty ? nil : (profile, spaces)
        }
    }

    /// Whether these tabs can go to another profile.
    static func movable(_ tabs: [Tab]) -> Bool {
        // The bench's own tabs only in a test run, which has no others.
        !tabs.isEmpty && tabs.allSatisfy { $0.pin == nil && !$0.shy && (!$0.bench || Store.testing) && address(of: $0) != nil }
    }

    private static func address(of tab: Tab) -> URL? {
        guard let url = tab.pending ?? tab.address, url.scheme == "http" || url.scheme == "https" || url.isFileURL else { return nil }
        return url
    }

    /// Asks first when a page holds something typed and not sent, as Move
    /// to Space does for a space with other sign-ins.
    static func move(_ tabs: [Tab], from browser: Browser, to space: Space) {
        let moving = tabs.filter { tab in browser.tabs.contains { $0 === tab } }
        guard movable(moving), space.profileID != browser.profileID else { return }
        var asked = 0
        var typed = false
        for tab in moving {
            tab.unsaved { holds in
                typed = typed || holds
                asked += 1
                guard asked == moving.count else { return }
                let go = { carry(moving, from: browser, to: space) }
                guard typed else { return go() }
                Ask.sure("Move to Another Profile?",
                         detail: "A page holds something typed and not sent. It will reopen in “\(space.name)” signed in as \(Profiles.shared.profile(space.profileID).name), so what was typed may be lost.",
                         confirm: "Move", then: go)
            }
        }
    }

    private static func carry(_ tabs: [Tab], from browser: Browser, to space: Space) {
        let pages = tabs.compactMap { tab in address(of: tab).map { (url: $0, title: tab.title) } }
        guard !pages.isEmpty else { return }
        place(pages, in: space)
        for tab in tabs where browser.tabs.contains(where: { $0 === tab }) { browser.close(tab) }
        browser.announce("Moved to \(space.name) in \(Profiles.shared.profile(space.profileID).name)")
    }

    /// The pages into the space's row, wherever that row is now.
    static func place(_ pages: [(url: URL, title: String)], in space: Space) {
        let windows = Browsers.all.filter { $0.profileID == space.profileID && !$0.isPopup && !$0.retired }
        if let showing = windows.first(where: { $0.spaceID == space.id }) {
            for page in pages { showing.open(page.url, foreground: false, atEnd: true, mayWait: true) }
            return
        }
        if let holder = windows.first(where: { $0.parked[space.id] != nil }), var row = holder.parked[space.id] {
            for page in pages {
                let tab = Tab(configuration: Web.configuration(space: space.id))
                holder.prepare(tab)
                tab.restore(url: page.url, title: page.title)
                row.tabs.append(tab)
            }
            if row.active == nil { row.active = row.tabs.last?.id }
            // With one page in every window, every window holding the row
            // holds the same tabs (SharedPages.swift).
            for window in windows where window === holder || (SharedPages.on && window.parked[space.id] != nil) {
                window.parked[space.id]?.tabs = row.tabs
            }
            holder.parked[space.id] = row
            holder.writeSession(now: true, space: space.id, row: row)
            return
        }
        var shape = windows.first?.readRow(space.id) ?? Session.read(space: space.id)
        shape.tabs += pages.map { Session.Entry(url: $0.url.absoluteString, title: $0.title) }
        if shape.active < 0 { shape.active = shape.tabs.count - 1 }
        if let window = windows.first { window.writeRow(space.id, shape, now: true) } else { Session.write(now: true, space: space.id, shape) }
    }
}

/// The other profiles' spaces in Move to Space (TabBar.swift).
struct CrossProfileMoveItems: View {
    let browser: Browser
    let tabs: [Tab]

    var body: some View {
        if CrossProfileMove.movable(tabs) {
            ForEach(CrossProfileMove.targets(for: browser), id: \.profile.id) { target in
                Divider()
                Section(target.profile.name) {
                    ForEach(target.spaces) { space in
                        Button {
                            CrossProfileMove.move(tabs, from: browser, to: space)
                        } label: {
                            Label(space.name, systemImage: space.symbol)
                        }
                    }
                }
            }
        }
    }
}
