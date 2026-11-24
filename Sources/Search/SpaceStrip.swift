import AppKit
import SwiftUI

// Manifold: upstream's buttons for spaces (Settings › Spaces & Pins › One
// button per space, SpaceButtons in Spaces.swift), on by default here
// (ManifoldDefaults), with three things upstream's don't do, as Arc's row
// does:
//
// - With Profiles in one window, every profile's spaces have a button, in
//   the order of the space menu, and a click on another profile's space goes
//   there (upstream's goToSpace hands it to switchSpace, OneWindow.swift).
// - A right-click on any button opens that space's menu.
// - A space's menu has Profile: the profiles, the space's own ticked;
//   choosing another moves the space there, with its tabs, pins and folders.
//
// The fork had a row of its own until upstream's buttons came (1.0.17).

@MainActor
enum SpaceStrip {
    /// The spaces the buttons show for this window: every profile's with
    /// Profiles in one window, as `everySpace` lists them; else its own.
    static func listed(_ browser: Browser) -> [Space] {
        guard browser.merges else { return browser.spaces }
        if let kept = made[ObjectIdentifier(browser)], kept.own == browser.spaces { return kept.all }
        watch()
        let all = browser.everySpace
        made[ObjectIdentifier(browser)] = (browser.spaces, all)
        return all
    }

    /// How many buttons for a window whose own spaces are `spaces`, for the
    /// room the foot keeps for them.
    static func count(_ spaces: [Space]) -> Int {
        guard OneWindow.on else { return spaces.count }
        if let every { return max(every, spaces.count) }
        watch()
        every = Spaces.read().count
        return max(every ?? 0, spaces.count)
    }

    /// Other profiles' spaces are read from the file, so once per change.
    private static var made: [ObjectIdentifier: (own: [Space], all: [Space])] = [:]
    private static var every: Int?
    private static var watching = false
    private static func watch() {
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: Spaces.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                made = [:]
                every = nil
                for browser in Browsers.all { browser.objectWillChange.send() }
            }
        }
    }

    /// A right-click on a space's button: that space's menu, in the window
    /// that shows it, gone to first, since the menu is about the space on
    /// screen.
    static func openMenu(_ browser: Browser, _ space: Space) {
        if space.id != browser.spaceID { browser.switchSpace(to: space.id) }
        let id = space.id
        DispatchQueue.main.async {
            let showing = Browsers.all.first { $0.spaceID == id && !$0.tucked && !$0.isPopup } ?? browser
            SpaceMenu.show(for: showing)
        }
    }

    // MARK: - a space's profile

    /// The Profile item in a space's menu: the profiles, the space's own
    /// checked, choosing another moves the space there. Stands in for the
    /// menu's own Profile item, which changes the window's profile.
    static func addProfileItems(to menu: NSMenu, for browser: Browser) {
        let here = browser.space
        let profiles = NSMenu()
        let fixed = here.isFirst || here.id == browser.homeSpaceID
        for profile in Profiles.shared.list {
            let choice = MenuAction.item(profile.name, checked: profile.id == here.profileID) {
                browser.moveSpace(here.id, toProfile: profile.id)
            }
            choice.isEnabled = !fixed || profile.id == here.profileID
            profiles.addItem(choice)
        }
        profiles.addItem(.separator())
        let fresh = MenuAction.item("New Profile…") {
            Ask.name("New Profile", detail: "“\(here.name)” moves into it, with sign-ins of its own.",
                     placeholder: "Work", confirm: "Create") { name in
                let made = Profiles.shared.add(named: name)
                browser.moveSpace(here.id, toProfile: made.id)
            }
        }
        fresh.isEnabled = !fixed
        profiles.addItem(fresh)
        profiles.autoenablesItems = false
        menu.addItem(.separator())
        let holder = NSMenuItem(title: "Profile: \(Profiles.shared.profile(here.profileID).name)", action: nil, keyEquivalent: "")
        holder.submenu = profiles
        if fixed { holder.toolTip = "The first space of a profile stays in it" }
        menu.addItem(holder)
    }
}

extension Browser {
    /// A space moved into another profile: every window of this profile lets
    /// go of it, as when it is deleted, and it joins the other profile's
    /// spaces, last. What it holds goes with it, being kept by the space's id:
    /// its tabs, pins and folders, and its own sign-ins if it has them. A
    /// space signed in with its profile's others is signed in with the new
    /// profile's from now on. A profile's first space stays where it is.
    func moveSpace(_ id: UUID, toProfile target: UUID) {
        guard target != profileID, id != Space.firstID, id != homeSpaceID,
              spaces.contains(where: { $0.id == id }), Profiles.shared.list.contains(where: { $0.id == target })
        else { return }
        for window in Browsers.all where window.profileID == profileID && !window.isPopup {
            if window.spaceID == id { window.enter(window.homeSpaceID) }
            window.writeSession(now: true)
            window.forget(space: id)
        }
        var all = Spaces.read()
        guard let at = all.firstIndex(where: { $0.id == id }) else { return }
        var space = all.remove(at: at)
        space.profile = target == Profile.personalID ? nil : target
        let lastOfTarget = all.lastIndex(where: { $0.profileID == target }).map { $0 + 1 } ?? all.endIndex
        all.insert(space, at: lastOfTarget)
        // Every window's list follows (see Browser.init).
        Spaces.write(all)
        // Where the space went, it stays on screen.
        if merges { Browsers.join(space: id, from: self) }
    }
}

/// Menu items that call back into Swift.
@MainActor
enum MenuAction {
    private final class Action: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }
    private static var kept: [Action] = []

    static func item(_ title: String, checked: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
        if kept.count > 200 { kept.removeFirst(kept.count - 200) }
        let action = Action(run)
        kept.append(action)
        let item = NSMenuItem(title: title, action: #selector(Action.fire), keyEquivalent: "")
        item.target = action
        item.state = checked ? .on : .off
        return item
    }
}

/// A right-click over an icon, and only that: every other click and the
/// hover fall through to the button beneath (as Side.swift's RightClick).
struct SpaceRightClick: NSViewRepresentable {
    let run: () -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.run = run }

    final class Catcher: NSView {
        var run: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, event.type == .rightMouseDown else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) { run?() }
    }
}
