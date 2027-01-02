import AppKit
import Carbon.HIToolbox
import ClickBaitCore

/// "Finish my sentence" (user's ask, 2026-12-31): pause while writing and the next few words appear in grey at the caret. ⇥ takes
/// a word, → all of them, Esc puts them away, typing on keeps what still fits. The model Deckhand keeps loaded
/// continues the text before the caret, knowing the window's text around it and, if the user lets it, how they wrote before
/// (`WritingStore`). Otherwise nothing is saved, and only how long it took is logged.
@MainActor
final class SentenceFinisher {
    static let shared = SentenceFinisher()
    enum Key {
        case word, all, hide
        /// ⇥ a word; → all of them, or the key above ⇥ where that isn't Esc (small keyboards; user's report, 2027-01-01).
        init?(code: Int64, isAboveTab: Bool) {
            switch code {
            case 48: self = .word
            case 124: self = .all
            default: if isAboveTab { self = .all } else { return nil }
            }
        }
    }

    /// Set by the app delegate.
    var enabled: () -> Bool = { false }
    var refuses: (_ bundleID: String?) -> Bool = { _ in true }
    var provider: () -> OllamaProvider? = { nil }
    /// "Remember how I write" is on.
    var remembers: () -> Bool = { false }
    var store = WritingStore.shared
    /// Types into the app in front; a test listens instead.
    var insert: @MainActor (String) -> Void = SentenceFinisher.type

    /// What's offered just now, exactly as shown.
    private(set) var offered: String?
    /// The text before the caret as it should be by now.
    private var before = ""
    private var spot: AXInspector.TypingSpot?
    private var pid: pid_t = 0
    private var asking: Task<Void, Never>?, watching: Task<Void, Never>?, waking: Task<Void, Never>?
    private var clicks: Any?
    /// One field being written in: what it held at first and holds now, and what goes to the model with it (kept the same
    /// all the while, so the model needn't read it again).
    private struct Field {
        let id = UUID(), pid: pid_t, app: String?, start: String, past: [String]
        var now: String, near: String? = nil, readAt: ContinuousClock.Instant? = nil
    }
    private var field: Field?
    /// Reading the window's text, which waits for the typing to stop and gives way to the next key.
    private var around: Task<Void, Never>?
    var reads: @Sendable (pid_t) -> String? = { AXInspector.textAroundField(pid: $0) }
    private var keeping: Task<Void, Never>?
    /// The letters typed since the last look, so the first ones in a field count as the user's.
    private var letters = ""
    private let label = NSTextField(labelWithString: "")
    private lazy var panel = makePanel()

    // MARK: Keys (called inside the event tap: quick)

    func take(_ key: Key) -> Bool {
        around?.cancel()
        guard let offered else { return false }
        switch key {
        case .hide: hide()
        case .word:
            let (word, rest) = SentenceCompletion.nextWord(of: offered)
            insert(word)
            advance(over: word, to: rest)
        case .all:
            insert(offered)
            advance(over: offered, to: nil)
        }
        return true
    }

    func typed(_ characters: String, isShortcut: Bool) {
        around?.cancel()
        if let offered, !isShortcut, let rest = SentenceCompletion.rest(of: offered, typed: characters) {
            return advance(over: characters, to: rest)
        }
        hide()
        guard !isShortcut else { return }
        if characters == "\u{7F}" { letters = String(letters.dropLast()) } else { letters += characters }
        ask()
    }

    /// `text` went in: the grey words that are left move along, and with none left the next are asked for.
    private func advance(over text: String, to rest: String?) {
        before += text
        letters += text
        guard let rest, var spot else {
            hide()
            return ask()
        }
        if !spot.isUnder { spot.caret = Rect(x: spot.caret.x + width(text), y: spot.caret.y, width: 0, height: spot.caret.height) }
        show(rest, at: spot)
    }

    func hide() {
        asking?.cancel()
        watching?.cancel()
        (asking, watching, offered, spot) = (nil, nil, nil, nil)
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        if panel.isVisible { panel.orderOut(nil) }
    }

    // MARK: Asking

