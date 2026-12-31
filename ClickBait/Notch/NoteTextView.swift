import AppKit
import ClickBaitCore
import SwiftUI

/// The shelf's note as a real text view (user's ask, 2026-10-25), for lists that behave as in
/// Notes (`NoteEditing`): Return carries a list on, Tab and ⇧Tab indent, a click on ☐ ticks
/// it, text or a link dropped on it lands on a new line. Edits go through the text system,
/// so ⌘Z undoes them.
struct NoteTextView: NSViewRepresentable {
    @Bindable var note: NotchController.Note
    var size: CGFloat = 12
    let onFocus: (Bool) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let box = NoteTextBox()
        box.layoutManager?.delegate = box  // short links; asking for it is also what draws the answers
        box.size = size
        box.delegate = context.coordinator
        // The one being typed in is the note's.
        box.onFocus = { [weak box, note] focused in
            if focused { note.textView = box }
            onFocus(focused)
        }
        box.backgroundColor = .clear  // drawn all the same: its lines (`drawBackground`)
        box.drawsBackground = true
        box.isRichText = false
        box.allowsUndo = true
        box.font = box.plain
        box.appearance = NSAppearance(named: .aqua)  // black ink, whatever the window wears
        box.textColor = NSColor(LinedPage.ink)
        box.insertionPointColor = NSColor(NotchPalette.highlight)
        box.textContainerInset = NSSize(width: NoteTextBox.left - 5, height: 2)
        box.textContainer?.lineFragmentPadding = 5
        box.isAutomaticQuoteSubstitutionEnabled = false
        box.isAutomaticDashSubstitutionEnabled = false
        box.isVerticallyResizable = true
        box.autoresizingMask = [.width]
        box.textContainer?.widthTracksTextView = true
        box.usesFindBar = true
        box.isIncrementalSearchingEnabled = true
        box.registerForDraggedTypes([.string, .URL, .fileURL, .tiff, .png])
        box.string = note.text
        box.readPage()
        box.setAccessibilityLabel("Quick note")
        scroll.documentView = box
        note.textView = box
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let box = scroll.documentView as? NoteTextBox else { return }
        if box.size != size { box.size = size; box.readPage() }
        guard box.string != note.text else { return }
        box.string = note.text  // changed elsewhere (clear, a drop, dictation)
        context.coordinator.undo.removeAllActions()  // they were the other words'
        box.readPage()
    }

    func makeCoordinator() -> Coordinator { Coordinator(note: note) }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        let note: NotchController.Note
        /// Each page's own: ⌘Z never puts one page's words on another.
        let undo = UndoManager()
        init(note: NotchController.Note) { self.note = note }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func textDidChange(_ notification: Notification) {
            guard let box = notification.object as? NoteTextBox else { return }
            box.readPage()
            guard note.text != box.string else { return }
            note.text = box.string
        }

        func textViewDidChangeSelection(_ notification: Notification) { (notification.object as? NoteTextBox)?.caretMoved() }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let box = textView as? NoteTextBox else { return false }
            let caret = box.selectedRange().location
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                if let line = box.line, note.onReturn?((box.string as NSString).substring(with: line), line.location == 0, box) == true { return true }
                if box.isCode, let line = box.line {
                    // Code keeps its indent.
                    box.insertText("\n" + (box.string as NSString).substring(with: line).prefix { $0 == " " || $0 == "\t" }, replacementRange: box.selectedRange())
                    return true
                }
                guard let edit = NoteEditing.newline(in: box.string, at: caret) else { return false }
                box.apply(edit)
            case #selector(NSResponder.insertTab(_:)) where box.completion != nil:
                box.insertText(box.completion ?? "", replacementRange: box.selectedRange())
            case #selector(NSResponder.insertTab(_:)) where box.isCode:
                box.insertText("    ", replacementRange: box.selectedRange())
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                guard let edit = NoteEditing.indent(in: box.string, at: caret, outdent: selector == #selector(NSResponder.insertBacktab(_:))) else {
                    return false
                }
                box.apply(edit)
            default:
                return false
            }
            return true
        }
    }
}

