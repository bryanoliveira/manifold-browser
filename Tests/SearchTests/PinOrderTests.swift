import XCTest
@testable import Search

/// Folders among the pinned rows, between single pins (PinOrder.swift).
final class PinOrderTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID()
    private func folder(_ name: String, id: UUID = UUID(), parent: UUID? = nil, after: UUID? = nil) -> PinFolder {
        PinFolder(id: id, name: name, parent: parent, after: after)
    }
    private func names(_ lines: [PinTree.Line], _ pins: [UUID: String]) -> [String] {
        lines.map { line in
            switch line {
            case .folder(let f, let depth): return String(repeating: "  ", count: depth) + "[\(f.name)]"
            case .pin(let id, let depth): return String(repeating: "  ", count: depth) + (pins[id] ?? "?")
            case .item: return "item"
            }
        }
    }

    func testAFolderThatFollowsNothingIsFirstAsUpstreamDrawsIt() {
        let f = folder("F")
        let lines = PinTree.lines(pins: [(a, nil), (b, nil)], folders: [f])
        XCTAssertEqual(names(lines, [a: "a", b: "b"]), ["[F]", "a", "b"])
    }

    func testAFolderBetweenTwoPins() {
        let f = folder("F", after: a)
        let lines = PinTree.lines(pins: [(a, nil), (b, nil)], folders: [f])
        XCTAssertEqual(names(lines, [a: "a", b: "b"]), ["a", "[F]", "b"])
    }

    func testFoldersAfterTheSamePinKeepTheirOrder() {
        let f = folder("F", after: a), g = folder("G", after: a)
        XCTAssertEqual(names(PinTree.lines(pins: [(a, nil), (b, nil)], folders: [f, g]), [a: "a", b: "b"]),
                       ["a", "[F]", "[G]", "b"])
    }

    func testAFolderAfterAFolderComesAfterAllItHolds() {
        let fid = UUID()
        let f = folder("F", id: fid, after: a), g = folder("G", after: fid)
        let lines = PinTree.lines(pins: [(a, nil), (c, fid), (b, nil)], folders: [g, f])
        XCTAssertEqual(names(lines, [a: "a", b: "b", c: "c"]), ["a", "[F]", "  c", "[G]", "b"])
    }

    func testAPinLetGoRightAfterTheOneAFolderFollowsTakesThatPlace() {
        // a, [F], b: c let go just under a lands between a and F.
        let f = folder("F", after: a)
        let moved = PinOrder.follow(a, by: c, in: [f])
        let lines = PinTree.lines(pins: [(a, nil), (c, nil), (b, nil)], folders: moved)
        XCTAssertEqual(names(lines, [a: "a", b: "b", c: "c"]), ["a", "c", "[F]", "b"])
    }

    func testAFolderLetGoOverAPinsLowerHalfFollowsIt() throws {
        let fid = UUID()
        let f = folder("F", id: fid)
        let pins = [(id: a, folder: UUID?.none), (id: b, folder: UUID?.none)]
        let placed = try XCTUnwrap(PinOrder.placing(fid, at: PinTree.Place(folder: nil, anchor: b, after: true), pins: pins, folders: [f]))
        XCTAssertEqual(names(PinTree.lines(pins: pins, folders: placed), [a: "a", b: "b"]), ["a", "b", "[F]"])
    }

    func testAFolderLetGoOverAPinsUpperHalfFollowsTheLineBefore() throws {
        let fid = UUID()
        let f = folder("F", id: fid)
        let pins = [(id: a, folder: UUID?.none), (id: b, folder: UUID?.none)]
        let placed = try XCTUnwrap(PinOrder.placing(fid, at: PinTree.Place(folder: nil, anchor: b, after: false), pins: pins, folders: [f]))
        XCTAssertEqual(names(PinTree.lines(pins: pins, folders: placed), [a: "a", b: "b"]), ["a", "[F]", "b"])
    }

    func testAFolderCantGoIntoItself() {
        let fid = UUID()
        XCTAssertNil(PinOrder.placing(fid, at: PinTree.Place(folder: fid), pins: [], folders: [folder("F", id: fid)]))
    }

    @MainActor
    func testAFolderWhosePinWentFollowsWhatCameBefore() {
        let space = UUID()
        let f = folder("F", after: b)
        // Drawn once as a, b, [F], c; then b is unpinned.
        _ = PinOrder.repaired([f], pins: [(a, nil), (b, nil), (c, nil)], space: space) { _ in }
        let repaired = PinOrder.repaired([f], pins: [(a, nil), (c, nil)], space: space) { _ in }
        XCTAssertEqual(repaired.first?.after, a)
        XCTAssertEqual(names(PinTree.lines(pins: [(a, nil), (c, nil)], folders: repaired), [a: "a", c: "c"]),
                       ["a", "[F]", "c"])
    }
}