    private func ask() {
        asking?.cancel()
        guard enabled() else { return }
        asking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))  // a pause, not every letter
            guard !Task.isCancelled else { return }
            await self?.look()
        }
    }

    private func look() async {
        // Deckhand's own fields take the keyboard without it being the app in front.
        guard enabled(), NSApp.keyWindow == nil, let app = NSWorkspace.shared.frontmostApplication, app != .current,
              !refuses(app.bundleIdentifier), Self.typesLetters, !ModelTurns.foregroundBusy, let provider = provider() else { return }
        let pid = app.processIdentifier
        guard let spot = await Self.read(pid), !Task.isCancelled else { return }
        if Dictation.Style(app: app.localizedName) != .code { follow(spot.before, pid: pid, app: app.localizedName) }
        guard SentenceCompletion.offers(role: spot.role, subrole: spot.subrole, app: app.localizedName, next: spot.next),
              let context = SentenceCompletion.context(spot.before) else { return }
        let started = ContinuousClock.now
        do {
            let answer = try await provider.complete(SentenceCompletion.prompt(context, past: field?.past ?? [], near: field?.near))
            guard !Task.isCancelled, let words = SentenceCompletion.suggestion(answer.text, after: spot.before, cut: answer.cut) else { return }
            (self.pid, before) = (pid, spot.before)
            show(words, at: spot)
            Log.input.info("Finish: words offered after \(String(describing: ContinuousClock.now - started), privacy: .public)")
        } catch {
            guard !Task.isCancelled else { return }
            Log.input.info("Finish: no answer (\(error.localizedDescription, privacy: .public))")
            // Not loaded: loading takes longer than anyone waits for a word, so it's done on the side.
            if waking == nil { waking = Task { await provider.warmUp(); self.waking = nil } }
        }
    }

    // MARK: What it goes by

    /// The field now holds `before`: the same one written on, or another (what was written in the last is then kept).
    func follow(_ before: String, pid: pid_t, app: String?) {
        defer { letters = "" }
        // No longer than the keys make it (some room for autocorrect): more was pasted, or it's another field with someone's
        // text in it, and neither is how the user writes.
        if let field, field.pid == pid, before.count <= field.now.count + letters.count + 20,
           WritingMemory.typed(from: field.start, to: before) != nil {
            self.field?.now = before
        } else {
            keep()
            let start = before.hasSuffix(letters) ? String(before.dropLast(letters.count)) : before
            field = Field(pid: pid, app: app, start: start, past: remembers() ? store.memory.examples(app: app) : [], now: before)
        }
        readAround()
        keeping?.cancel()
        keeping = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.keep() }
        }
    }

    /// Only the user's own words, and only when they've let it.
    func keep() {
        guard remembers(), let field, let typed = WritingMemory.typed(from: field.start, to: field.now) else { return }
        store.add(typed, app: field.app)
    }

    /// The window's text, read once and again every 3 minutes; it's used from the next pause on, so this one isn't held up.
    /// Only after 1.5 s without a key: each message sent starts a new field, and reading WhatsApp's window as the next
    /// was being typed held up its letters (user's report, 2027-01-02).
    private func readAround() {
        around?.cancel()
        guard let field, field.readAt.map({ ContinuousClock.now - $0 > .seconds(180) }) ?? true else { return }
        around = Task { [weak self, reads] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, self?.field?.id == field.id else { return }
            let started = ContinuousClock.now, reading = Task.detached(priority: .utility) { reads(field.pid) }
            let text = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
            guard !Task.isCancelled, let self, self.field?.id == field.id else { return }
            self.field?.near = text
            self.field?.readAt = .now
            Log.input.info("Finish: window read in \(String(describing: ContinuousClock.now - started), privacy: .public)")
        }
    }

    private static func read(_ pid: pid_t) async -> AXInspector.TypingSpot? {
        await Task.detached(priority: .userInitiated) { AXInspector.typingSpot(pid: pid) }.value
    }

    /// Chinese, Japanese and the like compose words with ⇥ and Esc of their own.
    private static var typesLetters: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let type = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return true }
        return Unmanaged<CFString>.fromOpaque(type).takeUnretainedValue() == kTISTypeKeyboardLayout
    }

    // MARK: Showing

    func show(_ words: String, at spot: AXInspector.TypingSpot) {
        label.font = Self.font(for: spot)
        guard let words = SentenceCompletion.fitting(words, width: spot.fieldRight - spot.caret.x, measure: { Double(self.width($0)) }) else { return hide() }
        (offered, self.spot) = (words, spot)
        label.stringValue = words
        // Under a paragraph they're on a strip of their own: there may be text behind.
        label.drawsBackground = spot.isUnder
        label.backgroundColor = NSColor(white: 0.13, alpha: 1)
        label.textColor = NSColor(white: spot.isUnder ? 0.85 : 0.55, alpha: 1)  // 0.55 reads on white and on black: the app may be either
        let size = label.fittingSize, primary = NSScreen.screens.first?.frame.height ?? 0
        // The label pads its text by 2 pt a side; its middle sits on the line's middle.
        panel.setFrame(CGRect(x: spot.caret.x - 2, y: primary - spot.caret.y - spot.caret.height / 2 - size.height / 2,
                              width: size.width, height: size.height), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
        if clicks == nil {
            clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] _ in
                MainActor.assumeIsolated { self?.hide() }
            }
        }
        watch()
    }

    /// The text can change without a key (autocorrect, a sent message, a scroll): the words follow it, or go.
    private func watch() {
        watching?.cancel()
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self else { return }
                guard enabled(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return hide() }
                let now = await Self.read(pid)
                guard !Task.isCancelled else { return }  // a key came meanwhile
                guard let now, now.before.suffix(40) == before.suffix(40) else { return hide() }
                if now.caret != spot?.caret, let offered { return show(offered, at: now) }
            }
        }
    }

    private func width(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: label.font ?? .systemFont(ofSize: 13)]).width
    }

    /// The field's own font where it says; else the system's, at the size the line's height suggests.
    private static func font(for spot: AXInspector.TypingSpot) -> NSFont {
        let size = spot.fontSize ?? min(max(spot.caret.height * 0.8, 9), 48)
        return spot.fontName.flatMap { NSFont(name: $0, size: size) } ?? .systemFont(ofSize: size)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = WindowLayers.guidance
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        label.maximumNumberOfLines = 1
        panel.contentView = label
        return panel
    }

    /// As if typed, so the clipboard isn't touched; after Deckhand's own key tap, which never sees it.
    private static func type(_ text: String) {
        var piece: [UniChar] = []
        func send() {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: piece.count, unicodeString: piece)
                event?.post(tap: .cgAnnotatedSessionEventTap)
            }
            piece = []
        }
        for character in text {  // macOS takes 20 units at a time
            if piece.count + character.utf16.count > 20, !piece.isEmpty { send() }
            piece += character.utf16
        }
        if !piece.isEmpty { send() }
    }
}
