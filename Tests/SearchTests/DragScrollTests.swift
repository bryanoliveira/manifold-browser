import XCTest
@testable import Search

/// A carried tab near an end of the column scrolls it (DragScroll.swift).
final class DragScrollTests: XCTestCase {
    func testMiddleOfTheListStaysStill() {
        XCTAssertEqual(DragScroll.step(at: 300, bottom: 0, top: 600), 0)
    }

    func testNearTheTopGoesUpFasterTheNearer() {
        let near = DragScroll.step(at: 560, bottom: 0, top: 600)
        let nearer = DragScroll.step(at: 595, bottom: 0, top: 600)
        XCTAssertGreaterThan(near, 0)
        XCTAssertGreaterThan(nearer, near)
        XCTAssertEqual(DragScroll.step(at: 620, bottom: 0, top: 600), DragScroll.fastest)
    }

    func testNearTheBottomGoesDown() {
        XCTAssertLessThan(DragScroll.step(at: 10, bottom: 0, top: 600), 0)
    }

    func testFarOutsideOrAShortListDoesNothing() {
        XCTAssertEqual(DragScroll.step(at: 900, bottom: 0, top: 600), 0)
        XCTAssertEqual(DragScroll.step(at: 95, bottom: 0, top: 100), 0)
    }
}
