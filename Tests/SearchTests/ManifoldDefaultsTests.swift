import XCTest
@testable import Search

/// Manifold's own defaults are settings the app reads, in the form it reads
/// them (ManifoldDefaults.swift).
final class ManifoldDefaultsTests: XCTestCase {
    func testEveryValueReadsAsItsSetting() {
        let values = ManifoldDefaults.values
        XCTAssertNotNil((values["downloads.open"] as? String).flatMap(DownloadsOpening.init(rawValue:)))
        XCTAssertNotNil(values["sidebar.width"] as? Double)
        for key in values.keys where !["downloads.open", "sidebar.width"].contains(key) {
            XCTAssertNotNil(values[key] as? Bool, key)
        }
    }

    func testNoneIsWhatUpstreamTakesForAnEarlierRun() {
        // A value under one of these says the app ran before (Prefs.swift).
        for key in SidebarDefault.traces { XCTAssertNil(ManifoldDefaults.values[key], key) }
        XCTAssertNil(ManifoldDefaults.values["welcomed"])
    }

    func testRegisteredValuesReadBackAndAChoiceWins() throws {
        let suite = "io.szero.manifold.defaults-test"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        store.register(defaults: ManifoldDefaults.values)
        XCTAssertTrue(store.bool(forKey: "pins.list"))
        XCTAssertEqual(store.object(forKey: "tabs.address") as? Bool, false)
        store.set(false, forKey: "pins.list")
        XCTAssertFalse(store.bool(forKey: "pins.list"))
    }
}
