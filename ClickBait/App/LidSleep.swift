import Foundation
import IOKit
import IOKit.pwr_mgt

/// Keeps the Mac awake with its lid closed (user's ask, 2026-12-26). macOS's own keep-awake stops at
/// the lid, and its lid setting (no password needed) outlives the app that set it. So a second,
/// windowless copy of Deckhand holds it, and lets go when the pipe to it closes: switched off, quit
/// or crashed.
@MainActor
final class LidSleep {
    private nonisolated static let argument = "--hold-lid"
    private var holder: Process?
    private var pipe: Pipe?

    var isHeld: Bool { holder?.isRunning ?? false }

    func hold() -> Bool {
        guard !isHeld else { return true }
        let process = Process(), pipe = Pipe()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [Self.argument]
        process.standardInput = pipe
        do { try process.run() } catch { return false }
        (holder, self.pipe) = (process, pipe)
        return true
    }

    func release() {
        if holder != nil, !isHeld { Self.set(false) }  // the copy went first: let go for it
        try? pipe?.fileHandleForWriting.close()
        (holder, pipe) = (nil, nil)
    }

    /// In the copy: holds until the pipe closes, then never returns.
    nonisolated static func holdIfAsked() {
        guard CommandLine.arguments.contains(argument) else { return }
        repeat {
            set(true)  // again and again: macOS puts it back when a display comes or goes
            var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            if poll(&input, 1, 5000) != 0 { break }
        } while true
        exit(set(false) ? 0 : 1)
    }

    @discardableResult
    private nonisolated static func set(_ held: Bool) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return false }
        defer { IOServiceClose(connection) }
        var value: UInt64 = held ? 1 : 0
        return IOConnectCallScalarMethod(connection, 12, &value, 1, nil, nil) == KERN_SUCCESS  // kPMSetClamshellSleepState
    }
}
