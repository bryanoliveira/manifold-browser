import AppKit
import SwiftUI

// Manifold: a space of another profile chosen while the window is in full
// screen, with profiles in one window (OneWindow.swift). Upstream brings that
// profile's window over this one. In full screen it can't simply order this
// one out (a full-screen window ordered out leaves a black space in Mission
// Control), so this one left full screen and the other went into it: the
// screen went to the desktop and back on every such switch.
//
// Here the windows stay where they are and trade what they show instead. The
// full-screen window shows the other profile's browser, and the window out of
// sight takes the browser that was on screen. A window still holds one
// profile's pages at a time; only which profile changes. Out of full screen
// nothing changes from upstream.
//
// Two windows made here (Browsers.open) trade their content views: each
// browser keeps its column, its pages and their state as they are, now in the
// other window. SwiftUI's own window can't give its content view away, since
// SwiftUI keeps it; it is handed the other browser through its slot
// (SceneSlot) and draws it afresh, and the other window gets a new view
// around the browser SwiftUI's window held. Each ContentView learns its new
// window as its view moves (WindowSetup) and dresses it again.

@MainActor
enum FullScreenProfiles {
    /// A test run's stand-in for full screen: a hidden probe never goes into it.
    static var pretend = false

    /// Whether `current`'s window counts as full screen here.
    static func inFullScreen(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.fullScreen) || (Store.testing && pretend)
    }

    /// `next` into the full-screen window `current` is in, and `current`
    /// into `next`'s window, out of sight. False when `current`'s window
    /// isn't in full screen: upstream's way then.
    static func trade(_ next: Browser, over current: Browser) -> Bool {
        guard let screen = current.window, let away = next.window, screen !== away,
              inFullScreen(screen) else { return false }
        let sceneOnScreen = current.inScene, sceneAway = next.inScene
        // Who is where, before any view moves: dress (ContentView) and the
        // close and key notices go by these.
        next.window = screen
        current.window = away
        next.inScene = sceneOnScreen
        current.inScene = sceneAway
        Browsers.frames[ObjectIdentifier(next)] = sceneOnScreen ? nil : screen
        Browsers.frames[ObjectIdentifier(current)] = sceneAway ? nil : away
        screen.isExcludedFromWindowsMenu = false
        away.isExcludedFromWindowsMenu = true
        // Each window's traffic lights looked after for the browser now in it.
        Lights.forget(screen)
        Lights.forget(away)
        if !sceneOnScreen && !sceneAway {
            let shown = screen.contentView, held = away.contentView
            away.contentView = NSView()
            screen.contentView = held
            away.contentView = shown
            settle(next)
            return true
        }
        // One of them is SwiftUI's window.
        let scene = sceneOnScreen ? screen : away
        let other = sceneOnScreen ? away : screen
        let intoScene = sceneOnScreen ? next : current
        let intoOther = sceneOnScreen ? current : next
        // The other window's view, around the browser going into SwiftUI's,
        // goes first: one view per browser at a time.
        other.contentView = NSView()
        SceneSlot.shared.browser = intoScene
        scene.contentView?.layoutSubtreeIfNeeded()
        DispatchQueue.main.async {
            other.contentView = host(intoOther)
            settle(next)
        }
        return true
    }

    /// A view around `browser`, as Browsers.open makes one.
    private static func host(_ browser: Browser) -> NSView {
        let view = NSHostingView(rootView: ContentView(browser: browser).frame(minWidth: 640, minHeight: 420))
        view.sizingOptions = [.minSize]
        return view
    }

    /// Links from other apps and the Bookmarks menu go to the browser on
    /// screen, once the browser put away has appeared in its window and
    /// taken them for itself (ContentView's onAppear).
    private static func settle(_ next: Browser) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard !next.tucked else { return }
            Links.hand(to: next)
            BookmarkMenu.shared.start(for: next)
        }
    }
}
