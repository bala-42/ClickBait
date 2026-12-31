import Foundation

/// ⌘⇥ window switching (user's asks, after AltTab: ⌥⇥ 2026-11-02, ⌘⇥ in macOS's place 2026-12-26): which windows count, and the
/// selection moving through them. Pure: the app lists, draws and brings forward.
public enum WindowSwitch {
    public struct Window: Equatable, Sendable {
        public let id: UInt32
        public let pid: Int32
        public let layer: Int
        public let width: Double
        public let height: Double
        public let title: String
        public init(id: UInt32, pid: Int32, layer: Int, width: Double, height: Double, title: String) {
            (self.id, self.pid, self.layer, self.width, self.height, self.title) = (id, pid, layer, width, height, title)
        }
    }

    /// ⇥ with these held is the switcher's: ⌘, alone or with ⇧ (which goes back).
    public static func opens(command: Bool, option: Bool, control: Bool) -> Bool { command && !option && !control }

    /// Ordinary windows (layer 0, not tiny, not ClickBait's own), front to back as given.
    public static func eligible(_ windows: [Window], own: Int32) -> [Window] {
        windows.filter { $0.layer == 0 && $0.pid != own && $0.width >= 80 && $0.height >= 60 }
    }

    /// Where the selection starts: the window behind the front one (⇧: the last), as ⌘⇥ does.
    public static func first(count: Int, backwards: Bool) -> Int {
        guard count > 1 else { return 0 }
        return backwards ? count - 1 : 1
    }

    /// One step on, round the ends.
    public static func step(_ index: Int, count: Int, backwards: Bool) -> Int {
        guard count > 0 else { return 0 }
        return (index + (backwards ? -1 : 1) + count) % count
    }

    /// A window and where it is (Quartz).
    public struct Placed: Equatable, Sendable {
        public let id: UInt32, title: String, frame: Rect
        public init(id: UInt32, title: String, frame: Rect) { (self.id, self.title, self.frame) = (id, title, frame) }
    }

    /// The window a browser means by `title` and `frame`. Several can share a place (one behind another, or on other desktops)
    /// and two can share a title; `sure` when both fit. Nil when neither says which.
    public static func match(title: String, frame: Rect, among windows: [Placed]) -> (window: Placed, sure: Bool)? {
        func there(_ window: Placed) -> Bool {
            abs(window.frame.x - frame.x) < 3 && abs(window.frame.y - frame.y) < 3 && abs(window.frame.width - frame.width) < 3 && abs(window.frame.height - frame.height) < 3
        }
        if let both = windows.first(where: { $0.title == title && there($0) }) { return (both, true) }
        let named = windows.filter { $0.title == title }, placed = windows.filter(there)
        return (named.count == 1 ? named.first : placed.count == 1 ? placed.first : named.first).map { ($0, false) }
    }
}