/// The note's text view: ticks boxes on click, adds drops on a new line.
final class NoteTextBox: NSTextView, @preconcurrency NSLayoutManagerDelegate {
    var onFocus: (Bool) -> Void = { _ in }
    var size: CGFloat = 12
    /// A coding font for all of it, so sums and columns line up (user's ask, 2026-12-31).
    var plain: NSFont { .monospacedSystemFont(ofSize: size, weight: .regular) }
    private(set) var isCode = false
    /// The rest of a name begun on a maths page, in grey at the caret; Tab writes it.
    private(set) var completion: String? { didSet { if completion != oldValue { needsDisplay = true } } }
    /// What's written after a line: a sum's answer, what the page comes to (`PadPage`). Drawn, never in the text.
    private(set) var answers: [Int: String] = [:] { didSet { if answers != oldValue { needsDisplay = true } } }
    private var cuts: [ShortLink.Cut] = []

    /// The caret's line, without its end.
    var line: NSRange? {
        let text = string as NSString, caret = selectedRange()
        guard caret.length == 0 else { return nil }
        var line = text.lineRange(for: caret)
        while line.length > 0, let last = Unicode.Scalar(text.character(at: NSMaxRange(line) - 1)), CharacterSet.newlines.contains(last) { line.length -= 1 }
        return line
    }

    /// After any change: what kind of page it is, its looks, its answers and its links.
    func readPage() {
        guard !hasMarkedText() else { return }  // a letter still being composed
        isCode = PadPage.kind(of: string) == .code
        answers = PadPage.answers(string, rates: UnitsModel.shared.rates)
        dress()
        caretMoved()
    }

    func caretMoved() {
        completion = selectedRange().length == 0 && window?.firstResponder === self ? PadPage.completion(in: string, at: selectedRange().location, rates: UnitsModel.shared.rates) : nil
        shortenLinks()
    }

