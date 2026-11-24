import Foundation

/// Manifold: pins sleep like other tabs. Upstream keeps every pin in the
/// space on screen awake, and with groups made folders (GroupsAsFolders.swift)
/// a space can hold hundreds of pinned rows. Here each pin follows the tab
/// sleep timer, as a tab does, unless its site may send notifications; a pin
/// to keep running is kept so with upstream's Keep This Site Awake, in its
/// Site Information card. Off, upstream's rule (`pinKept` in Sleep.swift).
/// Settings › Tabs › Pins sleep like other tabs; the key is the one the
/// setting had when it was for folder rows only.
@MainActor
enum PinSleep {
    nonisolated static let key = "manifold.folderPinsSleep"
    static var on: Bool { Store.settings.bool(forKey: key) }
}
