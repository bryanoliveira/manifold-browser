import Foundation

/// Manifold: tabs sleep sooner in Low Power Mode only with a switch of their
/// own. Upstream ties it to Save power in Low Power Mode, which also makes
/// motion simpler, so asking for lighter animations on battery also cut the
/// chosen wait (two hours, say) to Sooner's ten minutes. Here the two are
/// apart: on, in Low Power Mode the wait is never longer than Sooner's; off,
/// the chosen wait holds. Settings › Tabs › Sleep tabs sooner in Low Power
/// Mode.
///
/// Off in Manifold (ManifoldDefaults.swift). In a test run nothing is
/// registered, and unset it follows Save power in Low Power Mode, as
/// upstream does.
@MainActor
enum LowPowerSleep {
    nonisolated static let key = "manifold.lowPowerSleep"

    static var on: Bool {
        Store.settings.object(forKey: key) as? Bool ?? Store.settings.bool(forKey: Motion.lightKey)
    }

    /// Whether the wait is cut now (Browser.sleepAfter).
    static var now: Bool {
        on && (Motion.testLowPower ?? ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}
