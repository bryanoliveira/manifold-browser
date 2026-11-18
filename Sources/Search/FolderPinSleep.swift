import Foundation

// Manifold: a pinned row inside a folder sleeps like any other tab. Upstream
// keeps every pin awake in the space on screen, since a pin is one of the
// few pages you keep at hand. A folder can hold hundreds of rows, which were
// tab groups before (GroupsAsFolders.swift): each one opened stayed loaded
// until you left the space. Now one left alone sleeps after the same wait as
// the tabs beside it, unless its site may send notifications. Pins outside
// folders, the squares and the rows at the top level, stay awake as upstream
// keeps them. Zen's unloader treats its pinned tabs the same way.
//
// Settings › Tabs › Pinned rows in folders sleep; on by default
// (ManifoldDefaults.swift), off in a test run.

@MainActor
enum FolderPinSleep {
    nonisolated static let key = "manifold.folderPinsSleep"

    static var on: Bool { Store.settings.bool(forKey: key) }

    /// Browser.awake(because:): true when this pin may sleep as an ordinary
    /// tab would, the rest of the checks deciding.
    static func sleeps(_ tab: Tab, in browser: Browser) -> Bool {
        on && tab.pin != nil && tab.listed && tab.pinFolder != nil && !tab.everywhere && !browser.mayNotify(tab)
    }
}
