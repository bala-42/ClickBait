import AppKit
import ClickBaitCore
import IOKit
import ObjectiveC
import SwiftUI

/// Displays (Toolbox → Controls; user's ask, 2026-12-30, Brightness until then): each screen's light, a
/// monitor's input, Night Shift and True Tone, and the keyboard's light.
@MainActor @Observable
final class DisplaysModel {
    struct Screen: Identifiable, Sendable {
        let id: CGDirectDisplayID
        let name: String
        let builtIn: Bool
        /// Nil: it doesn't let a Mac set it.
        var level: Double?
        var inputs: [UInt8] = []
        var input: UInt8?
    }

    static let shared = DisplaysModel()
    private(set) var screens: [Screen] = []
    private(set) var keyboard: Double?
    /// Nil when this Mac hasn't got it.
    private(set) var nightShift: Bool?
    private(set) var trueTone: Bool?
    /// Levels a monitor hasn't been sent yet: only the latest matters while a bar is dragged.
    @ObservationIgnored private var waiting: [CGDirectDisplayID: Double] = [:]
    @ObservationIgnored private var sender: Task<Void, Never>?

    func refresh(live: Bool = !AppDelegate.isHostingTests) async {
        guard live else { return }
        (keyboard, nightShift, trueTone) = (KeyboardBrightness.read(), ScreenColour.nightShift, ScreenColour.trueTone)
        var found = NSScreen.screens.compactMap { screen -> Screen? in
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let builtIn = CGDisplayIsBuiltin(id) != 0
            return Screen(id: id, name: builtIn ? "This Mac" : screen.localizedName, builtIn: builtIn, level: SystemBrightness.read(id))
        }
        .sorted { !$0.builtIn && $1.builtIn }
        // Monitors take a second to answer: the last answers until then.
        for index in found.indices where !found[index].builtIn {
            guard let last = screens.first(where: { $0.id == found[index].id }) else { continue }
            (found[index].level, found[index].inputs, found[index].input) = (found[index].level ?? last.level, last.inputs, last.input)
        }
        screens = found
        let answers = await MonitorCable.read(found.filter { !$0.builtIn }.map(\.id))
        for (id, answer) in answers {
            guard let index = screens.firstIndex(where: { $0.id == id }) else { continue }
            if waiting[id] == nil, sender == nil, let light = answer.level {
                screens[index].level = MonitorLink.level(backlight: light, picture: PictureDimmer.shared.picture(on: id))
            }
            (screens[index].inputs, screens[index].input) = (answer.inputs, answer.input)
        }
    }

    func setLevel(_ level: Double, on id: CGDirectDisplayID) {
        guard let index = screens.firstIndex(where: { $0.id == id }) else { return }
        screens[index].level = level
        guard !SystemBrightness.write(level, on: id) else { return }
        let (light, picture) = MonitorLink.split(level)
        PictureDimmer.shared.set(picture, on: id)
        waiting[id] = light
        guard sender == nil else { return }
        sender = Task {
            while let (id, level) = waiting.popFirst() {
                let sent = await MonitorCable.send(.brightness, level: level, to: id)
                if waiting.isEmpty { Log.app.notice("Displays: monitor \(id, privacy: .public) backlight to \(Int((level * 100).rounded()), privacy: .public)%, \(sent ? "sent" : "not sent", privacy: .public)") }
            }
            sender = nil
        }
    }

    func setInput(_ input: UInt8, on id: CGDirectDisplayID) {
        guard let index = screens.firstIndex(where: { $0.id == id }) else { return }
        screens[index].input = input
        Task { await MonitorCable.send(.input, value: UInt16(input), to: id) }
    }

    func setKeyboard(_ level: Double) { if KeyboardBrightness.write(level) { keyboard = level } }
    func toggleNightShift() { ScreenColour.nightShift = nightShift != true; nightShift = ScreenColour.nightShift }
    func toggleTrueTone() { ScreenColour.trueTone = trueTone != true; trueTone = ScreenColour.trueTone }

    #if DEBUG
    /// For pictures: nothing real is read or set.
    func debugFill(_ screens: [Screen], keyboard: Double?, nightShift: Bool?, trueTone: Bool?) {
        (self.screens, self.keyboard, self.nightShift, self.trueTone) = (screens, keyboard, nightShift, trueTone)
    }
    #endif
}

