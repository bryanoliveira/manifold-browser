import SwiftUI

/// Manifold: when tabs sleep to relieve memory is chosen in Settings.
/// Upstream cuts the wait whenever macOS says memory is short, whatever was
/// chosen under Sleep tabs you aren't using: to five minutes at a warning,
/// to nothing when it is critical. A Mac that sits at the warning line,
/// filled by other apps, then put every tab away for five minutes to sleep,
/// with a wait of two hours chosen.
///
/// Settings › Tabs › Sleep tabs sooner when memory is short:
/// - At a warning: upstream's rule.
/// - When critical: nothing at a warning; when memory is critical, every
///   tab out of sight, as upstream.
/// - Never: only the wait chosen, however short memory gets.
///
/// Never in Manifold (ManifoldDefaults.swift). In a test run nothing is
/// registered, and unset it is upstream's rule.
enum MemorySleep: String, CaseIterable, Identifiable {
    case warning, critical, never

    nonisolated static let key = "manifold.memorySleep"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warning: return "At a warning"
        case .critical: return "When critical"
        case .never: return "Never"
        }
    }

    /// What the line in Settings says under the choice.
    var detail: String {
        switch self {
        case .warning: return "At macOS's memory warning, tabs away five minutes rest; when memory is critical, every tab out of sight."
        case .critical: return "Only when macOS says memory is critical: every tab out of sight rests then."
        case .never: return "Tabs rest only after the wait chosen above, however short memory gets."
        }
    }

    static var chosen: MemorySleep {
        Store.settings.string(forKey: key).flatMap(MemorySleep.init) ?? .warning
    }

    /// The wait macOS's word on memory cuts to; nil when it cuts nothing.
    static func wait(critical: Bool) -> TimeInterval? {
        switch chosen {
        case .warning: return critical ? 0 : 5 * 60
        case .critical: return critical ? 0 : nil
        case .never: return nil
        }
    }

    /// Browser.watchForSleep: macOS said memory is short, or critical.
    @MainActor
    static func pressed(_ browser: Browser, critical: Bool) {
        guard let wait = wait(critical: critical) else { return }
        browser.sleepIdle(within: wait)
    }
}

/// The choice in Settings, with what it does said under it.
struct MemorySleepControl: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        let choice = Binding(get: { MemorySleep.chosen },
                             set: { Store.settings.set($0.rawValue, forKey: MemorySleep.key); prefs.objectWillChange.send() })
        VStack(alignment: .leading, spacing: 7) {
            Segmented(options: MemorySleep.allCases.map { ($0, $0.title) }, selection: choice, wide: true)
                .frame(maxWidth: 340)
            Text(choice.wrappedValue.detail)
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
    }
}
