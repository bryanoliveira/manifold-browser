import Foundation

// Manifold: each window opens on a new, empty tab at launch, beside its
// pins, rather than on the tab last in front, and nothing else loads until
// it is picked. The tabs are all there, asleep. Settings › Spaces & Pins ›
// Open on a new tab; on by default (ManifoldDefaults.swift), and off in a
// test run, so upstream's tests see upstream's launch.
//
// At launch: the first time each window restores its row, within the first
// seconds after the first does. And a window opened with ⌘N: upstream gives
// it one empty tab, but with one page in every window (SharedPages.swift) it
// joined the space's row on the tab in front of the window it came from,
// and, being in front, took that page live from it: a call left its window
// for the new one. It opens on the row's empty tab, or a new one. A space
// gone to later shows its tab in front as before.

@MainActor
enum ManifoldLaunch {
    nonisolated static let key = "manifold.launchBlank"
    private static let started = ProcessInfo.processInfo.systemUptime
    private static var restored = Set<ObjectIdentifier>()

    /// Set while ⌘N makes its window (Browsers.newWindow), whose row is
    /// restored as it is made.
    private static var making = false

    /// ⌘N's window, made: it opens on a new tab.
    static func fresh(_ make: () -> Browser) -> Browser {
        making = Store.settings.bool(forKey: key)
        defer { making = false }
        return make()
    }

    /// SharedPages.join: whether the window joining a row is ⌘N's, and so
    /// opens on its empty tab rather than the tab in front elsewhere.
    static var joinsBlank: Bool { making }

    /// After the row is shown with a new tab made at its end
    /// (Browser.frontBlank): with new tabs at the top, it goes there.
    static func placeBlank(_ browser: Browser) {
        DispatchQueue.main.async { [weak browser] in
            guard let browser, browser.prefs.newTabPlace == .top, let blank = browser.active, blank.isBlank else { return }
            browser.moveDisplayedTab(blank, to: browser.placeForFront())
        }
    }

    /// Browser.restoreSession: whether this restore puts a new tab in front.
    static func opensBlank(_ browser: Browser) -> Bool {
        guard Store.settings.bool(forKey: key), !browser.isPopup,
              restored.insert(ObjectIdentifier(browser)).inserted,
              ProcessInfo.processInfo.systemUptime - started < 10 else { return false }
        placeBlank(browser)
        return true
    }
}
