import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Takes anything dragged from any app. Not SwiftUI's `onDrop`: macOS hands over promised
    /// files (Photos, Mail, a browser's picture) only inside the window's own drop call.
    func catchesDrops(_ targeted: @escaping (Bool) -> Void = { _ in }, drop: @escaping (NSPasteboard) -> Bool) -> some View {
        background(DropCatcher(targeted: targeted, drop: drop))
    }
}

private struct DropCatcher: NSViewRepresentable {
    let targeted: (Bool) -> Void
    let drop: (NSPasteboard) -> Bool

    func makeNSView(context: Context) -> DropCatcherView { DropCatcherView() }
    func updateNSView(_ view: DropCatcherView, context: Context) { (view.targeted, view.drop) = (targeted, drop) }
}

final class DropCatcherView: NSView {
    var targeted: (Bool) -> Void = { _ in }
    var drop: (NSPasteboard) -> Bool = { _ in false }

    /// The general kinds, which stand for all of theirs, and the usual ones by name.
    static let types: [NSPasteboard.PasteboardType] = [UTType.data, .item, .content, .fileURL, .url, .text, .plainText, .utf8PlainText, .rtf, .html, .vCard, .image, .pdf, .movie, .audio]
        .map { .init($0.identifier) } + (NSImage.imageTypes + NSFilePromiseReceiver.readableDraggedTypes).map { .init($0) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(Self.types)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Clicks go to what's drawn over it; a drag finds it all the same.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Copy where the app allows it; some only offer another word for it.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        targeted(true)
        let allowed = sender.draggingSourceOperationMask
        return [.copy, .generic, .link].first { allowed.contains($0) } ?? allowed.intersection(.private)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { targeted(false) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { targeted(false) }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { drop(sender.draggingPasteboard) }
}
