import Foundation

// Manifold: what several tabs picked with ⌘ or ⇧ do together, beyond what
// upstream's menu for them does (TabBar's manyMenu, MovePicked.swift): the
// menu bar's Pin Tab and Unpin Tab act on all of them when the tab on screen
// is among those picked, and a drag across the line between pins and tabs
// takes all of them, in their order.

extension Browser {
    /// The tab the menu was opened on, or, when it is one of several picked,
    /// every picked tab in the row's order.
    func picked(with tab: Tab) -> [Tab] {
        guard selectedTabIDs.contains(tab.id) else { return [tab] }
        let all = tabs.filter { selectedTabIDs.contains($0.id) }
        return all.count > 1 ? all : [tab]
    }

    /// A menu item's title: as upstream writes it for one tab, and with the
    /// number for several ("Pin 3 Tabs", "Pin 3 Tabs as Squares").
    func pickedTitle(_ one: String, _ verb: String, _ tail: String = "", with tab: Tab,
                     of kind: (Tab) -> Bool = { _ in true }) -> String {
        let count = picked(with: tab).filter(kind).count
        return count > 1 ? "\(verb) \(count) Tabs" + (tail.isEmpty ? "" : " \(tail)") : one
    }

    func pinPicked(_ tab: Tab, listed: Bool) {
        // Each after the last pin of its shape: in the row's order.
        for each in picked(with: tab) where each.pin == nil && each.isWeb && !each.shy { pin(each, listed: listed) }
    }

    func unpinPicked(_ tab: Tab) {
        // Each to the head of the tabs: the last first keeps their order.
        for each in picked(with: tab).reversed() where each.pin != nil { unpin(each) }
    }
}

// MARK: - carried across the column

extension Browser {
    /// A tab carried across the line between pins and tabs and let go there
    /// (the column's `land`): it and every tab carried with it (see
    /// `carried`), in the row's order from the place shown. `listed`: onto
    /// the pinned rows; `folderPlace`: the place among the folders shown.
    func landPicked(_ tab: Tab, onto target: PinDrop.Target, folderPlace: PinTree.Place?) {
        let going = carried(with: tab)
        var placed = 0
        switch target {
        case .squares(let at):
            for each in going where pinDropped(each, listed: false, at: at + placed) { placed += 1 }
        case .listed(let at):
            for each in going where pinDropped(each, listed: true, at: at + placed) { placed += 1 }
            guard showsPinFolderRows else { break }
            // upstream's movePin carries the other picked rows itself.
            if let place = folderPlace { movePin(tab, to: place) } else { arrangePinFolders() }
        case .loose(let drawn):
            let at = NewTabRow.place(drawn, in: self)
            // Each to the same place, the last first: upstream's move there
            // carries the picked tabs already unpinned along with it, so the
            // block keeps its order.
            for each in going.reversed() { unpinDropped(each, at: at) }
        case .group(let id):
            for each in going { unpinDropped(each, at: 0, group: id) }
        }
    }
}
