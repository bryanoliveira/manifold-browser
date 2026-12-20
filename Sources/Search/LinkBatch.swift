import Foundation

// Manifold: links that come together open together. With Ask which space for
// links from other apps on, upstream asks about each link in turn
// (LinkChooserPanel.swift): ten links sent at once, from an iPhone by AirDrop
// say, were ten panels to answer. Here the links that came with the one asked
// about, each within `within` of the one before it, go to the space chosen
// for it, as tabs, and the panel says how many more there are. A link that
// comes later is asked about on its own, as before. Without that setting
// every link already opens in a tab of its own.
//
// Settings › Spaces › Links that come together open in the same space; on by
// default (ManifoldDefaults.swift), off in a test run, so upstream's tests
// see each link asked about.

@MainActor
enum LinkBatch {
    nonisolated static let key = "manifold.linksTogether"
    /// How long after a link the next still counts as sent with it.
    nonisolated static let within: TimeInterval = 1.5

    static var on: Bool { Store.settings.bool(forKey: key) }

    /// When each link waiting came. The panel's queue keeps no times.
    private static var came: [URL: TimeInterval] = [:]

    /// LinkChooserPanel.ask: a link joins the queue.
    static func arrived(_ url: URL, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        came[url] = time
    }

    private static func together(_ first: URL, _ next: URL) -> Bool {
        guard let a = came[first], let b = came[next] else { return false }
        return b >= a && b - a <= within
    }

    /// The links behind the one asked about that came with it, in order.
    static func rest(of queue: LinkChooser.Queue) -> [URL] {
        guard on, var last = queue.current?.url else { return [] }
        var ahead = queue, found: [URL] = []
        while ahead.behind > 0 {
            ahead.finishCurrent()
            guard let next = ahead.current?.url, together(last, next) else { break }
            found.append(next)
            last = next
        }
        return found
    }

    /// What the panel says under its title: the link, and how many came with it.
    static func address(_ shown: String, queue: LinkChooser.Queue) -> String {
        let more = rest(of: queue).count
        return more == 0 ? shown : "\(shown) and \(more) more"
    }

    /// LinkChooserPanel.open, the link asked about opened in `space`: the
    /// ones that came with it open there too, each in a tab, and leave the
    /// queue. The last of them is left as the queue's current one, for the
    /// panel to finish as it does the one it asked about.
    static func openRest(of queue: inout LinkChooser.Queue, in space: UUID) {
        for url in rest(of: queue) {
            var ahead = queue
            ahead.finishCurrent()
            guard Links.open(url, in: space, little: false) else { break }
            queue = ahead
        }
        if queue.behind == 0 { came = [:] }
    }
}
