import AppKit
import ClickBaitCore
import SwiftUI

/// What's listening on this Mac's ports, with a Stop (Toolbox, user's ask, 2026-12-26): your own
/// programs first, macOS's below without one.
struct PortsPage: View {
    @State var programs: [PortProgram]?
    @State private var asking: PortProgram?
    @State private var stopping: pid_t?

    var body: some View {
        Group {
            if let programs, programs.isEmpty {
                EmptyNote(symbol: "network", title: "No ports in use", words: "Servers you start on this Mac show here, with a button to stop them.")
            } else if let programs {
                ScrollView { VStack(spacing: 4) { ForEach(programs) { row($0) } } }
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(NotchPalette.text)
        .task {
            while !Task.isCancelled {
                if let found = await PortProgram.listening() { programs = found }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func row(_ program: PortProgram) -> some View {
        HStack(spacing: 10) {
            Text(program.ports.prefix(4).map(String.init).joined(separator: ", ") + (program.ports.count > 4 ? " +\(program.ports.count - 4)" : ""))
                .font(.system(size: 13, weight: .bold).monospacedDigit()).frame(width: 150, alignment: .leading)
                .help(program.ports.map(String.init).joined(separator: ", "))
            Text(program.name).lineLimit(1)
            if let folder = program.folder { Text(folder).foregroundStyle(NotchPalette.secondary).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 0)
            if asking == program {
                AskDelete(question: "Stop it?", yes: { asking = nil; stop(program) }, no: { asking = nil }).frame(width: 150)
            } else if program.mayStop {
                Button(stopping == program.id ? "Stopping…" : "Stop") { asking = program }
                    .buttonStyle(PaperButtonStyle(compact: true)).disabled(stopping != nil)
                    .accessibilityLabel("Stop \(program.name) on port \(program.ports[0])")
            } else {
                Text(program.id == getpid() ? "This is Deckhand" : "Part of macOS").foregroundStyle(NotchPalette.secondary)
            }
        }
        .toolRow()
    }

    private func stop(_ program: PortProgram) {
        stopping = program.id
        Task {
            let stopped = await program.stop()
            ToolHooks.say(stopped ? "stopped \(program.name), port \(program.ports[0]) is free ✓" : "\(program.name) didn't stop")
            if let found = await PortProgram.listening() { programs = found }
            stopping = nil
        }
    }
}

struct PortProgram: Identifiable, Equatable, Sendable {
    let id: pid_t
    let path: String
    let name: String
    /// Where it was started: which of three "node"s it is.
    let folder: String?
    let ports: [Int]
    var mayStop: Bool { id != getpid() && !ListeningPorts.isPartOfMacOS(path) }

    /// This user's; nil when they couldn't be read.
    static func listening() async -> [PortProgram]? {
        await Task.detached(priority: .userInitiated) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            process.arguments = ["-nP", "-a", "-u", "\(getuid())", "-iTCP", "-sTCP:LISTEN", "-F", "pn"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return ListeningPorts.parse(output).compactMap { pid, ports in path(of: pid).map { program(pid, $0, ports) } }
                .sorted { ($0.mayStop ? 0 : 1, $0.ports[0], $0.id) < ($1.mayStop ? 0 : 1, $1.ports[0], $1.id) }
        }.value
    }

    /// Asked to finish, not forced; only if it's still the same program (pids are used again).
    func stop() async -> Bool {
        guard Self.path(of: id) == path else { return true }
        if NSRunningApplication(processIdentifier: id)?.terminate() != true { kill(id, SIGTERM) }
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(250))
            if Self.path(of: id) != path { return true }
        }
        return false
    }

    private static func program(_ pid: pid_t, _ path: String, _ ports: [Int]) -> PortProgram {
        let app = NSRunningApplication(processIdentifier: pid)?.localizedName
        return PortProgram(id: pid, path: path, name: app ?? URL(fileURLWithPath: path).lastPathComponent, folder: app == nil ? folder(of: pid) : nil, ports: ports)
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    private static func folder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        return ["", "/", NSHomeDirectory()].contains(path) ? nil : URL(fileURLWithPath: path).lastPathComponent
    }
}
