import Foundation

// Manifold: a tab group made a folder of pinned rows, as Zen keeps its
// folders of pinned tabs. A Zen space brought over before pinned rows were on
// came in as tab groups of plain tabs, below the line; as folders they sit
// among the pinned rows, where they can be carried between single pins
// (PinOrder.swift). From a group's menu: Pin Group as Folder, or Pin Every
// Group as a Folder for the whole space. Nothing is closed or loaded.

extension Browser {
    /// Every tab in the group pinned as a row in a new folder of its name,
    /// in its order, the folder folded if the group was, last among the
    /// pinned rows. The group goes. Turns on pinned rows' folders if off.
    func pinGroupAsFolder(_ id: UUID) {
        guard let group = tabGroups.first(where: { $0.id == id }) else { return }
        let members = tabs.filter { $0.groupID == id && $0.pin == nil && !$0.shy && $0.page == nil }
        guard !members.isEmpty else { return }
        objectWillChange.send()
        if !prefs.listsPins { prefs.listsPins = true }
        if !prefs.pinFolders { prefs.pinFolders = true }
        var folders = pinFolders
        let rows = listedPins.filter { !$0.everywhere }
        let top = PinOrder.interleave(pins: rows.filter { $0.pinFolder == nil }.map { $0.pinID ?? $0.id },
                                      folders: folders.filter { $0.parent == nil })
        let folder = PinFolder(id: UUID(), name: group.name, collapsed: group.collapsed, after: top.last?.id)
        folders.append(folder)
        PinFolders.set(spaceID, folders, from: self)
        for tab in members {
            tab.groupID = nil
            tab.pin = tab.monogram
            tab.home = tab.pending ?? tab.address
            tab.listed = true
            tab.pinFolder = folder.id
        }
        tabGroups.removeAll { $0.id == id }
        arrangePinFolders()
        writeSession(now: true)
    }

    /// Every group of this space, each its own folder, in the groups' order.
    func pinEveryGroupAsFolder() {
        for group in tabGroups { pinGroupAsFolder(group.id) }
    }
}
