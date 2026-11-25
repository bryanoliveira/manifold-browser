import XCTest
@testable import Search

/// Manifold's own defaults are settings the app reads, in the form it reads
/// them (ManifoldDefaults.swift).
final class ManifoldDefaultsTests: XCTestCase {
    func testEveryValueReadsAsItsSetting() {
        let values = ManifoldDefaults.values
        XCTAssertNotNil((values["downloads.open"] as? String).flatMap(DownloadsOpening.init(rawValue:)))
        XCTAssertNotNil(values["sidebar.width"] as? Double)
        XCTAssertNotNil((values["tabs.newPlace"] as? String).flatMap(NewTabPlace.init(rawValue:)))
        // The rest, the owner's included (ManifoldOwnerDefaults): a yes or
        // no, a number, or a short word that holds nothing personal.
        for (key, value) in values {
            if value is Bool || value is Double || value is Int { continue }
            let text = value as? String
            XCTAssertNotNil(text, key)
            XCTAssertFalse(text.map { $0.contains("://") || $0.contains("@") || $0.hasPrefix("/") } ?? true, key)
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

/// Pin Tab makes a row while the pinned rows show, outside a test run.
@MainActor
final class ManifoldPinRowsTests: XCTestCase {
    func testPinTabMakesARowWithTheRowsOn() {
        let prefs = Shared.prefs
        let was = prefs.listsPins
        defer { prefs.listsPins = was }
        prefs.listsPins = true
        XCTAssertEqual(ManifoldDefaults.pinsRows(prefs, testing: false), prefs.showsPinRows)
        XCTAssertFalse(ManifoldDefaults.pinsRows(prefs, testing: true), "upstream's way round in a test run")
        prefs.listsPins = false
        XCTAssertFalse(ManifoldDefaults.pinsRows(prefs, testing: false), "every pin a square with the rows off")
    }
}

/// The fork's saved site choices become upstream's, once (ManifoldDefaults).
final class ExtensionSitesCarryOverTests: XCTestCase {
    func testSomeAndClickCarryOverAndAllIsDropped() throws {
        let name = "manifold.carryover.test.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        store.set(["access": "some", "sites": ["youtube.com"], "never": []], forKey: "manifold.extensionSites.a")
        store.set(["access": "click", "sites": ["x.com"], "never": []], forKey: "manifold.extensionSites.b")
        store.set(["access": "all", "sites": [], "never": ["bank.com"]], forKey: "manifold.extensionSites.c")
        store.set(["mode": "click", "hosts": []], forKey: "extensions.sites.d")
        store.set(["access": "some", "sites": ["y.com"], "never": []], forKey: "manifold.extensionSites.d")
        ManifoldDefaults.carryOverExtensionSites(in: store)
        XCTAssertEqual(SiteAccess.of("a", in: store), SiteAccess(mode: .some, hosts: ["youtube.com"]))
        XCTAssertEqual(SiteAccess.of("b", in: store), SiteAccess(mode: .click, hosts: ["x.com"]))
        XCTAssertNil(store.object(forKey: "extensions.sites.c"), "all sites is upstream's default")
        XCTAssertEqual(SiteAccess.of("d", in: store).mode, .click, "a choice made upstream's way stays")
        for id in ["a", "b", "c", "d"] { XCTAssertNil(store.object(forKey: "manifold.extensionSites.\(id)"), id) }
    }
}
