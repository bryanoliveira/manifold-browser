import Foundation

// Manifold: folders among the pinned rows in any place, between single rows,
// as Zen and Arc keep them. Upstream draws each level's folders first, then
// its pins (PinTree.lines). Here a folder may say what it follows at its
// level (PinFolder.after): a pin, by its pin id, or another folder. One that
// says nothing stays where upstream puts it, so a file from before reads as
// it did, and upstream reads the field as nothing.
//
// The pins' own order never changes here; only where the folders sit among
// them. A pin let go right after the one a folder follows takes that place
// (the folder now follows it), a folder carried over a pin's lower half
// follows that pin and over its upper half the line before it, and a folder
// whose pin has gone (unpinned, closed, moved away) follows whatever came
// before that pin, from the order as last drawn.

enum PinOrder {
    enum Sibling: Equatable {
        case pin(UUID)
        case folder(UUID)
        var id: UUID {
            switch self {
            case .pin(let id), .folder(let id): id
            }
        }
    }

    /// One level's folders and pins, in the order drawn: the folders that
    /// follow nothing first, in their order, then the pins, each anchored
    /// folder right after what it follows (after any placed there before
    /// it). A folder whose anchor isn't on this level joins the first ones.
    static func interleave(pins: [UUID], folders: [PinFolder]) -> [Sibling] {
        var out: [Sibling] = folders.filter { $0.after == nil }.map { .folder($0.id) } + pins.map { .pin($0) }
        var leading = folders.filter { $0.after == nil }.count
        var pending = folders.filter { $0.after != nil }
        // What each placed folder ended up following, for those after it.
        var placedAfter: [UUID: UUID] = [:]
        var moved = true
        while moved, !pending.isEmpty {
            moved = false
            for folder in pending {
                guard let anchor = folder.after, let at = out.firstIndex(where: { $0.id == anchor }) else { continue }
                var spot = at + 1
                while spot < out.count, case .folder(let id) = out[spot], placedAfter[id] == anchor { spot += 1 }
                out.insert(.folder(folder.id), at: spot)
                placedAfter[folder.id] = anchor
                pending.removeAll { $0.id == folder.id }
                moved = true
            }
        }
        for folder in pending {
            out.insert(.folder(folder.id), at: leading)
            leading += 1
        }
        return out
    }

    // MARK: - keeping a folder's place when what it followed goes

    /// Each space's levels as last drawn, by the folder holding them (nil:
    /// the top), in the ids `interleave` used.
    @MainActor private static var drawn: [UUID: [UUID?: [UUID]]] = [:]

    /// The folders with each one whose anchor left its level following the
    /// nearest line before it, as the level was last drawn, and the levels
    /// as they are now kept for next time. A change is saved after this
    /// drawing, never during it.
    @MainActor
    static func repaired(_ folders: [PinFolder], pins: [(id: UUID, folder: UUID?)], space: UUID,
                         save: @escaping ([PinFolder]) -> Void) -> [PinFolder] {
        var folders = folders
        let known = Set(folders.map(\.id))
        let home = { (folder: UUID?) -> UUID? in folder.flatMap { known.contains($0) ? $0 : nil } }
        let before = drawn[space] ?? [:]
        var changed = false
        for index in folders.indices {
            guard let anchor = folders[index].after else { continue }
            let level = folders[index].parent
            let here = Set(pins.filter { home($0.folder) == level }.map(\.id))
                .union(folders.filter { $0.parent == level && $0.id != folders[index].id }.map(\.id))
            guard !here.contains(anchor) else { continue }
            let last = before[level] ?? []
            let earlier = last.firstIndex(of: anchor).map { last[..<$0].reversed() } ?? []
            folders[index].after = earlier.first(where: { here.contains($0) })
            changed = true
        }
        var levels: [UUID?: [UUID]] = [:]
        for level in Set(folders.map(\.parent) + pins.map { home($0.folder) }) {
            let ids = pins.filter { home($0.folder) == level }.map(\.id)
            levels[level] = interleave(pins: ids, folders: folders.filter { $0.parent == level }).map(\.id)
        }
        drawn[space] = levels
        if changed {
            let repaired = folders
            DispatchQueue.main.async { save(repaired) }
        }
        return folders
    }

    // MARK: - moving

    /// A pin let go right after `anchor`: the folders that followed `anchor`
    /// follow it now, so it lands where it was let go, not past them.
    static func follow(_ anchor: UUID, by pin: UUID, in folders: [PinFolder]) -> [PinFolder] {
        folders.map { folder in
            var folder = folder
            if folder.after == anchor { folder.after = pin }
            return folder
        }
    }

    /// Where a folder carried among the rows goes, from the place the
    /// column worked out for it (PinTree.place, in its pins' ids): beside a
    /// pin, into a folder, first at the top, or last. Nil when it can't go
    /// there: into itself or a folder inside it, or deeper than allowed.
    static func placing(_ id: UUID, at place: PinTree.Place, pins: [(id: UUID, folder: UUID?)],
                        folders: [PinFolder]) -> [PinFolder]? {
        guard let index = folders.firstIndex(where: { $0.id == id }),
              PinTree.canMove(id, into: place.folder, in: folders) else { return nil }
        var folders = folders
        // Out of its old place: what followed it follows what it followed.
        let old = folders[index]
        for other in folders.indices where folders[other].after == id { folders[other].after = old.after }
        let level = place.folder
        let levelPins = pins.filter { $0.folder == level }.map(\.id)
        let siblings = interleave(pins: levelPins, folders: folders.filter { $0.parent == level && $0.id != id }).map(\.id)
        let after: UUID?
        if let anchor = place.anchor, let at = siblings.firstIndex(of: anchor) {
            after = place.after ? anchor : (at > 0 ? siblings[at - 1] : nil)
            // Right after `anchor`: what followed it follows this folder.
            if place.after {
                for other in folders.indices where folders[other].id != id && folders[other].after == anchor {
                    folders[other].after = id
                }
            }
        } else if place.anchor == nil, place.folder != nil {
            // Into a folder, over its heading: first in it, as upstream puts it.
            after = nil
        } else {
            // Last at the top: after everything there.
            after = siblings.last
        }
        folders[index].parent = level
        folders[index].after = after
        return folders
    }
}

extension Browser {
    /// A folder carried among the pinned rows, let go at `place`.
    func placePinFolder(_ id: UUID, at place: PinTree.Place) {
        let rows = listedPins.filter { !$0.everywhere }
        // The column's places name pins by their tabs; a folder's anchor is
        // a pin's own id, which a relaunch keeps.
        let pinID = { (tab: Tab.ID?) -> UUID? in tab.map { tab in rows.first { $0.id == tab }?.pinID ?? tab } }
        let named = PinTree.Place(folder: place.folder, anchor: pinID(place.anchor), after: place.after)
        let pins = rows.map { ($0.pinID ?? $0.id, $0.pinFolder) }
        guard let folders = PinOrder.placing(id, at: named, pins: pins, folders: pinFolders) else { return }
        objectWillChange.send()
        PinFolders.set(spaceID, folders, from: self)
        arrangePinFolders()
        writeSession(now: true)
    }

    /// After `movePin`: a pin let go right after another takes the place of
    /// the folders that followed that one.
    func pinFollows(_ tab: Tab, after anchor: Tab.ID) {
        guard let anchorPin = tabs.first(where: { $0.id == anchor })?.pinID, let pin = tab.pinID else { return }
        let folders = PinOrder.follow(anchorPin, by: pin, in: pinFolders)
        guard folders != pinFolders else { return }
        PinFolders.set(spaceID, folders, from: self)
    }
}
