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
        // Pins: rows under the squares.
        "pins.list": true,
        // Every profile's spaces in one window.
        "profiles.oneWindow": true,
        // Reading mode follows light and dark, and reads twin pages as one.
        "reader.follows": true,
        "reader.twins": true,
        // The column: what plays in another tab, at its foot; this width.
        "sidebar.player": true,
        "sidebar.width": 273.5,
        "spaces": true,
        // Tabs: the title on the tab you're on; links opened in front beside
        // their page; ⌘T at the end; reading time shown.
        "tabs.address": false,
        "tabs.frontBeside": true,
        "tabs.newAfterLast": true,
        "tabs.reading": true,
        // Lighter motion.
        "motion.light": true,
        // One page in every window (SharedPages.swift).
        "manifold.sharedPages": true,
    ]

    /// Pins drawn as their sites' icons, not letters (Preferences.glyph).
    static var glyph: Glyph? { Store.testing ? nil : .icons }

    /// Store.settings, as it is made for the app.
    static func register(on store: UserDefaults) {
        guard !Store.testing else { return }
        store.register(defaults: values)
    }
}
