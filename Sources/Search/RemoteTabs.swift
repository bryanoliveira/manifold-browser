import Foundation

// Manifold: your Mac's open tabs and pins, triaged from the iPhone.
//
// Manifold for iPhone syncs through the same folder as the Macs (Sync.swift),
// and that folder's format leaves open tabs out. So each Mac also writes, in
// the folder Sync makes ("Manifold Sync"), a file of its own with what it has
// open, and reads the iPhone's requests about them:
//
//   tabs/<this Mac>.json      written by this Mac only: every space of every
//                             profile, its open tabs in the row's order and
//                             its pins with their folders, and what became of
//                             each request (RemoteTabsFile).
//   requests/<iPhone>.json    written by an iPhone only: close this tab,
//                             unpin that pin (RemoteRequests).
//
// A tab is named by its space and its address, since a tab's id is made anew
// at each launch; a pin by its own id. A request is carried out on this
// Mac's next pass, only if the tab still shows that address, and never on a
// tab that is busy (playing sound, on a call, downloading, a question
// waiting: Browser.busy). A closed tab goes where any close goes (⇧⌘T,
// Recently Closed). A pin is taken out of the pin lists, as a pin another Mac
// removed is (Pins.adopt), which closes it in every window. The outcome of
// each request goes back in this Mac's file, for the iPhone to show and to
// forget the request.
//
// What it costs: run at each pass of Sync (every 30 seconds, a moment after
// a space, pin or bookmark changes, and a moment after an iPhone's requests
// arrive). A space not open in any window
// is read from its file, which is only done when that file changed. The file
// is written only when what it holds changed, and at most every 25 seconds
// unless an outcome waits: with 3,000 tabs, putting the list together and
// comparing it takes under a millisecond, and writing it about 7 ms and
// 600 KB. Private tabs are never listed.

struct RemoteTabsFile: Codable, Equatable {
    var format: Int
    var device: String
    var name: String
    var written: Double
    var spaces: [RemoteSpace]
    var folders: [RemoteFolder]
    var tabs: [RemoteTab]
    var results: [RemoteResult]
}

struct RemoteSpace: Codable, Equatable {
    var id: UUID
    var name: String
    var profile: String
    var icon: String
    var colour: Int
}

struct RemoteFolder: Codable, Equatable {
    var id: UUID
    var space: UUID
    var name: String
    var parent: UUID?
}

/// An open tab, or a pin (`pin` its id). A pin every space of its profile
/// shows has no space and `shared` set.
struct RemoteTab: Codable, Equatable {
    var space: UUID?
    var url: String
    var title: String
    var pin: UUID?
    var shared: Bool?
    /// For a shared pin, the profile whose spaces all show it, named as
    /// RemoteSpace.profile names it.
    var profile: String?
    var folder: UUID?
    /// When it was last looked at, seconds since 1970.
    var touched: Double?
    /// It holds a page now.
    var awake: Bool?
}

struct RemoteResult: Codable, Equatable {
    var id: UUID
    /// "closed", "unpinned", "missing" (no such tab or pin any more, or its
    /// address changed) or "busy" (left open: playing sound, on a call…).
    var outcome: String
}

struct RemoteRequests: Codable {
    var format: Int
    var device: String
    var name: String?
    var written: Double
    var requests: [RemoteRequest]
}

struct RemoteRequest: Codable {
    var id: UUID
    /// The Mac it is for (RemoteTabsFile.device).
    var mac: String
    /// "close" a tab, by `space` and `url`; "unpin" a pin, by `pin`.
    var action: String
    var space: UUID?
    var url: String?
    var pin: UUID?
    var at: Double
}

@MainActor
enum RemoteTabs {
    static let format = 1
    /// The outcomes sent back, newest last: enough for any iPhone to have
    /// seen its own before they go.
    private static let kept = 500
    /// The requests handled, remembered longer than their outcomes are sent,
    /// so a request whose outcome went is never carried out again.
    private static let remembered = 10_000
    private static var handled: [UUID] = {
        (try? Data(contentsOf: Store.file("remote-tabs-handled.json"))).flatMap { try? JSONDecoder().decode([UUID].self, from: $0) } ?? []
    }()

    private static var results: [RemoteResult] = {
        (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode([RemoteResult].self, from: $0) } ?? []
    }()
    private static var stateFile: URL { Store.file("remote-tabs.json") }
    private static var lastWritten: RemoteTabsFile?
    private static var lastWrite = Date.distantPast
    /// Saved rows read from their files, by space, with the file's date.
    private static var saved: [UUID: (date: Date, shape: Session.Shape)] = [:]

