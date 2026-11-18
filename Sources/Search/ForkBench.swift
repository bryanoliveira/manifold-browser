import AppKit
import SwiftUI
import WebKit

// Manifold: the bench's `space` actions of the fork's own, on a test run only
// (Bench.swift hands them here). Nil goes on to the space's usual answer.
//   "profile"  moves the space on screen to the profile named `name`
//   "strip"    turns the row of spaces on or off (`on`)
//   "shared"   every window's row and which of its pages it holds live, for
//              One page in every window (SharedPages.swift)
//   "sites"    where extension `id` runs (ExtensionSites.swift): sets
//              `access`, `sites` and `never` when given, and answers with
//              them, WebKit's grants and denials, its status for each of
//              `urls`, the sites it can't run on, and the open pages a
//              reload would change
//   "sites-shot" Settings › Extensions drawn off screen to `path`, with
//              extension `id`'s sites unfolded
//   "site-menu" the extension's toolbar menu on the page in front: `allow`
//              or `never` set to `on`, as its two ticks would

@MainActor
enum ForkBench {
    static func space(_ request: [String: Any], _ browser: Browser) -> [String: Any]? {
        guard Store.testing else { return nil }
        switch request["action"] as? String {
        case "profile":
            guard let name = request["name"] as? String,
                  let profile = Profiles.shared.list.first(where: { $0.name == name }) else { return nil }
            browser.moveSpace(browser.spaceID, toProfile: profile.id)
            return nil
        case "strip":
            SpaceStrip.on = request["on"] as? Bool ?? true
            browser.prefs.objectWillChange.send()
            return nil
        case "shared":
            return ["on": SharedPages.on, "windows": Browsers.all.enumerated().map { n, other -> [String: Any] in
                let pictures = other.window.map { pictureCount(in: $0.contentView) } ?? 0
                return [
                    "n": n + 1,
                    "space": other.space.name,
                    "tabs": other.tabs.map(Bench.short),
                    "active": other.active.map(Bench.short) ?? "",
                    "live": other.tabs.filter { $0.built?.window != nil && $0.built?.window === other.window }.map(Bench.short),
                    "pictures": pictures,
                    "key": other.window?.isKeyWindow == true,
                ]
            }]
        case "sites", "site-menu":
            if #available(macOS 15.4, *) { return extensionSites(request) }
            return ["error": "extensions need macOS 15.4"]
        case "sites-shot":
            guard #available(macOS 15.4, *), let path = request["path"] as? String else { return ["error": "sites-shot needs a path"] }
            ExtensionSites.shared.open = request["id"] as? String
            let host = NSHostingView(rootView: ExtensionsPage(browser: browser).padding(24).frame(width: 640).background(Palette.wash))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSApp.effectiveAppearance
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return ["error": "no picture"] }
            host.cacheDisplay(in: host.bounds, to: picture)
            try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return ["saved": path]
        case "pins":
            // Every row this window holds, by space, with its pins' tabs.
            var rows: [String: [String]] = [browser.space.name: browser.tabs.filter { $0.pin != nil }.map(Bench.short)]
            for (id, row) in browser.parked {
                rows[browser.spaces.first { $0.id == id }?.name ?? id.uuidString] = row.tabs.filter { $0.pin != nil }.map(Bench.short)
            }
            return ["rows": rows, "shared": Pins.shared(browser.profileID).map(\.home),
                    "own": Dictionary(uniqueKeysWithValues: browser.spaces.map { space in
                        (space.name, Pins.defs(space.id).map { $0.listed == true ? "row " + $0.home : $0.home })
                    })]
        default:
            return nil
        }
    }

    @available(macOS 15.4, *)
    private static func extensionSites(_ request: [String: Any]) -> [String: Any] {
        guard let id = request["id"] as? String, let context = Extensions.shared.contexts[id] else {
            return ["error": "no such extension loaded"]
        }
        let sites = ExtensionSites.shared
        if request["action"] as? String == "site-menu" {
            guard let site = sites.frontSite(for: id) else { return ["error": "the page in front isn't one it asks for"] }
            let on = request["on"] as? Bool ?? true
            if request["allow"] != nil {
                sites.fromMenu(id) { on ? sites.allow(id, on: site) : sites.refuse(id, on: site) }
            } else {
                sites.fromMenu(id) { on ? sites.refuse(id, on: site) : sites.unrefuse(id, on: site) }
            }
        } else if request["access"] != nil || request["sites"] != nil || request["never"] != nil {
            var value = ExtensionSites.access(for: id)
            if let access = (request["access"] as? String).flatMap(SiteAccess.Access.init(rawValue:)) { value.access = access }
            if let list = request["sites"] as? [String] { value.sites = list.compactMap(ExtensionSites.site) }
            if let list = request["never"] as? [String] { value.never = list.compactMap(ExtensionSites.site) }
            sites.set(value, for: id)
        }
        let value = ExtensionSites.access(for: id)
        let asked = ExtensionSites.asked(context)
        let status: [String: String] = Dictionary(uniqueKeysWithValues: (request["urls"] as? [String] ?? []).compactMap { text in
            URL(string: text).map { (text, word(context.permissionStatus(for: $0))) }
        })
        let front = sites.frontSite(for: id)
        return [
            "access": value.access.rawValue, "sites": value.sites, "never": value.never,
            "stored": Store.settings.dictionary(forKey: ExtensionSites.key(id)) != nil,
            "granted": context.grantedPermissionMatchPatterns.keys.map(\.string).sorted(),
            "denied": context.deniedPermissionMatchPatterns.keys.map(\.string).sorted(),
            "activeTab": context.permissionStatus(for: .activeTab) == .grantedExplicitly,
            "status": status,
            "outside": value.sites.filter { !ExtensionSites.asks(asked, for: $0) },
            "stale": sites.stale(id).map(Bench.short),
            "front": front ?? "", "allowed": front.map(value.allows) ?? false,
            "summary": ExtensionSites.summary(id),
        ]
    }

    @available(macOS 15.4, *)
    private static func word(_ status: WKWebExtensionContext.PermissionStatus) -> String {
        switch status {
        case .deniedExplicitly: return "denied"
        case .deniedImplicitly: return "denied-implicitly"
        case .requestedImplicitly: return "requested-implicitly"
        case .requestedExplicitly: return "requested"
        case .grantedImplicitly: return "granted-implicitly"
        case .grantedExplicitly: return "granted"
        default: return "unknown"
        }
    }

    private static func pictureCount(in view: NSView?) -> Int {
        guard let view else { return 0 }
        return (view is PagePicture ? 1 : 0) + view.subviews.reduce(0) { $0 + pictureCount(in: $1) }
    }
}
