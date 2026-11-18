import Foundation

// Manifold: tab groups are folders. Upstream has two ways of keeping tabs
// together. A group holds ordinary tabs below the line, in one window. A
// folder holds pinned rows above it, in every window of the space, each row
// with a page to go back to, folders inside folders. A folder does all a
// group does, so here there are only folders, as in Arc and Zen.
//
// With this on, upstream's groups are off (Prefs.usesTabGroups): no group
// headings, no Move to Group in a tab's menu. Any group a space still holds,
// kept from before or brought in by an import, becomes a folder of pinned
// rows the first time the space is on screen, by Pin Every Group as a Folder
// (GroupToFolder.swift): same name, same order, folded if the group was.
// Nothing is closed or loaded. Rows in folders sleep like other tabs
// (FolderPinSleep.swift), as the grouped tabs did.
//
// Settings › Tabs › Tab groups become folders; on by default
// (ManifoldDefaults.swift), off in a test run, so upstream's tests see
// upstream's groups. Turned off, groups come back at the next launch; the
// folders made stay folders.

@MainActor
enum GroupsAsFolders {
    nonisolated static let key = "manifold.groupsAreFolders"

    nonisolated static var on: Bool { Store.settings.bool(forKey: key) }

    /// The browsers with a conversion waiting for the next turn.
    private static var waiting: Set<ObjectIdentifier> = []

    /// Browser.tabGroups changed: a space came on screen, or a group was
    /// made. Its groups become folders once the change has settled, if the
    /// same space is still on screen then.
    static func changed(_ browser: Browser) {
        guard on, !browser.tabGroups.isEmpty, waiting.insert(ObjectIdentifier(browser)).inserted else { return }
        let space = browser.spaceID
        DispatchQueue.main.async { [weak browser] in
            guard let browser else { return }
            waiting.remove(ObjectIdentifier(browser))
            guard browser.spaceID == space else { return }
            browser.pinEveryGroupAsFolder()
        }
    }
}
