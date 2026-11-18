import SwiftUI
import WebKit

// Manifold: where each extension may run, as Chrome's "Site access" and
// Safari's per-website permissions let you say (Fork/README.md, "Where
// extensions run").
//
// Three choices, and a list that beats all of them:
//   all    the sites its manifest asks for, granted as it loads (upstream's
//          only behaviour, and the default);
//   some   only the sites you list, as far as it asked for them;
//   click  the sites you list, and any other page only once you click its
//          button there (WebKit's activeTab grant, for that tab, until it
//          goes to another site);
//   never  sites it never runs on, whatever the choice.
//
// What WebKit does with them, read from WebExtensionContext.cpp and checked
// by Tests/extension_sites.py:
// - A page's access is decided by the denials naming a host, then the grants
//   naming one, then the denials for all hosts, then the grants for all
//   hosts. So a never-list of named hosts beats any grant, *://*/* included.
// - Content scripts are registered once per granted pattern, narrowed to its
//   host, and every denial naming a host becomes an exclude pattern. So a
//   script asking for <all_urls> runs only where you allow it.
// - Granting or denying one pattern takes back opposite ones it covers. So
//   the full state is put back in one order every time: the grants, then
//   Extensions.fence, which ends by laying the never-list down again.
// - Pages already open keep what a script did before a change. A script
//   newly allowed is put into open pages at once.

/// Where one extension may run, as you set it in Settings › Extensions.
struct SiteAccess: Equatable {
    enum Access: String, CaseIterable, Identifiable {
        case all, some, click
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "On all sites"
            case .some: return "On specific sites"
            case .click: return "When you click it"
            }
        }
    }

    var access: Access = .all
    /// The sites it runs on with `some`, and runs on without a click with
    /// `click`. Kept while `all` is chosen, so going back finds them.
    var sites: [String] = []
    /// Sites it never runs on.
    var never: [String] = []

    init(access: Access = .all, sites: [String] = [], never: [String] = []) {
        self.access = access
        self.sites = sites
        self.never = never
    }

    init(_ stored: [String: Any]?) {
        access = (stored?["access"] as? String).flatMap(Access.init(rawValue:)) ?? .all
        sites = stored?["sites"] as? [String] ?? []
        never = stored?["never"] as? [String] ?? []
    }

    var stored: [String: Any] { ["access": access.rawValue, "sites": sites, "never": never] }

    /// Whether a site is on a list: listed itself, or a subdomain of one
    /// listed (youtube.com covers music.youtube.com).
    static func listed(_ site: String, in list: [String]) -> Bool {
        list.contains { site == $0 || (!site.contains(":") && site.hasSuffix("." + $0)) }
    }

    /// Whether it may run on this site without a click, as far as these
    /// settings go. What it asked for is checked apart (ExtensionSites.asks).
    func allows(_ site: String) -> Bool {
        if SiteAccess.listed(site, in: never) { return false }
        return access == .all || SiteAccess.listed(site, in: sites)
    }
}

@available(macOS 15.4, *)
@MainActor
final class ExtensionSites: ObservableObject {
    static let shared = ExtensionSites()

    /// The extension whose sites Settings › Extensions shows unfolded.
    @Published var open: String?
    /// Bumped on every change, so views reading the settings redraw.
    @Published private(set) var changes = 0

    /// What each extension was set to before the changes the open pages
    /// haven't caught up with yet: the pages a reload would change are
    /// counted against it. Cleared once those pages are reloaded.
    private var before: [String: SiteAccess] = [:]
    /// The patterns this file granted and denied last time, per extension,
    /// so a site taken off a list is taken out of WebKit's lists too.
    private static var given: [String: Set<String>] = [:]
    private static var refused: [String: Set<String>] = [:]

    // MARK: - stored

    static func key(_ id: String) -> String { "manifold.extensionSites.\(id)" }

    static func access(for id: String) -> SiteAccess {
        SiteAccess(Store.settings.dictionary(forKey: key(id)))
    }

