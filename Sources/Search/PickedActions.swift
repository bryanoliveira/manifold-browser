import Foundation

// Manifold: a tab's menu, opened on one of several tabs picked with ⌘ or ⇧,
// acts on all of them. Upstream already carries the picked tabs in a drag,
// into a group, side by side and closed; here the rest follow: pinning and
// unpinning, a pin's shape, folders, shared pins, another space or window,
// duplicating, muting and putting to sleep. The menu bar's Pin Tab does the
// same when the tab on screen is among those picked. Opened on a tab that
// isn't picked, every item acts on that tab alone, as upstream's does.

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

    /// Unpinned and closed, all remembered as one for ⇧⌘T.
    func deletePicked(_ tab: Tab) {
        let going = picked(with: tab).filter { $0.pin != nil }
        guard going.count > 1 else {
            unpin(tab)
            close(tab)
            return
        }
        for each in going.reversed() { unpin(each) }
        closePickedTabs()
    }

    func setListedPicked(_ tab: Tab, _ listed: Bool) {
        let going = picked(with: tab).filter { $0.pin != nil && $0.listed != listed }
        // Rows go to the head of the rows: the last first keeps their order.
        for each in listed ? going.reversed() : going { setListed(each, listed) }
    }

    /// Into a folder there is, in the row's order, after what it holds.
    func movePinPicked(_ tab: Tab, into folder: UUID?) {
        for each in picked(with: tab) where each.pin != nil && takesFolder(each) && each.pinFolder != folder {
            movePin(each, into: folder)
        }
    }

    /// A new folder holding every picked row that may go in one.
    func newPinFolderPicked(holding tab: Tab) {
        guard let made = newPinFolder(holding: tab) else { return }
        for each in picked(with: tab) where each !== tab && each.pin != nil && takesFolder(each) {
            movePin(each, into: made)
        }
    }

    func shareEverywherePicked(_ tab: Tab, _ everywhere: Bool) {
        for each in picked(with: tab) where each.pin != nil && each.everywhere != everywhere {
            if everywhere { shareEverywhere(each) } else { keepHere(each) }
        }
    }

    /// To another space. `then` runs once, after the last of them has gone,
    /// so New Space… switches only when every tab is there.
    func movePicked(_ tab: Tab, toSpace id: UUID, then: (() -> Void)? = nil) {
        let going = picked(with: tab).filter { !$0.everywhere }
        guard going.count > 1 else { return move(tab, toSpace: id, then: then) }
        var left = going.count
        for each in going {
            move(each, toSpace: id) {
                left -= 1
                if left == 0 { then?() }
            }
        }
    }

    /// To another window, or all into one new window.
    func movePickedToWindow(_ tab: Tab, _ target: Browser?) {
        let going = picked(with: tab).filter { $0.pin == nil && !$0.bench }
        guard going.count > 1, let first = going.first else { return moveToWindow(tab, target) }
        moveToWindow(first, target)
        guard let destination = target ?? Browsers.all.first(where: { $0 !== self && $0.tabs.contains { $0.id == first.id } })
        else { return }
        for each in going.dropFirst() { moveToWindow(each, destination) }
    }

    /// Each page again, beside itself, behind the one on screen.
    func duplicatePicked(_ tab: Tab) {
        let going = picked(with: tab).filter(\.isWeb)
        guard going.count > 1 else {
            select(tab)
            duplicate()
            return
        }
        for each in going {
            if let url = each.address { open(url, foreground: false, from: each) }
        }
    }

    /// All muted, or all heard, as the tab the menu was opened on goes.
    func toggleMutePicked(_ tab: Tab) {
        let muting = !tab.muted
        for each in picked(with: tab) where each.muted != muting { each.toggleMute() }
    }

    /// Each let go of that may be. One tab says why it stays awake, as
    /// upstream's item does; of several, those that must stay just stay.
    func sleepPicked(_ tab: Tab) {
        let going = picked(with: tab)
        guard going.count > 1 else {
            return sleep(tab) { [weak self] outcome in
                if outcome != "asleep" { self?.announce("Stays awake: \(outcome)") }
            }
        }
        for each in going where awake(because: each) == nil { sleep(each) }
    }

    /// Put to Sleep is open while any of them may sleep.
    func canSleepPicked(_ tab: Tab) -> Bool {
        picked(with: tab).contains { awake(because: $0) == nil }
    }
}
