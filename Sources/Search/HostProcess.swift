import Darwin
import Foundation

// Manifold: a native messaging host runs in the browser's process group, as
// Chromium starts it. Foundation's Process puts every child in a group of its
// own, and 1Password's helper refuses a browser it can't find above it in its
// group: its log says "BrowserSupport was not part of the main browser's
// tree", and the extension never reaches the desktop app, so Touch ID unlock
// never works. Only the group differs from Process: the same program, the
// same argument, the same three standard streams, every other descriptor
// closed, and signals as a fresh program expects them.
//
// HostPipe (ExtensionNative.swift) uses this in place of Process, through the
// few members it needs.

final class HostProcess: @unchecked Sendable {
    var executableURL: URL?
    var arguments: [String] = []
    var standardInput: Pipe?
    var standardOutput: Pipe?
    /// Anything other than a Pipe sends the host's errors nowhere.
    var standardError: Any?
    /// Called once the host has exited and been reaped, off the main thread.
    var terminationHandler: ((HostProcess) -> Void)?

    private let lock = NSLock()
    private var pid: pid_t = 0
    private var running = false

    var processIdentifier: Int32 { lock.withLock { pid } }
    var isRunning: Bool { lock.withLock { running } }

    func run() throws {
        guard let program = executableURL?.path else { throw POSIXError(.ENOENT) }
        var actions = posix_spawn_file_actions_t(bitPattern: 0)
        var attributes = posix_spawnattr_t(bitPattern: 0)
        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }

        if let input = standardInput {
            try check(posix_spawn_file_actions_adddup2(&actions, input.fileHandleForReading.fileDescriptor, STDIN_FILENO))
        } else {
            try check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))
        }
        if let output = standardOutput {
            try check(posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, STDOUT_FILENO))
        } else {
            try check(posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0))
        }
        if let errors = standardError as? Pipe {
            try check(posix_spawn_file_actions_adddup2(&actions, errors.fileHandleForWriting.fileDescriptor, STDERR_FILENO))
        } else {
            try check(posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0))
        }
        // Every other descriptor closed; no signal blocked or ignored, as the
        // browser may have them. No POSIX_SPAWN_SETPGROUP: that is the point.
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        try check(posix_spawnattr_setsigmask(&attributes, &none))
        try check(posix_spawnattr_setsigdefault(&attributes, &all))
        try check(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF)))

        let argv: [UnsafeMutablePointer<CChar>?] = ([program] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var child: pid_t = 0
        try check(argv.withUnsafeBufferPointer { posix_spawn(&child, program, &actions, &attributes, $0.baseAddress, environ) })

        lock.withLock { pid = child; running = true }
        // The child holds its own copies now; the browser's would keep the
        // host's output open after it exits, so the end would never be read.
        try? standardInput?.fileHandleForReading.close()
        try? standardOutput?.fileHandleForWriting.close()
        try? (standardError as? Pipe)?.fileHandleForWriting.close()

        // A thread of its own waits for the exit and reaps it.
        let waiter = Thread { [self] in
            var status: Int32 = 0
            while waitpid(child, &status, 0) < 0 && errno == EINTR {}
            lock.withLock { running = false }
            let handler = terminationHandler
            terminationHandler = nil
            handler?(self)
        }
        waiter.name = "Native host \(child)"
        waiter.start()
    }

    /// SIGTERM, while it hasn't been reaped (so the number is still its own).
    func terminate() { signal(SIGTERM) }

    func signal(_ number: Int32) {
        lock.lock()
        defer { lock.unlock() }
        if running, pid > 0 { kill(pid, number) }
    }

    private func check(_ error: Int32) throws {
        if error != 0 { throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EINVAL) }
    }
}
