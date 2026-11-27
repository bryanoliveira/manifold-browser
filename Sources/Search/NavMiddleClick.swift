import AppKit
import SwiftUI

/// Manifold: the middle button on Back or Forward opens the page one step
/// that way in a new tab behind, as the middle button on a link does; so
/// does a ⌘-click, as in Safari and Chrome. Upstream's buttons answer the
/// left button only. Laid over each button (TabBar.swift's Wheel), the view
/// that catches the middle button on a tab takes it, and lets every other
/// click through, the held menu included.
struct NavMiddleClick: NSViewRepresentable {
    let tab: Tab
    let back: Bool

    /// What the bench finds each by (ForkBench "nav-middle").
    static func id(back: Bool) -> NSUserInterfaceItemIdentifier { .init(back ? "manifold.back.middle" : "manifold.forward.middle") }

    func makeNSView(context: Context) -> NSView { MiddleClick.Catch() }

    func updateNSView(_ view: NSView, context: Context) {
        guard let view = view as? MiddleClick.Catch else { return }
        view.command = true
        view.identifier = Self.id(back: back)
        view.act = { [weak tab] in
            guard let tab, let page = tab.pages(back: back).first else { return }
            // Where a link's middle click goes: beside its page, in its group,
            // in the window the page answers to.
            tab.onMiddleClick?(tab, page.url, false)
        }
    }
}
