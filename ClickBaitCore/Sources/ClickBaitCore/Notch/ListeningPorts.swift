import Foundation

/// What's listening on this Mac's ports (Toolbox's Ports), from `lsof -F pn`.
public enum ListeningPorts {
    /// Each process's ports, lowest first: one line "p<pid>", then an "n<address>:<port>" for each.
    public static func parse(_ output: String) -> [Int32: [Int]] {
        var found: [Int32: Set<Int>] = [:], pid: Int32?
        for line in output.split(whereSeparator: \.isNewline) {
            switch line.first {
            case "p": pid = Int32(line.dropFirst())
            case "n":
                // "*:3000", "127.0.0.1:8080", "[::1]:5432"
                guard let pid, let colon = line.lastIndex(of: ":"), let port = Int(line[line.index(after: colon)...]) else { continue }
                found[pid, default: []].insert(port)
            default: continue
            }
        }
        return found.mapValues { $0.sorted() }
    }

    /// macOS's own programs come back by themselves, and stopping one breaks something: no Stop for them.
    /// What you may run yourself from /usr/bin (ssh, nc, ruby) isn't one.
    public static func isPartOfMacOS(_ path: String) -> Bool {
        ["/System/", "/usr/libexec/", "/usr/sbin/"].contains { path.hasPrefix($0) }
    }
}
