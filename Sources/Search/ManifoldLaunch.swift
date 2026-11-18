import Foundation

// Manifold: each window opens on a new, empty tab at launch, beside its
// pins, rather than on the tab last in front, and nothing else loads until
// it is picked. The tabs are all there, asleep. Settings › Spaces & Pins ›
// Open on a new tab; on by default (ManifoldDefaults.swift), and off in a
// test run, so upstream's tests see upstream's launch.
//
// Only at launch: the first time each window restores its row, within the
// first seconds after the first does. A window opened later, or a space gone
// to later, shows its tab in front as before.

@MainActor
enum ManifoldLaunch {
    nonisolated static let key = "manifold.launchBlank"
    private static let started = ProcessInfo.processInfo.systemUptime
    private static var restored = Set<ObjectIdentifier>()

    /// Browser.restoreSession: whether this restore puts a new tab in front.
    static func opensBlank(_ browser: Browser) -> Bool {
        guard Store.settings.bool(forKey: key), !browser.isPopup,
              restored.insert(ObjectIdentifier(browser)).inserted,
              ProcessInfo.processInfo.systemUptime - started < 10 else { return false }
        // The new tab is made at the end of the row (Browser.frontBlank);
        // with new tabs at the top, it goes there once it is.
        DispatchQueue.main.async { [weak browser] in
            guard let browser, browser.prefs.newTabPlace == .top, let blank = browser.active, blank.isBlank else { return }
            browser.moveDisplayedTab(blank, to: browser.placeForFront())
        }
        return true
    }
}
