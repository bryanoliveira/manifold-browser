import Foundation

// Manifold's own defaults: the settings this fork's owner uses, where they
// differ from upstream's. A setting never changed reads them; one changed in
// Settings is kept as chosen, and Settings › … shows it like any other. They
// are registered with macOS (UserDefaults.register), never written, so they
// don't stop a later change of upstream's own defaults reaching the settings
// not listed here.
//
// Not in a test run: upstream's tests check upstream's defaults, and the
// fork's tests set what they need.
//
// `glyph` is not registered: a value there tells Preferences.welcomed and
// SidebarDefault.settle that the app ran before (Prefs.swift), so it is read
// through `glyph` below instead.

enum ManifoldDefaults {
    static let values: [String: Any] = [
        // Downloads open in a popover under the button, not in a tab.
        "downloads.open": "popover",
        // Links from other apps in a small window, which finds a tab already
        // open on that page.
        "links.little": true,
        "links.little.tabs": true,
        // Passwords: the keychain's own, not saved by the browser.
        "passwords.save": false,
        // Pins: rows under the squares, and folders among the rows, as Zen
        // and Arc keep them.
        "pins.list": true,
        "pins.folders": true,
        // Every profile's spaces in one window.
        "profiles.oneWindow": true,
        // Reading mode follows light and dark, and reads twin pages as one.
        "reader.follows": true,
        "reader.twins": true,
        // The column: what plays in another tab, at its foot; this width.
        "sidebar.player": true,
        "sidebar.width": 273.5,
        "spaces": true,
        // Tabs: new ones at the top of the tabs, under the pins, the row
        // that makes them there too; the title on the tab you're on; a new
        // tab left when the last one closes; reading time shown.
        "tabs.newPlace": "top",
        "tabs.address": false,
        "tabs.newAfterLast": true,
        "tabs.reading": true,
        // One button per space at the column's foot, every profile's
        // (SpaceStrip.swift).
        "spaces.buttons": true,
        // Lighter motion.
        "motion.light": true,
        // Each window opens on a new tab at launch (ManifoldLaunch.swift).
        "manifold.launchBlank": true,
        // The New Tab row stands for the empty tab (NewTabRow.swift).
        "manifold.newTabRow": true,
        // Closing a tab with nothing to go back to opens a new tab
        // (CloseToNewTab.swift).
        "manifold.closeToNewTab": true,
        // Tab groups are folders of pinned rows (GroupsAsFolders.swift), and
        // pins sleep like other tabs (PinSleep.swift).
        "manifold.groupsAreFolders": true,
        "manifold.folderPinsSleep": true,
        // One page in every window (SharedPages.swift).
        "manifold.sharedPages": true,
        // Extensions see every space's tabs (ExtensionSpaces.swift).
        "manifold.extensionSpaces": true,
    ]

    /// Pins drawn as their sites' icons, not letters (Preferences.glyph).
    static var glyph: Glyph? { Store.testing ? nil : .icons }

    /// Whether Pin Tab makes a row, and Pin Tab as Square a square: while the
    /// pinned rows show, as in Arc and Zen, where the squares are the
    /// profile's favourites (SharedPins.swift). Upstream's way round, a square
    /// first, in a test run, which upstream's tests check.
    @MainActor static func pinsRows(_ prefs: Preferences, testing: Bool = Store.testing) -> Bool {
        prefs.showsPinRows && !testing
    }

    /// Store.settings, as it is made for the app.
    static func register(on store: UserDefaults) {
        guard !Store.testing else { return }
        store.register(defaults: values)
        carryOverExtensionSites(in: store)
    }

    /// Where each extension runs was the fork's own until upstream's came
    /// (ExtensionSiteAccess.swift). A choice saved the fork's way
    /// ("manifold.extensionSites.<id>") is written once as upstream's, so
    /// an extension kept to some sites stays so: "on specific sites" and
    /// "when you click it" become upstream's Some sites and On click, with
    /// the same sites. Upstream has no list of sites never to run on.
    static func carryOverExtensionSites(in store: UserDefaults) {
        let prefix = "manifold.extensionSites."
        for (key, value) in store.dictionaryRepresentation() where key.hasPrefix(prefix) {
            let id = String(key.dropFirst(prefix.count))
            defer { store.removeObject(forKey: key) }
            guard store.object(forKey: "extensions.sites.\(id)") == nil,
                  let old = value as? [String: Any], let access = old["access"] as? String else { continue }
            let mode = access == "some" ? "some" : access == "click" ? "click" : nil
            guard let mode else { continue }
            store.set(["mode": mode, "hosts": old["sites"] as? [String] ?? []], forKey: "extensions.sites.\(id)")
        }
    }
}