/// Darkens a monitor's picture, below what its backlight can do: its own colour table, scaled. macOS puts
/// the table back when Deckhand quits, so a dark monitor is never stuck that way.
@MainActor
final class PictureDimmer {
    static let shared = PictureDimmer()
    private struct Table { var red: [CGGammaValue], green: [CGGammaValue], blue: [CGGammaValue] }
    /// Each darkened monitor's picture (0…1) and its table from before.
    private var dimmed: [CGDirectDisplayID: (picture: Double, before: Table)] = [:]
    private var observers: [NSObjectProtocol] = []

    func picture(on id: CGDirectDisplayID) -> Double { dimmed[id]?.picture ?? 1 }

    func set(_ picture: Double, on id: CGDirectDisplayID) {
        guard picture < 1 || dimmed[id] != nil, let before = dimmed[id]?.before ?? Self.table(of: id) else { return }
        dimmed[id] = picture < 1 ? (picture, before) : nil
        Self.apply(before, scaled: picture, to: id)
        watch()
    }

    /// macOS puts its own table back when screens change or wake.
    private func watch() {
        guard observers.isEmpty else { return }
        let again: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated { for (id, one) in PictureDimmer.shared.dimmed { Self.apply(one.before, scaled: one.picture, to: id) } }
        }
        observers = [NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: again),
                     NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: again)]
    }

    private static func table(of id: CGDirectDisplayID) -> Table? {
        let size = CGDisplayGammaTableCapacity(id)
        guard size > 0 else { return nil }
        var table = Table(red: .init(repeating: 0, count: Int(size)), green: .init(repeating: 0, count: Int(size)), blue: .init(repeating: 0, count: Int(size))), count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, size, &table.red, &table.green, &table.blue, &count) == .success, count > 0 else { return nil }
        return Table(red: Array(table.red.prefix(Int(count))), green: Array(table.green.prefix(Int(count))), blue: Array(table.blue.prefix(Int(count))))
    }

    private static func apply(_ table: Table, scaled: Double, to id: CGDirectDisplayID) {
        let by = CGGammaValue(scaled)
        CGSetDisplayTransferByTable(id, UInt32(table.red.count), table.red.map { $0 * by }, table.green.map { $0 * by }, table.blue.map { $0 * by })
    }
}

/// Monitors, down their cables (`MonitorLink`), through IOKit's own calls for it: private, looked up at
/// run time like `SystemBrightness`, so without them a monitor just can't be set. All on one queue, as a
/// monitor needs a pause between orders.
private enum MonitorCable {
    struct Answer: Sendable { var level: Double?, inputs: [UInt8] = [], input: UInt8? }
    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias CopyEDID = @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
    private static let queue = DispatchQueue(label: "org.clickbait.monitors", qos: .userInitiated)
    /// Only on `queue`.
    nonisolated(unsafe) private static var cables: [CGDirectDisplayID: CFTypeRef] = [:]
    nonisolated(unsafe) private static var most: [CGDirectDisplayID: Int] = [:]
    /// What a monitor said it can do doesn't change, and takes it a while to say.
    nonisolated(unsafe) private static var inputs: [CGDirectDisplayID: [UInt8]] = [:]
    private static let pause: UInt32 = 50_000

