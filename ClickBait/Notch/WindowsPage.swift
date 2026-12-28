import AppKit
import ClickBaitCore
import SwiftUI

/// Puts the window in front in a half, third, two-thirds, quarter, sixth or all of a screen, by clicking that part of
/// the screen's picture; with more displays, one picture each (Toolbox, user's ask, 2026-12-26).
struct WindowsPage: View {
    @State var app = WindowsPage.front()
    @State var allowed = AXInspector.isTrusted
    @State var pointed: Spot?
    @AppStorage("windowsGrid") private var grid = WindowGrid.halves
    @AppStorage("windowsRows") private var rows = false
    @AppStorage("windowsSplit") private var split = WindowSplit.even

    struct Spot: Equatable { let screen: Int, place: WindowPlace }

    static func front() -> NSRunningApplication? {
        NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current || $0.activationPolicy != .regular ? nil : $0 }
    }

    var body: some View {
        Group {
            if !allowed {
                EmptyNote(symbol: "rectangle.split.2x2", title: "Move windows from here", words: "Deckhand needs Accessibility to move another app's window.",
                          button: ("Allow Accessibility", { ToolHooks.allow(.accessibility) }))
            } else if let app { pictures(app) } else {
                EmptyNote(symbol: "rectangle.split.2x2", title: "No window in front", words: "Click the window you want to move, then come back here.")
            }
        }
        .foregroundStyle(Paper.ink)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                (app, allowed) = (Self.front(), AXInspector.isTrusted)
            }
        }
    }

    private func pictures(_ app: NSRunningApplication) -> some View {
        let screens = NSScreen.screens
        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 24, height: 24).accessibilityHidden(true) }
                Text(app.localizedName ?? "The app in front").font(.system(size: 16, weight: .bold)).lineLimit(1)
                Spacer()
                ForEach(WindowGrid.allCases, id: \.self) { choice in
                    Button(choice.rawValue.capitalized) { (grid, pointed) = (choice, nil) }
                        .buttonStyle(PaperButtonStyle(selected: grid == choice, compact: true))
                        .accessibilityAddTraits(grid == choice ? .isSelected : [])
                }
            }
            if grid.turns {
                HStack(spacing: 8) {
                    if grid == .thirds {
                        ForEach(WindowSplit.allCases, id: \.self) { choice in
                            let words = Self.words(choice)
                            Button { (split, pointed) = (choice, nil) } label: { SplitSign(split: choice, rows: rows) }
                                .buttonStyle(PaperButtonStyle(selected: split == choice, compact: true))
                                .help(words).accessibilityLabel(words)
                                .accessibilityAddTraits(split == choice ? .isSelected : [])
                        }
                    }
                    Spacer()
                    ForEach([false, true], id: \.self) { choice in
                        Button(choice ? "Horizontal" : "Vertical") { (rows, pointed) = (choice, nil) }
                            .buttonStyle(PaperButtonStyle(selected: rows == choice, compact: true))
                            .accessibilityAddTraits(rows == choice ? .isSelected : [])
                    }
                }
            }
            GeometryReader { geometry in
                let widths = Self.widths(screens.map { (Self.isBuiltIn($0), $0.frame.width / $0.frame.height) }, in: CGSize(width: geometry.size.width, height: geometry.size.height - 24))
                HStack(alignment: .top, spacing: Self.gap) {
                    ForEach(screens.indices, id: \.self) { index in
                        let size = screens[index].frame.size, here = pointed?.screen == index ? pointed?.place : nil
                        VStack(spacing: 4) {
                            ScreenPicture(places: grid.places(rows: rows, split: split), pointed: here, name: screens[index].localizedName) { place, on in
                                let spot = Spot(screen: index, place: place)
                                if on { pointed = spot } else if pointed == spot { pointed = nil }
                            } choose: { move(app, to: $0, of: screens[index]) }
                                .frame(width: widths[index], height: widths[index] * size.height / size.width)
                            Text(here?.title ?? (screens.count > 1 ? screens[index].localizedName : "Click where it should go"))
                                .font(.system(size: 13, weight: here == nil ? .regular : .semibold)).foregroundStyle(here == nil ? Paper.soft : Paper.ink).lineLimit(1)
                        }
                        .frame(width: widths[index])
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private static func words(_ split: WindowSplit) -> String {
        switch split {
        case .even: "Three thirds"
        case .smallFirst: "One third, then two-thirds"
        case .bigFirst: "Two-thirds, then one third"
        }
    }

    static let gap: CGFloat = 16

    static func isBuiltIn(_ screen: NSScreen) -> Bool {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
    }

    /// The pictures' widths: as big as fits, the Mac's own screen always smaller than a monitor
    /// (user's ask, 2026-12-26), whatever their real sizes. `shape`: width over height.
    static func widths(_ screens: [(builtIn: Bool, shape: CGFloat)], in room: CGSize) -> [CGFloat] {
        let narrowest = screens.filter { !$0.builtIn }.map(\.shape).min()
        // By area, so a monitor turned upright is still the bigger one.
        let shares = screens.map { screen in screen.builtIn ? narrowest.map { min(0.7, sqrt(0.42 * $0 / screen.shape)) } ?? 1 : 1 }
        let across = zip(screens, shares).reduce(0) { $0 + $1.0.shape * $1.1 }
        let height = max(0, min(room.height, (room.width - gap * CGFloat(max(0, screens.count - 1))) / max(across, 0.1)))
        return zip(screens, shares).map { height * $1 * $0.shape }
    }

    private func move(_ app: NSRunningApplication, to place: WindowPlace, of screen: NSScreen) {
        // Under the menu bar and clear of the Dock, from AppKit's y up to Accessibility's y down.
        let free = screen.visibleFrame, top = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = place.frame(in: Rect(x: free.minX, y: top - free.maxY, width: free.width, height: free.height))
        if let problem = AXInspector.moveFrontWindow(of: app.processIdentifier, to: frame) { ToolHooks.say("\(app.localizedName ?? "that app") \(problem)") }
    }
}

/// A split drawn small, as fractions were too small to read (user's ask, 2026-12-27).
private struct SplitSign: View {
    let split: WindowSplit
    let rows: Bool

    var body: some View {
        let places = WindowGrid.thirds.places(rows: rows, split: split), size = CGSize(width: 42, height: 18)
        ZStack(alignment: .topLeading) {
            ForEach(places, id: \.title) { place in
                RoundedRectangle(cornerRadius: 2, style: .continuous).padding(1)
                    .frame(width: place.part.width * size.width, height: place.part.height * size.height)
                    .offset(x: place.part.x * size.width, y: place.part.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// A small screen divided into its places; the one pointed at shows where the window would be.
private struct ScreenPicture: View {
    let places: [WindowPlace]
    let pointed: WindowPlace?
    let name: String
    let point: (WindowPlace, Bool) -> Void
    let choose: (WindowPlace) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let (w, h) = (geometry.size.width, geometry.size.height), shown = pointed?.part ?? Rect(x: 0, y: 0, width: 1, height: 1)
            ZStack(alignment: .topLeading) {
                Paper.ink.opacity(0.09)
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.8)).padding(4)
                    .frame(width: shown.width * w, height: shown.height * h).offset(x: shown.x * w, y: shown.y * h)
                    .opacity(pointed == nil ? 0 : 1)
                    .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: pointed)
                Path { path in
                    for x in Set(places.map(\.part.x)) where x > 0 { path.move(to: CGPoint(x: x * w, y: 0)); path.addLine(to: CGPoint(x: x * w, y: h)) }
                    for y in Set(places.map(\.part.y)) where y > 0 { path.move(to: CGPoint(x: 0, y: y * h)); path.addLine(to: CGPoint(x: w, y: y * h)) }
                }
                .stroke(Paper.ink.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ForEach(places, id: \.title) { place in
                    Button { choose(place) } label: { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .frame(width: place.zone.width * w, height: place.zone.height * h)
                        .onHover { point(place, $0) }
                        .accessibilityLabel("\(place.title), \(name)")
                        .offset(x: place.zone.x * w, y: place.zone.y * h)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Paper.ink, lineWidth: 2).allowsHitTesting(false))
    }
}
