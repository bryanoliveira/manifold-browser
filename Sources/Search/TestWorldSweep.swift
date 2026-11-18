import Foundation

// Manifold: a unit-test run leaves nothing behind. `swift test` names its
// world after its own process (SEARCH_PROBE=address-commands-<pid>). What
// the run keeps goes in "Manifold (<world>)" in Application Support, its
// settings in io.szero.manifold.test.<world>. Both outlived every run.
//
// A world ending in this process's id belongs to this run alone, so it goes
// when the run ends. macOS writes the emptied settings file only after the
// process is gone, so a shell started at exit removes it a moment later. A
// run that crashed left its world behind: each run also clears the worlds
// of runs whose process no longer exists. The end-to-end scripts name their
// worlds with an 8-letter tag, never a process id, and wipe them themselves
// (Tests/split_view.py), so they are never touched here.

enum TestWorldSweep {
    nonisolated(unsafe) private static var folder: String?
    nonisolated(unsafe) private static var settingsFile: String?

    private static var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }
    private static var preferences: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Preferences")
    }

    /// Store.world: the run's world, once it is known.
    static func note(_ world: String?) {
        guard let world, world.hasSuffix("-\(getpid())"), folder == nil else { return }
        sweepGone()
        folder = support.appendingPathComponent("Manifold (\(world))", isDirectory: true).path
        settingsFile = preferences.appendingPathComponent("io.szero.manifold.test.\(world).plist").path
        atexit {
            if let path = TestWorldSweep.folder { try? FileManager.default.removeItem(atPath: path) }
            guard let file = TestWorldSweep.settingsFile else { return }
            // The world's name is letters, digits and dashes (Store.world).
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", "sleep 3; rm -f '\(file)'"]
            try? shell.run()
        }
    }

    /// The process a unit-test world is named after: its last part, when
    /// that is all digits and short enough to be a process id.
    private static func pid(in name: String) -> pid_t? {
        guard let last = name.split(separator: "-").last, (1...6).contains(last.count),
              last.allSatisfy(\.isASCII), last.allSatisfy(\.isNumber) else { return nil }
        return pid_t(last)
    }

    private static func gone(_ pid: pid_t) -> Bool { kill(pid, 0) != 0 && errno == ESRCH }

    /// The folders and settings files of earlier runs whose process is gone.
    private static func sweepGone() {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: support.path)) ?? []
        where name.hasPrefix("Manifold (") && name.hasSuffix(")") {
            let world = String(name.dropFirst("Manifold (".count).dropLast())
            if let pid = pid(in: world), gone(pid) { try? files.removeItem(at: support.appendingPathComponent(name)) }
        }
        for name in (try? files.contentsOfDirectory(atPath: preferences.path)) ?? []
        where name.hasPrefix("io.szero.manifold.test.") && name.hasSuffix(".plist") {
            let world = String(name.dropFirst("io.szero.manifold.test.".count).dropLast(".plist".count))
            if let pid = pid(in: world), gone(pid) { try? files.removeItem(at: preferences.appendingPathComponent(name)) }
        }
    }
}