    /// Saved, and put into WebKit at once if the extension is running.
    func set(_ value: SiteAccess, for id: String) {
        let old = ExtensionSites.access(for: id)
        guard value != old else { return }
        if before[id] == nil { before[id] = old }
        if value == SiteAccess() { Store.settings.removeObject(forKey: ExtensionSites.key(id)) }
        else { Store.settings.set(value.stored, forKey: ExtensionSites.key(id)) }
        changes += 1
        if let context = Extensions.shared.contexts[id] { ExtensionSites.apply(context) }
    }

    func change(_ id: String, _ edit: (inout SiteAccess) -> Void) {
        var value = ExtensionSites.access(for: id)
        edit(&value)
        set(value, for: id)
    }

    /// Removed with the extension (Extensions.remove). An update or a
    /// reload keeps it: both load the same id again.
    static func forget(_ id: String) {
        Store.settings.removeObject(forKey: key(id))
        given[id] = nil
        refused[id] = nil
        shared.before[id] = nil
        shared.changes += 1
    }

    // MARK: - sites and patterns

    /// What was typed, as a site: "https://www.YouTube.com/watch",
    /// "youtube.com" and "*.youtube.com" are all "youtube.com".
    static func site(_ typed: String) -> String? { SpaceRoutes.site(typed) }

    static func site(of url: URL?) -> String? { url.flatMap(SpaceRoutes.site(of:)) }

    /// The host part of a pattern for a site: the site and every subdomain,
    /// or an address as it is.
    static func host(_ site: String) -> String {
        if site.contains(":") { return "[\(site)]" }
        if site.allSatisfy({ $0.isNumber || $0 == "." }) { return site }
        return "*.\(site)"
    }

    /// Every website on one site, for the never-list.
    static func pattern(_ site: String) -> WKWebExtension.MatchPattern? {
        try? WKWebExtension.MatchPattern(string: "*://\(host(site))/*")
    }

    /// The web patterns its manifest asks for: content scripts and host
    /// permissions, never extension pages or files (Extensions.withheld).
    static func asked(_ context: WKWebExtensionContext) -> [WKWebExtension.MatchPattern] {
        context.webExtension.allRequestedMatchPatterns.filter { !Extensions.withheld($0) }.sorted { $0.string < $1.string }
    }

