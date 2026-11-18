import SwiftUI

// Manifold: the column's three ways of being, one click apart, from a button
// beside the traffic lights, as Arc and Zen have theirs: with its titles,
// icons only, and hidden until the pointer reaches the window's edge. Each
// click is the next way. The same as Settings › Appearance › Tabs, Icons
// only, and Hide the column until the pointer reaches the edge, which the
// button turns on and off between them.

@MainActor
enum SidebarModes {
    enum Mode { case full, icons, hidden }

    static func mode(_ prefs: Preferences) -> Mode {
        prefs.sideHides ? .hidden : prefs.sideIcons ? .icons : .full
    }

    static func next(after mode: Mode) -> Mode {
        switch mode {
        case .full: .icons
        case .icons: .hidden
        case .hidden: .full
        }
    }

    static func set(_ mode: Mode, _ prefs: Preferences) {
        withAnimation(Motion.glide) {
            prefs.sideIcons = mode == .icons
            prefs.sideHides = mode == .hidden
        }
    }

    static func name(_ mode: Mode) -> String {
        switch mode {
        case .full: "With titles"
        case .icons: "Icons only"
        case .hidden: "Hidden until the edge"
        }
    }

    static func symbol(_ mode: Mode, right: Bool) -> String {
        switch mode {
        case .full: right ? "sidebar.right" : "sidebar.left"
        case .icons: right ? "sidebar.squares.right" : "sidebar.squares.left"
        case .hidden: "rectangle"
        }
    }
}

/// The button: what the column is now, and a click for the next.
struct SidebarModeDoor: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        let mode = SidebarModes.mode(prefs)
        let next = SidebarModes.next(after: mode)
        Door(icon: SidebarModes.symbol(mode, right: prefs.sidePosition == .right),
             help: "The column: \(SidebarModes.name(mode)). Click for \(SidebarModes.name(next).lowercased())") {
            SidebarModes.set(next, prefs)
        }
    }
}