    private static let calls: (create: Create, read: Transfer, write: Transfer, edid: CopyEDID)? = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        guard let create = dlsym(everywhere, "IOAVServiceCreateWithService"), let read = dlsym(everywhere, "IOAVServiceReadI2C"),
              let write = dlsym(everywhere, "IOAVServiceWriteI2C"), let edid = dlsym(everywhere, "IOAVServiceCopyEDID") else { return nil }
        return (unsafeBitCast(create, to: Create.self), unsafeBitCast(read, to: Transfer.self),
                unsafeBitCast(write, to: Transfer.self), unsafeBitCast(edid, to: CopyEDID.self))
    }()

    private static func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    static func read(_ ids: [CGDirectDisplayID]) async -> [CGDirectDisplayID: Answer] {
        await onQueue {
            find(ids)
            return cables.mapValues { _ in Answer() }.reduce(into: [:]) { all, one in
                let id = one.key
                var answer = Answer()
                if let light = ask(.brightness, of: id), light.most > 0 {
                    most[id] = light.most
                    answer.level = min(1, Double(light.now) / Double(light.most))
                }
                answer.input = ask(.input, of: id).map { UInt8($0.now & 0xFF) }
                if inputs[id] == nil { inputs[id] = askInputs(of: id) }
                answer.inputs = inputs[id] ?? []
                all[id] = answer
            }
        }
    }

    static func send(_ control: MonitorLink.Control, level: Double, to id: CGDirectDisplayID) async -> Bool {
        await onQueue { write(MonitorLink.set(control, to: UInt16((level * Double(most[id] ?? 100)).rounded())), to: id) }
    }

    static func send(_ control: MonitorLink.Control, value: UInt16, to id: CGDirectDisplayID) async {
        await onQueue { write(MonitorLink.set(control, to: value), to: id) }
    }

    /// Which cable goes to which screen, by the maker, model and number each says it has.
    private static func find(_ ids: [CGDirectDisplayID]) {
        cables = [:]
        var iterator = io_iterator_t(), left = ids
        guard let calls, !ids.isEmpty, IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard IORegistryEntryCreateCFProperty(service, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String == "External",
                  let cable = calls.create(nil, service)?.takeRetainedValue() else { continue }
            var data: Unmanaged<CFData>?
            guard calls.edid(cable, &data) == KERN_SUCCESS, let edid = data?.takeRetainedValue() as Data?,
                  let identity = MonitorLink.Identity(edid: Array(edid.prefix(16))),
                  let index = left.firstIndex(where: { .init(vendor: CGDisplayVendorNumber($0), model: CGDisplayModelNumber($0), serial: CGDisplaySerialNumber($0)) == identity })
            else { continue }
            cables[left.remove(at: index)] = cable
        }
    }

    @discardableResult
    private static func write(_ packet: [UInt8], to id: CGDirectDisplayID) -> Bool {
        guard let calls, let cable = cables[id] else { return false }
        var bytes = packet
        let sent = calls.write(cable, 0x37, 0x51, &bytes, UInt32(bytes.count)) == KERN_SUCCESS
        usleep(pause)
        return sent
    }

    /// Up to three times: a monitor misses one now and then.
    private static func exchange<T>(_ packet: [UInt8], with id: CGDirectDisplayID, length: Int, _ understand: ([UInt8]) -> T?) -> T? {
        guard let calls, let cable = cables[id] else { return nil }
        for _ in 0..<3 {
            guard write(packet, to: id) else { continue }
            var reply = [UInt8](repeating: 0, count: length)
            if calls.read(cable, 0x37, 0, &reply, UInt32(length)) == KERN_SUCCESS, let answer = understand(reply) { return answer }
            usleep(pause)
        }
        return nil
    }

    private static func ask(_ control: MonitorLink.Control, of id: CGDirectDisplayID) -> (now: Int, most: Int)? {
        exchange(MonitorLink.ask(control), with: id, length: 11) { MonitorLink.value(in: $0, of: control) }
    }

    /// Nil when it broke off, to be asked again next time.
    private static func askInputs(of id: CGDirectDisplayID) -> [UInt8]? {
        var text = ""
        while text.utf8.count < 2_000 {
            let offset = text.utf8.count
            guard let piece = exchange(MonitorLink.askAbilities(from: offset), with: id, length: 38, MonitorLink.abilities) else { return nil }
            if piece.isEmpty { break }
            text += piece
        }
        return MonitorLink.inputs(in: text)
    }
}

/// Night Shift and True Tone, through CoreBrightness: Apple's own, private, looked up at run time like
/// `KeyboardBrightness`. Nil when it isn't there or this Mac hasn't got it.
@MainActor
private enum ScreenColour {
    private typealias Is = @convention(c) (AnyObject, Selector) -> Bool
    private typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Bool
    private typealias Status = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool

    private static func client(_ name: String) -> NSObject? {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        return (NSClassFromString(name) as? NSObject.Type)?.init()
    }
    private static let night = client("CBBlueLightClient"), tone = client("CBTrueToneClient")