    /// What of `pattern` falls on `site`: the pattern narrowed to the site
    /// when it is wider, the pattern itself when it is already inside the
    /// site, nothing when they don't meet.
    static func narrow(_ pattern: WKWebExtension.MatchPattern, to site: String) -> WKWebExtension.MatchPattern? {
        let scheme = pattern.matchesAllURLs ? "*" : (pattern.scheme?.lowercased() ?? "")
        guard ["*", "http", "https", "ws", "wss"].contains(scheme) else { return nil }
        let path = pattern.matchesAllURLs ? "/*" : (pattern.path ?? "/*")
        let narrowed = { try? WKWebExtension.MatchPattern(string: "\(scheme)://\(host(site))\(path)") }
        let host = pattern.matchesAllURLs ? "*" : (pattern.host?.lowercased() ?? "")
        if host == "*" { return narrowed() }
        let inside = { (name: String) in name == site || (!site.contains(":") && name.hasSuffix("." + site)) }
        if host.hasPrefix("*.") {
            let base = String(host.dropFirst(2))
            if site == base || (!site.contains(":") && site.hasSuffix("." + base)) { return narrowed() }
            return inside(base) ? pattern : nil
        }
        return inside(host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))) ? pattern : nil
    }

    /// Whether the extension asks for anything on this site at all.
    static func asks(_ asked: [WKWebExtension.MatchPattern], for site: String) -> Bool {
        asked.contains { narrow($0, to: site) != nil }
    }

    private static func isWeb(_ pattern: WKWebExtension.MatchPattern) -> Bool {
        pattern.matchesAllURLs || ["*", "http", "https", "ws", "wss"].contains(pattern.scheme?.lowercased() ?? "")
    }

    /// Its sign-in address (Extensions.load grants it beside the manifest's
    /// sites): never loaded, so never a site you choose.
    private static func isOwnSignIn(_ pattern: WKWebExtension.MatchPattern) -> Bool {
        pattern.host?.lowercased().hasSuffix(".chromiumapp.org") ?? false
    }

    // MARK: - into WebKit

    /// Hook in Extensions.grantSites: of the sites the manifest asks for,
    /// the ones to grant as things are set.
    static func granted(_ patterns: [WKWebExtension.MatchPattern], for context: WKWebExtensionContext) -> [WKWebExtension.MatchPattern] {
        let id = context.uniqueIdentifier
        let value = access(for: id)
        let out: [WKWebExtension.MatchPattern]
        if value.access == .all {
            out = patterns
        } else {
            var seen = Set<String>()
            out = value.sites.flatMap { site in patterns.compactMap { narrow($0, to: site) } }
                .filter { seen.insert($0.string).inserted }
        }
        given[id] = Set(out.map(\.string))
        return out
    }

    /// Hook at the end of Extensions.fence, which runs after every grant:
    /// the never-list laid down again, and the click grant as chosen.
    static func fence(_ context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        let value = access(for: id)
        let now = Dictionary(value.never.compactMap(pattern).map { ($0.string, $0) }, uniquingKeysWith: { a, _ in a })
        var denied = context.deniedPermissionMatchPatterns
        for key in denied.keys where (refused[id] ?? []).contains(key.string) && now[key.string] == nil {
            denied[key] = nil
        }
        for pattern in now.values where !denied.keys.contains(where: { $0.string == pattern.string }) {
            denied[pattern] = .distantFuture
        }
        // Set as a whole only when it changed: WebKit takes back the grants
        // a new denial names, which is what never means, and nothing else.
        if Set(denied.keys.map(\.string)) != Set(context.deniedPermissionMatchPatterns.keys.map(\.string)) {
            context.deniedPermissionMatchPatterns = denied
        }
        refused[id] = Set(now.keys)
        // WebKit grants the page a click was on only to an extension holding
        // activeTab. Chrome's "On click" works for every extension, so one
        // that didn't ask for it is given it while this is chosen.
        if value.access == .click {
            context.setPermissionStatus(.grantedExplicitly, for: .activeTab)
        } else if !context.webExtension.requestedPermissions.contains(.activeTab),
                  context.permissionStatus(for: .activeTab) == .grantedExplicitly {
            context.setPermissionStatus(.unknown, for: .activeTab)
        }
    }

    /// The choice put into a running extension: the website grants it was
    /// given taken back, then granted and fenced again as on loading. A site
    /// it was given through permissions.request stays with "On all sites".
    static func apply(_ context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        let value = access(for: id)
        let ours = Set(asked(context).map(\.string)).union(["*://*/*", "<all_urls>"]).union(given[id] ?? [])
        let kept = context.grantedPermissionMatchPatterns.filter { pattern, _ in
            guard isWeb(pattern), !isOwnSignIn(pattern) else { return true }
            return value.access == .all && !ours.contains(pattern.string)
        }
        if kept.count != context.grantedPermissionMatchPatterns.count {
            context.grantedPermissionMatchPatterns = kept
        }
        Extensions.grantSites(context)
        Extensions.fence(context)
    }

    // MARK: - open pages

    /// The open web pages a reload would change for this extension: those
    /// whose site it is now allowed on, or no longer allowed on, since the
    /// first change they haven't caught up with.
    func stale(_ id: String) -> [Tab] {
        guard let old = before[id] else { return [] }
        let now = ExtensionSites.access(for: id)
        let asked = Extensions.shared.contexts[id].map(ExtensionSites.asked) ?? []
        return Browsers.all.flatMap(\.tabs).filter { tab in
            guard tab.built != nil, let site = ExtensionSites.site(of: tab.address),
                  ExtensionSites.asks(asked, for: site) else { return false }
            return old.allows(site) != now.allows(site)
        }
    }

    func reloadStale(_ id: String) {
        for tab in stale(id) { tab.reload() }
        before[id] = nil
        changes += 1
    }

    // MARK: - the page in front

    /// The site of the page in front, if it is a website this extension
    /// asks for.
    func frontSite(for id: String) -> String? {
        guard let context = Extensions.shared.contexts[id],
              let site = ExtensionSites.site(of: Extensions.shared.browser?.active?.address),
              ExtensionSites.asks(ExtensionSites.asked(context), for: site) else { return nil }
        return site
    }

    /// Allow on a site: off the never-list, and on the list of sites unless
    /// it runs on all of them.
    func allow(_ id: String, on site: String) {
        change(id) { value in
            value.never.removeAll { SiteAccess.listed(site, in: [$0]) }
            if !value.allows(site) { value.sites.append(site) }
        }
    }

    /// Never on a site: off the list of sites if it is there by name, and on
    /// the never-list.
    func refuse(_ id: String, on site: String) {
        change(id) { value in
            value.sites.removeAll { $0 == site }
            if !SiteAccess.listed(site, in: value.never) { value.never.append(site) }
        }
    }

    /// Off the never-list again, back to what the choice says there.
    func unrefuse(_ id: String, on site: String) {
        change(id) { value in value.never.removeAll { SiteAccess.listed(site, in: [$0]) } }
    }

    /// From the extension's toolbar menu: changed, and the page in front
    /// reloaded so it shows the change, as Safari does.
    func fromMenu(_ id: String, _ edit: () -> Void) {
        let tab = Extensions.shared.browser?.active
        let site = ExtensionSites.site(of: tab?.address)
        let was = site.map(ExtensionSites.access(for: id).allows)
        edit()
        if let tab, let site, was != ExtensionSites.access(for: id).allows(site) {
            tab.reload()
            before[id] = nil
        }
    }

    /// A few words for the extension's line in Settings: nothing while it
    /// runs everywhere it asked.
    static func summary(_ id: String) -> [String] {
        let value = access(for: id)
        var out: [String] = []
        switch value.access {
        case .all: break
        case .some: out.append(value.sites.isEmpty ? "on no sites" : "on \(count(value.sites.count, "site"))")
        case .click: out.append("runs when you click it")
        }
        if !value.never.isEmpty { out.append("never on \(count(value.never.count, "site"))") }
        return out
    }

    static func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}

