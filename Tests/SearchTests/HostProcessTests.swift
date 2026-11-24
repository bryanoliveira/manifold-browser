import Darwin
import Foundation
import XCTest
@testable import Search

/// Manifold: a native host runs as the browser's child, in the browser's
/// process group (HostProcess.swift), with only its three standard streams
/// and no signal ignored, and its end is still heard.
@available(macOS 15.4, *)
final class HostProcessTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("host-process-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func host(_ body: String) throws -> URL {
        let script = folder.appendingPathComponent("\(UUID().uuidString).py")
        let source = """
        #!/usr/bin/python3 -S
        import json, os, signal, struct, sys
        def read():
            head = sys.stdin.buffer.read(4)
            if len(head) < 4: return None
            return json.loads(sys.stdin.buffer.read(struct.unpack("<I", head)[0]))
        def send(obj):
            data = json.dumps(obj).encode()
            sys.stdout.buffer.write(struct.pack("<I", len(data)) + data)
            sys.stdout.buffer.flush()
        \(body)
        """
        try source.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }

    func testHostIsTheBrowsersChildInItsProcessGroup() async throws {
        // A descriptor the browser holds open, which the host must not get.
        let held = open(folder.path, O_RDONLY)
        defer { close(held) }
        let script = try host("""
        asked = read()
        try:
            os.fstat(asked["held"]); leaked = True
        except OSError:
            leaked = False
        send({"group": os.getpgrp(), "parent": os.getppid(), "origin": sys.argv[1], "leaked": leaked})
        """)
        let pipe = HostPipe(program: script, origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/")
        try pipe.start()
        defer { pipe.stop() }
        let reply = try await pipe.request(["held": Int(held)]) as? [String: Any]
        XCTAssertEqual(reply?["group"] as? Int, Int(getpgrp()), "The host should share the browser's process group")
        XCTAssertEqual(reply?["parent"] as? Int, Int(getpid()))
        XCTAssertEqual(reply?["origin"] as? String, "chrome-extension://madeupmadeupmadeupmadeupmadeupma/")
        XCTAssertEqual(reply?["leaked"] as? Bool, false, "Only the three standard streams should be inherited")
    }

    func testIgnoredSignalsAreNotPassedOn() throws {
        let previous = Darwin.signal(SIGHUP, SIG_IGN)
        defer { Darwin.signal(SIGHUP, previous) }
        let out = folder.appendingPathComponent("hup")
        let script = try host("""
        open(\(String(reflecting: out.path)), "w").write(str(signal.getsignal(signal.SIGHUP) == signal.SIG_DFL))
        """)
        let process = HostProcess()
        process.executableURL = script
        process.arguments = ["x"]
        let done = expectation(description: "exit")
        process.terminationHandler = { _ in done.fulfill() }
        try process.run()
        wait(for: [done], timeout: 10)
        XCTAssertFalse(process.isRunning)
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), "True")
    }

    func testTerminateEndsARunningHost() throws {
        let script = try host("import time\ntime.sleep(60)")
        let process = HostProcess()
        process.executableURL = script
        let done = expectation(description: "exit")
        process.terminationHandler = { _ in done.fulfill() }
        try process.run()
        XCTAssertTrue(process.isRunning)
        XCTAssertGreaterThan(process.processIdentifier, 0)
        process.terminate()
        wait(for: [done], timeout: 10)
        XCTAssertFalse(process.isRunning)
    }

    func testMissingProgramThrows() {
        let process = HostProcess()
        process.executableURL = folder.appendingPathComponent("nothing-here")
        XCTAssertThrowsError(try process.run())
        XCTAssertFalse(process.isRunning)
    }
}