    private static func call<T>(_ object: NSObject, _ name: String, as type: T.Type) -> (T, Selector)? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector), let made = class_getMethodImplementation(Swift.type(of: object), selector) else { return nil }
        return (unsafeBitCast(made, to: type), selector)
    }

    static var nightShift: Bool? {
        get {
            guard let night, let (read, selector) = call(night, "getBlueLightStatus:", as: Status.self) else { return nil }
            // Its struct is 40 bytes, with room to spare: the second says whether it's on.
            var status = [UInt8](repeating: 0, count: 128)
            return read(night, selector, &status) ? status[1] != 0 : nil
        }
        set {
            guard let newValue, let night, let (set, selector) = call(night, "setEnabled:", as: Set.self) else { return }
            _ = set(night, selector, newValue)
        }
    }

    static var trueTone: Bool? {
        get {
            guard let tone, let (available, first) = call(tone, "available", as: Is.self), available(tone, first),
                  let (enabled, second) = call(tone, "enabled", as: Is.self) else { return nil }
            return enabled(tone, second)
        }
        set {
            guard let newValue, let tone, let (set, selector) = call(tone, "setEnabled:", as: Set.self) else { return }
            _ = set(tone, selector, newValue)
        }
    }
}

struct DisplaysPage: View {
    private let model = DisplaysModel.shared

    var body: some View {
        VStack(spacing: 12) {
            ForEach(model.screens) { screen in
                LevelBar(title: screen.name, symbol: screen.builtIn ? "laptopcomputer" : "display", value: screen.level, missing: "Only its own buttons") {
                    model.setLevel($0, on: screen.id)
                } extra: {
                    if screen.inputs.count > 1 { inputs(of: screen) }
                }
            }
            LevelBar(title: "Keyboard", symbol: "light.max", value: model.keyboard, missing: "Not on this Mac", set: model.setKeyboard) {}
            HStack(spacing: 12) {
                colour("Night Shift", "moon.stars", on: model.nightShift, says: "Warmer at night", action: model.toggleNightShift)
                colour("True Tone", "sun.haze", on: model.trueTone, says: "Follows the room's light", action: model.toggleTrueTone)
            }
            .frame(height: 48)
        }
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in Task { await model.refresh() } }
    }

    private func inputs(of screen: DisplaysModel.Screen) -> some View {
        CardMenu(name: "\(screen.name)'s input", items: screen.inputs.map { input in
            .init(title: MonitorLink.inputName(input), chosen: input == screen.input) { model.setInput(input, on: screen.id) }
        }) { Text(screen.input.map(MonitorLink.inputName) ?? "Input") }
            .help("What this monitor shows. Another input takes this Mac's picture off it.")
    }

    private func colour(_ title: String, _ symbol: String, on: Bool?, says: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: on == true ? symbol + ".fill" : symbol).font(.system(size: 18, weight: .medium)).frame(width: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 14, weight: .bold))
                    Text(on == nil ? "Not on this Mac" : on == true ? "On" : says).font(.system(size: 12)).opacity(0.75)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(on == true ? Color.white : Paper.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(on == true ? AnyShapeStyle(Paper.ink) : AnyShapeStyle(Color.white.opacity(0.72)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(on == nil)
        .accessibilityLabel(title)
        .accessibilityValue(on == nil ? "Not on this Mac" : on == true ? "on" : "off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A big bar you drag, filled as far as its level.
private struct LevelBar<Extra: View>: View {
    let title: String
    let symbol: String
    let value: Double?
    /// In place of its level when it has none.
    let missing: String
    let set: (Double) -> Void
    /// Beside its level, taking its own clicks.
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Paper.ink.opacity(0.09)
                Color.white.opacity(0.72).frame(width: geometry.size.width * (value ?? 0))
                HStack(spacing: 12) {
                    Image(systemName: symbol).symbolRenderingMode(.monochrome).font(.system(size: 22, weight: .medium)).frame(width: 40)
                    Text(title).font(.system(size: 18, weight: .bold)).lineLimit(1)
                }
                .foregroundStyle(Paper.ink)
                .padding(.horizontal, 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                if value != nil { set(min(1, max(0, drag.location.x / geometry.size.width))) }
            })
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue(value.map { "\(Int(($0 * 100).rounded())) percent" } ?? missing)
            .accessibilityAdjustableAction { direction in
                if let value { set(min(1, max(0, value + (direction == .increment ? 0.1 : -0.1)))) }
            }
        }
        .overlay(alignment: .trailing) {
            HStack(spacing: 12) {
                extra()
                Text(value.map { "\(Int(($0 * 100).rounded()))%" } ?? missing)
                    .font(.system(size: value == nil ? 14 : 24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Paper.ink)
                    .frame(minWidth: 64, alignment: .trailing)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.trailing, 16)
        }
    }
}