// MARK: - Settings › Extensions

/// The button on an extension's line that unfolds its sites.
@available(macOS 15.4, *)
struct ExtensionSitesDisclosure: View {
    let id: String
    let name: String
    @ObservedObject private var sites = ExtensionSites.shared
    @State private var hovering = false

    var body: some View {
        let open = sites.open == id
        Button { withAnimation(Motion.quick) { sites.open = open ? nil : id } } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .rotationEffect(.degrees(open ? 90 : 0))
                .foregroundStyle(hovering || open ? Palette.ink : Palette.muted)
                .frame(width: 22, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Sites for \(name)")
        .help(open ? "Hide where \(name) runs" : "Choose where \(name) runs")
    }
}

/// Under an extension's line, when unfolded: where it runs.
@available(macOS 15.4, *)
struct ExtensionSitesPanel: View {
    let item: Installed
    @ObservedObject var extensions: Extensions
    @ObservedObject private var sites = ExtensionSites.shared

    var body: some View {
        if sites.open == item.id {
            Rule()
            Group {
                if let context = extensions.contexts[item.id] {
                    Choices(id: item.id, asked: ExtensionSites.asked(context), sites: sites)
                } else {
                    note("Turn it on to choose where it runs.")
                }
            }
            .padding(.leading, 48)
            .padding(.trailing, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
        }
    }

    private struct Choices: View {
        let id: String
        let asked: [WKWebExtension.MatchPattern]
        @ObservedObject var sites: ExtensionSites

        var body: some View {
            let value = ExtensionSites.access(for: id)
            VStack(alignment: .leading, spacing: 14) {
                if asked.isEmpty {
                    note("It doesn't ask to run on any website.")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 12) {
                            Text("Site access")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Palette.ink)
                            Spacer(minLength: 8)
                            Picker("", selection: Binding(
                                get: { value.access },
                                set: { access in sites.change(id) { $0.access = access } }
                            )) {
                                ForEach(SiteAccess.Access.allCases) { Text($0.title).tag($0) }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .fixedSize()
                            .accessibilityLabel("Site access")
                        }
                        note(explain(value.access))
                    }
                    if value.access != .all {
                        SiteList(
                            title: value.access == .some ? "Runs on these sites" : "Runs on these sites without a click",
                            sites: value.sites, asked: asked,
                            prompt: "Add a site, like youtube.com",
                            add: { site in sites.change(id) { if !$0.sites.contains(site) { $0.sites.append(site) } } },
                            remove: { site in sites.change(id) { $0.sites.removeAll { $0 == site } } }
                        )
                    }
                    SiteList(
                        title: "Never on these sites",
                        sites: value.never, asked: nil,
                        prompt: "Add a site it should never run on",
                        add: { site in sites.change(id) { if !$0.never.contains(site) { $0.never.append(site) } } },
                        remove: { site in sites.change(id) { $0.never.removeAll { $0 == site } } }
                    )
                    let stale = sites.stale(id)
                    if !stale.isEmpty {
                        HStack(spacing: 12) {
                            note("\(stale.count == 1 ? "An open page shows" : "\(stale.count) open pages show") what it did before this change, until reloaded.")
                            Spacer(minLength: 8)
                            Pill(stale.count == 1 ? "Reload It" : "Reload Them") { sites.reloadStale(id) }
                        }
                    }
                }
            }
        }