    /// Headings, bold and the rest, and code in its colours. Never part of the text: only how it's shown.
    private func dress() {
        let whole = NSRange(location: 0, length: (string as NSString).length), ink = NSColor(LinedPage.ink)
        let base: [NSAttributedString.Key: Any] = [.font: plain, .foregroundColor: ink, .paragraphStyle: ruled]
        typingAttributes = base
        defaultParagraphStyle = ruled
        guard let words = textStorage else { return }
        words.beginEditing()
        defer { words.endEditing() }
        words.setAttributes(base, range: whole)
        guard whole.length < 40_000 else { return }  // shortcut: a very long page stays plain, until one's slow to type in without this
        if isCode {
            for part in CodeColors.parts(of: string, language: PadPage.language(of: string)) {
                words.addAttribute(.foregroundColor, value: Self.code(part.kind), range: NSRange(part.range, in: string))
            }
            return
        }
        // The coding font has no boxes, and macOS would take the emoji.
        for box in string.ranges(of: /[☐☑]/) { words.addAttribute(.font, value: NSFont.systemFont(ofSize: size), range: NSRange(box, in: string)) }
        for part in PadStyle.parts(of: string) {
            func font(_ change: (NSFont) -> NSFont) {
                words.enumerateAttribute(.font, in: part.range) { font, range, _ in words.addAttribute(.font, value: change(font as? NSFont ?? plain), range: range) }
            }
            switch part.look {
            case .heading(let level): font { _ in .monospacedSystemFont(ofSize: size + CGFloat([4, 2, 1][min(level, 3) - 1]), weight: .bold) }
            case .bold: font { NSFontManager.shared.convert($0, toHaveTrait: .boldFontMask) }
            case .italic: font { NSFontManager.shared.convert($0, toHaveTrait: .italicFontMask) }
            case .strike: words.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: part.range)
            case .underline: words.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: part.range)
            case .done:
                words.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: ink.withAlphaComponent(0.6)],
                                    range: NSRange(location: part.range.location + 2, length: max(part.range.length - 2, 0)))
            case .remark: words.addAttribute(.foregroundColor, value: ink.withAlphaComponent(0.6), range: part.range)
            case .mark: words.addAttribute(.foregroundColor, value: ink.withAlphaComponent(0.4), range: part.range)
            }
        }
    }

    /// Dark enough to read on the cream page.
    private static func code(_ kind: CodeColors.Kind) -> NSColor {
        let hex: UInt32 = switch kind {
        case .comment: 0x4A6B34
        case .string: 0xA31515
        case .number: 0x0A6B4B
        case .keyword: 0x1D3FBF
        case .control: 0x9100AB
        case .function: 0x6F4E12
        case .type: 0x1B6378
        case .property: 0x12307A
        }
        return NSColor(Color(hex: hex))
    }

    /// Links shown short, but not the one the caret is in: that one can be edited.
    func shortenLinks() {
        let caret = selectedRange()
        let wanted = isCode ? [] : ShortLink.cuts(in: string)
            .filter { caret.location > NSMaxRange($0.link) || NSMaxRange(caret) < $0.link.location || window?.firstResponder !== self }.flatMap(\.cuts)
        guard wanted != cuts, let layoutManager else { return }
        cuts = wanted
        let all = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.invalidateGlyphs(forCharacterRange: all, changeInLength: 0, actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: all, actualCharacterRange: nil)
        needsDisplay = true
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>,
                       font: NSFont, forGlyphRange range: NSRange) -> Int {
        guard range.length > 0, !cuts.isEmpty else { return 0 }
        let first = characterIndexes[0], last = characterIndexes[range.length - 1]
        let near = cuts.filter { NSMaxRange($0.range) > first && $0.range.location <= last }
        guard !near.isEmpty else { return 0 }
        var shapes = Array(UnsafeBufferPointer(start: glyphs, count: range.length)), kinds = Array(UnsafeBufferPointer(start: properties, count: range.length))
        var dots: CGGlyph = 0, character: UniChar = 0x2026
        CTFontGetGlyphsForCharacters(font, &character, &dots, 1)
        for index in 0..<range.length {
            let place = characterIndexes[index]
            guard let cut = near.first(where: { NSLocationInRange(place, $0.range) }) else { continue }
            if cut.dots, place == cut.range.location { shapes[index] = dots } else { kinds[index] = .null }
        }
        layoutManager.setGlyphs(shapes, properties: kinds, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return range.length
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let completion, let screen = window?.convertFromScreen(firstRect(forCharacterRange: selectedRange(), actualRange: nil)) {
            (completion as NSString).draw(at: convert(screen, from: nil).origin, withAttributes: [.font: plain, .foregroundColor: NSColor(LinedPage.ink).withAlphaComponent(0.4)])
        }
        for answer in answerSpots { answer.written.draw(at: answer.place.origin) }
    }

    /// Under the last line of words (`point` in the window).
    func isBlank(at point: CGPoint) -> Bool {
        guard let layoutManager, let textContainer else { return false }
        layoutManager.ensureLayout(for: textContainer)
        let end = max(layoutManager.usedRect(for: textContainer).maxY, layoutManager.extraLineFragmentRect.maxY)
        return convert(point, from: nil).y > textContainerOrigin.y + end
    }

    /// Where each answer goes: drawn there, and copied with a click on it.
    var answerSpots: [(place: NSRect, words: String, written: NSAttributedString)] {
        guard !answers.isEmpty, let layoutManager, let textContainer else { return [] }
        var spots: [(place: NSRect, words: String, written: NSAttributedString)] = []
        layoutManager.ensureLayout(for: textContainer)
        let text = string as NSString
        var start = 0, index = 0
        while start <= text.length, index <= (answers.keys.max() ?? 0) {
            let line = text.lineRange(for: NSRange(location: start, length: 0))
            if let answer = answers[index] {
                let bare = text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
                // "12 * 4 =" has its sign already.
                let words = bare.hasSuffix("=") && answer.hasPrefix("= ") ? String(answer.dropFirst(2)) : answer
                let written = NSAttributedString(string: words, attributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor(Color(hex: Self.answerHex))])
                let end = max(line.location, NSMaxRange(line) - (text.substring(with: line).hasSuffix("\n") ? 2 : 1))
                let used = layoutManager.lineFragmentUsedRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: end), effectiveRange: nil)
                let wide = written.size()
                // On its line; one too long for it stays inside the page.
                let x = min(textContainerOrigin.x + used.maxX + 4, bounds.width - wide.width - 10)
                let place = NSRect(origin: NSPoint(x: max(x, 4), y: textContainerOrigin.y + used.maxY - wide.height + 1), size: wide)
                spots.append((place, answer.hasPrefix("= ") ? String(answer.dropFirst(2)) : answer, written))
            }
            index += 1
            guard NSMaxRange(line) > start else { break }
            start = NSMaxRange(line)
        }
        return spots
    }
    static let answerHex: UInt32 = 0x1F5FA8

    /// Antinote's keys (user's ask, 2026-12-31): ⌘B ⌘I ⌘U ⇧⌘X, ⇧⌘H a heading, ⌘/ left out, ⇧⌘M box, bullet or number, ⇧⌘K ticks;
    /// ⌘Return opens the link at the caret, ⌘F finds on the page, ⌘V pastes plain and reads a picture, ⇧⌘V pastes as it is.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection([.command, .shift, .option, .control]), key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        guard window?.firstResponder === self, keys == .command || keys == [.command, .shift] else { return super.performKeyEquivalent(with: event) }
        let chosen = selectedRange()
        switch (key, keys == .command) {
        case ("b", true) where !isCode: apply(NoteEditing.wrap("**", in: string, range: chosen))
        case ("i", true) where !isCode: apply(NoteEditing.wrap("*", in: string, range: chosen))
        case ("u", true) where !isCode: apply(NoteEditing.wrap("__", in: string, range: chosen))
        case ("x", false) where !isCode: apply(NoteEditing.wrap("~~", in: string, range: chosen))
        case ("h", false) where !isCode: apply(NoteEditing.heading(in: string, range: chosen))
        case ("m", false) where !isCode: apply(NoteEditing.cycle(in: string, range: chosen))
        case ("k", false) where !isCode: apply(NoteEditing.check(in: string, range: chosen))
        case ("/", true): apply(NoteEditing.remark(in: string, range: chosen))
        case ("\r", true):
            guard let link = ShortLink.cuts(in: string).first(where: { chosen.location >= $0.link.location && chosen.location <= NSMaxRange($0.link) }) else { return false }
            NSWorkspace.shared.open(link.url)
        case ("f", _):
            let find = NSMenuItem()
            find.tag = NSTextFinder.Action.showFindInterface.rawValue
            performTextFinderAction(find)
        case ("c", true) where isCode && chosen.length == 0:
            // Nothing selected on a page of code: all of it, without its first line.
            let code = string.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first ?? ""
            guard !code.isEmpty else { return true }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(code), forType: .string)
            Self.ownCopy = NSPasteboard.general.changeCount
            ToolHooks.say("copied")
        case ("v", false): pasteAsPlainText(nil)
        case ("v", true): paste(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// The last copy made off a page: it goes back as it was, bullets and all.
    private static var ownCopy = -1
    override func copy(_ sender: Any?) { super.copy(sender); Self.ownCopy = NSPasteboard.general.changeCount }
    override func cut(_ sender: Any?) { super.cut(sender); Self.ownCopy = NSPasteboard.general.changeCount }

    override func paste(_ sender: Any?) {
        let board = NSPasteboard.general
        if let words = board.string(forType: .string) {
            insertText(board.changeCount == Self.ownCopy ? words : NoteEditing.pasted(words, on: string), replacementRange: selectedRange())
        } else if let image = NSImage(pasteboard: board) { read(image) } else { super.paste(sender) }
    }

    /// "- " and "[] " become a bullet and a box as they're typed, "/x" ticks one.
    override func insertText(_ typed: Any, replacementRange: NSRange) {
        super.insertText(typed, replacementRange: replacementRange)
        guard let typed = typed as? String, typed == " " || typed == "x", !hasMarkedText(), let edit = NoteEditing.typed(in: string, at: selectedRange().location) else { return }
        apply(edit)
    }

    /// ⌥↑ and ⌥↓ move the line.
    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .option, event.keyCode == 126 || event.keyCode == 125 {
            if let edit = NoteEditing.move(in: string, range: selectedRange(), up: event.keyCode == 126) { apply(edit) }
            return
        }
        super.keyDown(with: event)
    }

    /// A picture's words, read on this Mac, on a new line.
    private func read(_ image: NSImage) {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        Task { @MainActor [weak self] in
            let words = await TextReader.read(picture).map(\.text).joined(separator: "\n")
            guard let self else { return }
            if words.isEmpty { return ToolHooks.say("no words in that picture") }
            replaceAll(with: NoteEditing.adding(words, to: string))
        }
    }

    /// Where the words start: its lines run from edge to edge.
    static let left: CGFloat = 13
    /// From one of the paper's lines to the next; wider for larger words.
    var pitch: CGFloat { max(LinedPage.pitch, (size * 1.45).rounded(.up)) }
    /// Each line of words on a line of the paper.
    private var ruled: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        (style.minimumLineHeight, style.maximumLineHeight) = (pitch, pitch)
        return style
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        NSColor(LinedPage.rule).setFill()
        let first = textContainerInset.height + pitch
        for line in max(Int((rect.minY - first) / pitch), 0)...max(Int((rect.maxY - first) / pitch) + 1, 0) {
            NSRect(x: 0, y: first + CGFloat(line) * pitch, width: bounds.width, height: 1).fill(using: .sourceOver)
        }
    }

    /// Replaces the whole text through the text system (undoable), the caret at `edit.caret`.
    func apply(_ edit: NoteEditing.Edit) {
        replaceAll(with: edit.text)
        let caret = min(edit.caret, (string as NSString).length)
        setSelectedRange(NSRange(location: caret, length: min(edit.length, (string as NSString).length - caret)))
    }

    func replaceAll(with text: String) {
        let all = NSRange(location: 0, length: (string as NSString).length)
        guard shouldChangeText(in: all, replacementString: text) else { return }
        replaceCharacters(in: all, with: text)
        didChangeText()
    }

    /// Text at the caret (dictation), on its own line's end when nothing is selected.
    func insertAtCaret(_ text: String) {
        window?.makeFirstResponder(self)
        insertText(text, replacementRange: selectedRange())
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let answer = answerSpots.first(where: { $0.place.insetBy(dx: -3, dy: -2).contains(point) }) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(answer.words, forType: .string)
            Self.ownCopy = NSPasteboard.general.changeCount
            return ToolHooks.say("copied")
        }
        let index = characterIndexForInsertion(at: point)
        // The box is the character the click lands on or just before.
        for candidate in [index, index - 1] {
            if let ticked = NoteEditing.tick(in: string, at: candidate) {
                let caret = selectedRange()
                replaceAll(with: ticked)
                setSelectedRange(caret)
                return
            }
        }
        super.mouseDown(with: event)
    }

    /// A page turned to on the pad is the one typed in.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let panel = window as? PadController.NotePanel, panel.awake { panel.makeFirstResponder(self) }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocus(false) }
        return resigned
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        // A picture on the pad: its words. In Inventory it's a file to keep.
        if window is PadController.NotePanel, NSImage.canInit(with: board), let image = NSImage(pasteboard: board) {
            read(image)
            return true
        }
        // Dropped words as pasted ones.
        if window is PadController.NotePanel, !ShelfDrop.hasFiles(board), let words = board.string(forType: .string) {
            replaceAll(with: NoteEditing.adding(NoteEditing.pasted(words, on: string), to: string))
            return true
        }
        // A file is for Inventory, not its path for the note.
        if let shelf = ShelfDrop.shelf, ShelfDrop.hasFiles(board) { return ShelfDrop.drop(board, into: shelf) }
        let dropped = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: false]) as? [URL])?
            .map { $0.isFileURL ? $0.path : $0.absoluteString }.joined(separator: "\n")
            ?? board.string(forType: .string)
        guard let dropped, !dropped.isEmpty else { return super.performDragOperation(sender) }
        replaceAll(with: NoteEditing.adding(dropped, to: string))
        setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        return true
    }
}
