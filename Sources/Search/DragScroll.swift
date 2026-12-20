import AppKit

// Manifold: the column scrolls while a tab is carried near its top or bottom.
// Upstream's carry (Carried, TabBar.swift) moves a row among the rows in
// sight and never scrolls, so in a long space a tab can't be taken to the top
// of the list in one go.
//
// While a carry is open (CarryGuard) a clock looks at the pointer sixty times
// a second. Within `edge` points of the top or bottom of a list that scrolls
// up and down, the list moves under it, faster the nearer the end, and stops
// at the list's own end. The carry reads the pointer only when it moves, so
// each step is followed by a move of the pointer where it already is: the
// row stays under the hand and its place is worked out again.
//
// The clock runs only during a carry, and looks only at the window the
// pointer is in. Not in a test run, where no hand holds the button.

@MainActor
enum DragScroll {
    /// How near an end of the list the pointer starts it moving.
    static let edge: CGFloat = 48
    /// The most it moves at a tick, in points.
    static let fastest: CGFloat = 18

    private static var clock: Timer?

    /// CarryGuard.open: a row or a square was picked up.
    static func begin() {
        guard clock == nil, !Store.testing else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
            MainActor.assumeIsolated { tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private static func end() {
        clock?.invalidate()
        clock = nil
    }

    /// How far to move for a pointer at `y` in a list from `bottom` to `top`
    /// (y grows upward): positive towards the top, nothing in the middle or
    /// further than `edge` outside it.
    nonisolated static func step(at y: CGFloat, bottom: CGFloat, top: CGFloat) -> CGFloat {
        guard top - bottom > edge * 3 else { return 0 }
        let up = y - (top - edge), down = (bottom + edge) - y
        if up > 0, up <= edge * 2 { return (min(up / edge, 1) * fastest).rounded(.up) }
        if down > 0, down <= edge * 2 { return -(min(down / edge, 1) * fastest).rounded(.up) }
        return 0
    }

    private static func tick() {
        guard CarryGuard.count > 0, NSEvent.pressedMouseButtons & 1 != 0 else { return end() }
        let screen = NSEvent.mouseLocation
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.isKeyWindow && $0.frame.contains(screen) }),
              let content = window.contentView else { return }
        let point = window.convertPoint(fromScreen: screen)
        guard let (scroll, move) = list(under: point, in: content) else { return }
        let clip = scroll.contentView
        var bounds = clip.bounds
        // A flipped list has its top at y 0.
        bounds.origin.y += clip.isFlipped ? -move : move
        let to = clip.constrainBoundsRect(bounds).origin
        guard abs(to.y - clip.bounds.origin.y) >= 0.5 else { return }
        clip.scroll(to: to)
        scroll.reflectScrolledClipView(clip)
        // The carry hears of the list's move as a move of the hand.
        if let moved = NSEvent.mouseEvent(
            with: .leftMouseDragged, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ) { NSApp.postEvent(moved, atStart: false) }
    }

    /// The innermost list that scrolls up and down with the pointer across
    /// it and near one of its ends, and how far it should move.
    private static func list(under point: CGPoint, in view: NSView) -> (NSScrollView, CGFloat)? {
        for child in view.subviews.reversed() where !child.isHidden {
            if let found = list(under: point, in: child) { return found }
        }
        guard let scroll = view as? NSScrollView, let document = scroll.documentView,
              document.frame.height > scroll.contentView.bounds.height + 1 else { return nil }
        let frame = scroll.convert(scroll.bounds, to: nil)
        guard point.x >= frame.minX, point.x <= frame.maxX else { return nil }
        let move = step(at: point.y, bottom: frame.minY, top: frame.maxY)
        return move == 0 ? nil : (scroll, move)
    }
}
