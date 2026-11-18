import Foundation

// Manifold: a unit-test run leaves nothing behind. `swift test` names its
// world after its own process (SEARCH_PROBE=address-commands-<pid>). What
// the run keeps goes in "Manifold (<world>)" in Application Support, its
// settings in io.szero.manifold.test.<world>. Both outlived every run.
//
// A world ending in this process's id belongs to this run alone, so it goes
// when the run ends. macOS writes the emptied settings file only after the
// process is gone, so a shell started at exit removes it once it appears. A
// run that crashed left its world behind: each run also clears the worlds
// of runs whose process no longer exists. The end-to-end scripts name their
// worlds with an 8-letter tag, never a process id, and wipe them themselves
// (Tests/split_view.py), so they are never touched here.
//
// Tests that make settings domains of their own (LittleLinksDefaultTests)
// empty them, and macOS leaves the empty files. So every empty test
// settings file goes too, at the start of a run and just after it ends. An
// empty one holds nothing to lose.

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
            let suite = ((file as NSString).lastPathComponent as NSString).deletingPathExtension
            UserDefaults.standard.removePersistentDomain(forName: suite)
            CFPreferencesAppSynchronize(suite as CFString)
            // macOS writes the files out some seconds after the run, at a
            // time of its own: the shell looks for them each second for 15
            // seconds. The world's name is letters, digits and dashes
            // (Store.world). Then every test settings file left empty.
            let folder = (file as NSString).deletingLastPathComponent
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", """
                for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
                  sleep 1; rm -f '\(file)'
                  for f in '\(folder)'/io.szero.manifold.test.*.plist; do
                    [ "$(/usr/bin/plutil -convert json -o - "$f" 2>/dev/null)" = "{}" ] && rm -f "$f"
                  done
                done
                """]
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

    /// A settings file holding nothing.
    private static func empty(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return false }
        return plist.isEmpty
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
            let file = preferences.appendingPathComponent(name)
            if let pid = pid(in: world), gone(pid) { try? files.removeItem(at: file); continue }
            if empty(file) { try? files.removeItem(at: file) }
        }
    }
}