        private func explain(_ access: SiteAccess.Access) -> String {
            switch access {
            case .all:
                let every = asked.contains { $0.matchesAllURLs || $0.matchesAllHosts }
                if every { return "It runs on every website." }
                let hosts = Array(Set(asked.compactMap { $0.host?.replacingOccurrences(of: "*.", with: "") })).sorted()
                let shown = hosts.prefix(3).joined(separator: ", ")
                return "It runs on the sites it asks for: \(shown)\(hosts.count > 3 ? " and \(hosts.count - 3) more" : "")."
            case .some:
                return "It runs only on the sites you list, and a site's subdomains with it."
            case .click:
                return "On any other site, it runs once you click its button there. That lasts until the tab goes to another site."
            }
        }
    }

    /// A list of sites, each to take off, and a field to add one.
    private struct SiteList: View {
        let title: String
        let sites: [String]
        /// What it asks for, to say which sites it can't run on; nil for a
        /// list where that doesn't matter.
        let asked: [WKWebExtension.MatchPattern]?
        let prompt: String
        let add: (String) -> Void
        let remove: (String) -> Void
        @State private var typed = ""

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink)
                ForEach(sites, id: \.self) { site in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(site)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.ink)
                            if let asked, !ExtensionSites.asks(asked, for: site) {
                                Text("It doesn't ask for this site, so it can't run here.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                        Spacer(minLength: 8)
                        Quick("Remove") { remove(site) }
                            .accessibilityLabel("Remove \(site)")
                    }
                    .padding(.vertical, 2)
                }
                HStack(spacing: 8) {
                    ZStack(alignment: .leading) {
                        if typed.isEmpty {
                            Text(prompt).foregroundStyle(Palette.muted.opacity(0.8))
                        }
                        TextField("", text: $typed)
                            .textFieldStyle(.plain)
                            .foregroundStyle(Palette.ink)
                            .onSubmit(take)
                            .accessibilityLabel(prompt)
                    }
                    .font(.system(size: 12))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Pill("Add", action: take)
                        .disabled(ExtensionSites.site(typed) == nil)
                }
            }
        }

        private func take() {
            guard let site = ExtensionSites.site(typed) else { return }
            add(site)
            typed = ""
        }
    }
}

private func note(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 11.5))
        .foregroundStyle(Palette.muted)
        .fixedSize(horizontal: false, vertical: true)
}

// MARK: - the extension's toolbar menu

/// In the menu a right-click on an extension's button opens: whether it
/// runs on the page in front, and the way to its settings.
@available(macOS 15.4, *)
struct ExtensionSiteMenu: View {
    let id: String

    var body: some View {
        let sites = ExtensionSites.shared
        if let site = sites.frontSite(for: id) {
            let value = ExtensionSites.access(for: id)
            Divider()
            Toggle("Allow on \(site)", isOn: Binding(
                get: { value.allows(site) },
                set: { on in sites.fromMenu(id) { on ? sites.allow(id, on: site) : sites.refuse(id, on: site) } }
            ))
            Toggle("Don't Allow on \(site)", isOn: Binding(
                get: { SiteAccess.listed(site, in: value.never) },
                set: { on in sites.fromMenu(id) { on ? sites.refuse(id, on: site) : sites.unrefuse(id, on: site) } }
            ))
        }
        Button("Site Access…") {
            sites.open = id
            Store.settings.set("extensions", forKey: "settings.page")
            Extensions.shared.browser?.tuning = true
        }
    }
}
