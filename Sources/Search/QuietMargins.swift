import AppKit

// Manifold: a window not movable while it is in use, so a change to the
// column costs only the change.
//
// A window whose content runs under its title bar (fullSizeContentView) has
// AppKit work out, after every change of layout, which parts of the title
// bar its content covers, so that a drag there doesn't move the window
// (NSWindow _resetDragMargins). With SwiftUI that asks the hosting view
// whether it takes the keys, and SwiftUI answers by walking every view in
// the window that can take focus; then it walks every view in the column's
// scroll view. In a space of 1,700 tabs this was half of the main thread's
// work on every frame: closing a tab, hovering a row, scrolling, coming back
// to the space. AppKit skips all of it for a window that isn't movable.
//
// Upstream keeps the window movable except while the pointer is over a
// strip (DragStrip), for Window › Move & Resize, tiling and window managers
// (#286). Here it is also unmovable while you use it: the pointer moving
// over it, a scroll, a key, a click, or the column changing. Just over half
// a second after the last of those, it is movable again, as upstream has
// it, menus open included (Window › Move & Resize). The strip's own drag of
// the window makes it movable first (DragStrip.mouseDragged), so moving the
// window by its strip, and tiling by dragging, work as ever. A tiling key
// pressed within that half second of using the window is the one thing
// that waits: pressed again a moment later, it works.
//
// Settings: `manifold.quietMargins`, on unless turned off; off in a test run
// unless a test turns it on, so upstream's tests see upstream's window.

@MainActor
enum QuietMargins {
    nonisolated static let key = "manifold.quietMargins"
    /// How long after the last use the window is movable again.
    static let rest: TimeInterval = 0.6

    static var on: Bool { Store.settings.object(forKey: key) as? Bool ?? !Store.testing }

    /// What upstream wants each window to be, by the window.
    private static var wanted: [ObjectIdentifier: Bool] = [:]
    private static var windows: [ObjectIdentifier: WeakWindow] = [:]
    private static var busy = false
    private static var restTimer: Timer?
    private static var monitor: Any?

    private final class WeakWindow {
        weak var window: NSWindow?
        init(_ window: NSWindow) { self.window = window }
    }

    /// Upstream's say: `movable` when not in use.
    static func want(_ window: NSWindow, _ movable: Bool) {
        let id = ObjectIdentifier(window)
        wanted[id] = movable
        windows[id] = WeakWindow(window)
        start()
        apply(window)
    }

    /// The window is being used: unmovable until it rests. Called often
    /// (every change to the row), so it only notes the time.
    static func used() {
        guard on, !windows.isEmpty else { return }
        lastUse = ProcessInfo.processInfo.systemUptime
        if !busy {
            busy = true
            unapplied = true
            wait(rest)
        }
        // Never in the middle of a drag of the window, which a change of
        // movable would end: once the button is up.
        if unapplied, NSEvent.pressedMouseButtons == 0 {
            unapplied = false
            applyAll()
        }
    }

    private static var lastUse: TimeInterval = 0
    private static var unapplied = false

    /// Movable again once `rest` has gone by since the last use.
    private static func wait(_ seconds: TimeInterval) {
        restTimer?.invalidate()
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated {
                let left = rest - (ProcessInfo.processInfo.systemUptime - lastUse)
                if left > 0.01 { return wait(left) }
                busy = false
                unapplied = false
                applyAll()
            }
        }
        // In every mode: with a menu open (Window › Move & Resize) the window
        // has to come back movable too.
        RunLoop.main.add(timer, forMode: .common)
        restTimer = timer
    }

    private static func applyAll() {
        windows = windows.filter { $0.value.window != nil }
        for entry in windows.values { if let window = entry.window { apply(window) } }
    }

    private static func apply(_ window: NSWindow) {
        let movable = (wanted[ObjectIdentifier(window)] ?? true) && !(busy && on)
        if window.isMovable != movable { window.isMovable = movable }
    }

    private static func start() {
        guard monitor == nil, on else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .scrollWheel, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            MainActor.assumeIsolated {
                if let window = event.window, windows[ObjectIdentifier(window)] != nil { used() }
            }
            return event
        }
    }
}