    /// Called by Sync.pass with the folder Sync makes.
    static func pass(root: URL, device: String, name: String) {
        let requests = root.appendingPathComponent("requests", isDirectory: true)
        watch(requests)
        answer(requests, device: device)
        publish(root.appendingPathComponent("tabs", isDirectory: true), device: device, name: name)
    }

    /// Sync turned off: this Mac's file leaves the folder.
    static func remove(root: URL, device: String) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent("tabs").appendingPathComponent(device + ".json"))
        lastWritten = nil
        watcher?.cancel()
        watcher = nil
    }

    /// The requests folder, watched: an iPhone's file arriving there runs a
    /// pass a moment later, without waiting for the half-minute one.
    private static var watcher: DispatchSourceFileSystemObject?
    private static var watched: URL?
    private static func watch(_ folder: URL) {
        guard watched != folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        watcher?.cancel()
        let handle = open(folder.path, O_EVTONLY)
        guard handle >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: [.write, .rename, .extend], queue: .main)
        source.setEventHandler {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { Sync.shared.pass() } }
        }
        source.setCancelHandler { Darwin.close(handle) }
        source.resume()
        watcher = source
        watched = folder
    }

    // MARK: - what is open

    private static func publish(_ folder: URL, device: String, name: String) {
        var file = RemoteTabsFile(format: format, device: device, name: name, written: 0,
                                  spaces: [], folders: [], tabs: [], results: results)
        var sharedSeen = Set<UUID>()
        for space in Spaces.read() {
            let profile = space.profileID
            file.spaces.append(RemoteSpace(id: space.id, name: space.name, profile: Profiles.shared.profile(profile).name,
                                           icon: space.symbol, colour: space.colour))
            for folder in PinFolders.folders(space.id) where !folder.isLive {
                file.folders.append(RemoteFolder(id: folder.id, space: space.id, name: folder.name, parent: folder.parent))
            }
            let live = liveTabs(of: space)
            let awake = Dictionary((live ?? []).compactMap { tab in tab.pinID.map { ($0, tab.built != nil) } },
                                   uniquingKeysWith: { a, _ in a })
            for pin in Pins.shared(profile) where sharedSeen.insert(pin.id).inserted {
                file.tabs.append(RemoteTab(space: nil, url: pin.home, title: pin.name ?? pin.title, pin: pin.id,
                                           shared: true, profile: Profiles.shared.profile(profile).name, awake: awake[pin.id]))
            }
            for pin in Pins.defs(space.id) {
                file.tabs.append(RemoteTab(space: space.id, url: pin.home, title: pin.name ?? pin.title, pin: pin.id,
                                           folder: pin.folder, awake: awake[pin.id]))
            }
            if let live {
                for tab in live where tab.pin == nil && !tab.shy && !tab.bench {
                    guard let url = address(of: tab) else { continue }
                    file.tabs.append(RemoteTab(space: space.id, url: url, title: tab.name ?? tab.title,
                                               touched: tab.touched.timeIntervalSince1970, awake: tab.built != nil))
                }
            } else if let shape = savedRow(space) {
                for entry in shape.tabs where entry.pin == nil && !entry.url.isEmpty && entry.url != "about:blank" {
                    file.tabs.append(RemoteTab(space: space.id, url: entry.url, title: entry.name ?? entry.title,
                                               touched: entry.touched?.timeIntervalSince1970, awake: false))
                }
            }
        }
        guard file != lastWritten else { return }
        // At most every 25 seconds (a 3,000-tab list is about 600 KB for
        // iCloud to carry), unless an outcome waits for the iPhone.
        guard file.results != lastWritten?.results || Date().timeIntervalSince(lastWrite) > 25 else { return }
        var stamped = file
        stamped.written = Date().timeIntervalSince1970
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(stamped) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try data.write(to: folder.appendingPathComponent(device + ".json"), options: .atomic)
            lastWritten = file
            lastWrite = Date()
        } catch {}
    }

    /// The address a tab is listed and found by: its page's, or the one it
    /// will load when looked at.
    private static func address(of tab: Tab) -> String? {
        guard let url = tab.address ?? tab.pending, let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" || scheme == "file" else { return nil }
        return url.absoluteString
    }

    /// The windows of a space's profile, oldest first.
    private static func windows(of space: Space) -> [Browser] {
        Browsers.all.filter { $0.profileID == space.profileID && !$0.isPopup }
    }

    /// The space's row as some window holds it now: on screen, or put aside
    /// while another space is. Nil when no window holds it.
    private static func liveTabs(of space: Space) -> [Tab]? {
        let held = windows(of: space)
        if let showing = held.first(where: { $0.spaceID == space.id }) { return showing.tabs }
        return held.lazy.compactMap { $0.parked[space.id]?.tabs }.first
    }

    /// A space no window holds, as its file has it: read again only when the
    /// file changed.
    private static func savedRow(_ space: Space) -> Session.Shape? {
        let file = Store.file(space.id == Space.firstID ? "session.json" : "session-\(space.id.uuidString).json")
        let date = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date) ?? .distantPast
        if let kept = saved[space.id], kept.date == date { return kept.shape }
        let shape = windows(of: space).first?.readRow(space.id) ?? Session.read(space: space.id)
        saved[space.id] = (date, shape)
        return shape
    }

    // MARK: - what the iPhone asked

    private static func answer(_ folder: URL, device: String) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let done = Set(handled).union(results.map(\.id))
        var changed = false
        for name in names where name.hasSuffix(".json") {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)),
                  let asked = try? JSONDecoder().decode(RemoteRequests.self, from: data), asked.format == format else { continue }
            for request in asked.requests where request.mac == device && !done.contains(request.id) {
                results.append(RemoteResult(id: request.id, outcome: carry(request)))
                handled.append(request.id)
                changed = true
            }
        }
        guard changed else { return }
        if results.count > kept { results.removeFirst(results.count - kept) }
        if handled.count > remembered { handled.removeFirst(handled.count - remembered) }
        if let data = try? JSONEncoder().encode(results) { try? data.write(to: stateFile, options: .atomic) }
        if let data = try? JSONEncoder().encode(handled) { try? data.write(to: Store.file("remote-tabs-handled.json"), options: .atomic) }
    }

    private static func carry(_ request: RemoteRequest) -> String {
        switch request.action {
        case "close": return close(space: request.space, url: request.url)
        case "unpin": return unpin(request.pin)
        default: return "missing"
        }
    }

    private static func close(space id: UUID?, url: String?) -> String {
        guard let id, let url, let space = Spaces.read().first(where: { $0.id == id }) else { return "missing" }
        let held = windows(of: space)
        // On screen in a window.
        if let showing = held.first(where: { $0.spaceID == id }),
           let tab = showing.tabs.first(where: { $0.pin == nil && !$0.shy && address(of: $0) == url }) {
            if showing.busy(tab) != nil { return "busy" }
            showing.close(tab)
            return "closed"
        }
        // Put aside in a window, and in every other window holding the
        // same row (One page in every window).
        if let holder = held.first(where: { $0.parked[id]?.tabs.contains { $0.pin == nil && address(of: $0) == url } == true }),
           let tab = holder.parked[id]?.tabs.first(where: { $0.pin == nil && address(of: $0) == url }) {
            if holder.busy(tab) != nil { return "busy" }
            for window in held {
                guard var row = window.parked[id], row.tabs.contains(where: { $0 === tab }) else { continue }
                row.tabs.removeAll { $0 === tab }
                row.splits = row.splits.filter { Browser.holds($0, in: row.tabs) }
                if row.active == tab.id { row.active = row.tabs.first { $0.pin == nil }?.id ?? row.tabs.first?.id }
                window.parked[id] = row
                if window === holder { window.writeSession(now: true, space: id, row: row) }
            }
            tab.close()
            return "closed"
        }
        // Only in its file.
        var shape = held.first?.readRow(id) ?? Session.read(space: id)
        guard let index = shape.tabs.firstIndex(where: { $0.pin == nil && $0.url == url }) else { return "missing" }
        shape.tabs.remove(at: index)
        if shape.active == index { shape.active = shape.tabs.firstIndex { $0.pin == nil } ?? (shape.tabs.isEmpty ? -1 : 0) }
        else if shape.active > index { shape.active -= 1 }
        shape.splits = shape.splits.compactMap { split in
            guard !split.tabs.contains(index) else { return nil }
            var moved = split
            moved.tabs = split.tabs.map { $0 > index ? $0 - 1 : $0 }
            if let focused = split.focused { moved.focused = focused > index ? focused - 1 : focused }
            return moved
        }
        if let window = held.first { window.writeRow(id, shape, now: true) } else { Session.write(now: true, space: id, shape) }
        saved[id] = nil
        return "closed"
    }

    private static func unpin(_ pin: UUID?) -> String {
        guard let pin else { return "missing" }
        for profile in Profiles.shared.list {
            let shared = Pins.shared(profile.id)
            if shared.contains(where: { $0.id == pin }) {
                Pins.adopt([:], in: [], shared: shared.filter { $0.id != pin }, profile: profile.id)
                return "unpinned"
            }
        }
        for space in Spaces.read() {
            let defs = Pins.defs(space.id)
            if defs.contains(where: { $0.id == pin }) {
                Pins.adopt([space.id: defs.filter { $0.id != pin }], in: [space.id], shared: Pins.shared(space.profileID),
                           profile: space.profileID)
                return "unpinned"
            }
        }
        return "missing"
    }
}
