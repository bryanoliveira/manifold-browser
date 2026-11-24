import Foundation

/// Settings › Tabs › Pinned rows in folders sleep. Individual pins can also
/// be kept awake from their context menu, in any folder or space.
@MainActor
enum FolderPinSleep {
    nonisolated static let key = "manifold.folderPinsSleep"
    static var on: Bool { Store.settings.bool(forKey: key) }
}
