import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A picture being marked up (Toolbox, user's ask, 2026-12-26). Points are the picture's own pixels, y down.
struct Markup {
    enum Tool: String, CaseIterable { case arrow, box, blur, crop }
    enum Mark: Equatable { case arrow(CGPoint, CGPoint), box(CGRect), blur(CGRect), crop(CGRect) }

    let image: CGImage
    var marks: [Mark] = []

    static let red = CGColor(srgbRed: 0.90, green: 0.22, blue: 0.21, alpha: 1)
    var full: CGRect { CGRect(x: 0, y: 0, width: image.width, height: image.height) }
    /// What's left after the last crop.
    var bounds: CGRect { marks.reversed().lazy.compactMap { if case .crop(let area) = $0 { area } else { nil } }.first ?? full }
    /// A line as thick on a small picture as on a big one.
    var line: CGFloat { max(3, CGFloat(max(image.width, image.height)) / 320) }

    /// What a drag makes; nil when it's too short to be meant.
    func mark(_ tool: Tool, from: CGPoint, to: CGPoint) -> Mark? {
        func inside(_ point: CGPoint) -> CGPoint { CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY)) }
        let (from, to) = (inside(from), inside(to))
        if tool == .arrow { return hypot(to.x - from.x, to.y - from.y) > line * 4 ? .arrow(from, to) : nil }
        let area = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y)).integral.intersection(bounds)
        guard area.width >= 8, area.height >= 8 else { return nil }
        return tool == .box ? .box(area) : tool == .blur ? .blur(area) : .crop(area)
    }

    /// An arrow's or a box's strokes.
    func strokes(_ mark: Mark) -> CGPath? {
        let path = CGMutablePath()
        switch mark {
        case .arrow(let from, let to):
            let turn = atan2(to.y - from.y, to.x - from.x), head = min(line * 7, hypot(to.x - from.x, to.y - from.y) / 2)
            path.move(to: from)
            path.addLine(to: to)
            for side in [0.5, -0.5] {
                path.move(to: CGPoint(x: to.x - head * cos(turn + side), y: to.y - head * sin(turn + side)))
                path.addLine(to: to)
            }
        case .box(let area): path.addRect(area)
        case .blur, .crop: return nil
        }
        return path
    }

    /// The picture with its marks, cropped, at full size.
    func picture() -> CGImage? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: full)
        for mark in marks {
            if case .blur(let area) = mark {
                guard blur(area, in: context) else { return nil }  // never a picture with what was to be hidden
            } else if let strokes = strokes(mark) {
                context.saveGState()
                context.translateBy(x: 0, y: full.height)
                context.scaleBy(x: 1, y: -1)
                context.addPath(strokes)
                context.setStrokeColor(Self.red)
                context.setLineWidth(line)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.strokePath()
                context.restoreGState()
            }
        }
        return context.makeImage()?.cropping(to: bounds)
    }

    /// Only a few averaged colours of the area are kept, so what was there can't be worked back out,
    /// as it can from a light blur or small blocks.
    private func blur(_ area: CGRect, in context: CGContext) -> Bool {
        let cell = max(24, min(area.width, area.height) / 2), width = Int(area.width), height = Int(area.height)
        let across = max(1, Int((area.width / cell).rounded())), down = max(1, Int((area.height / cell).rounded()))
        func canvas(_ width: Int, _ height: Int) -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
        guard let part = context.makeImage()?.cropping(to: area), let whole = canvas(width, height), let small = canvas(across, down) else { return false }
        whole.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let from = whole.data?.assumingMemoryBound(to: UInt8.self), let to = small.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        // By hand: macOS's own shrinking skips pixels, and what it kept showed the pattern under it.
        for row in 0..<down {
            for column in 0..<across {
                let xs = (column * width / across)..<((column + 1) * width / across), ys = (row * height / down)..<((row + 1) * height / down)
                var sum = (0, 0, 0)
                for y in ys { for x in xs { let at = (y * width + x) * 4; sum = (sum.0 + Int(from[at]), sum.1 + Int(from[at + 1]), sum.2 + Int(from[at + 2])) } }
                let count = max(1, xs.count * ys.count), at = (row * across + column) * 4
                (to[at], to[at + 1], to[at + 2]) = (UInt8(sum.0 / count), UInt8(sum.1 / count), UInt8(sum.2 / count))
            }
        }
        guard let few = small.makeImage() else { return false }
        context.saveGState()
        context.setBlendMode(.copy)
        context.interpolationQuality = .high
        context.draw(few, in: CGRect(x: area.minX, y: full.height - area.maxY, width: area.width, height: area.height))
        context.restoreGState()
        return true
    }

    /// Beside the original, which stays as it is.
    static func newFile(beside file: URL) -> URL {
        let folder = file.deletingLastPathComponent(), name = file.deletingPathExtension().lastPathComponent
        for number in 1... {
            let url = folder.appending(path: "\(name) marked\(number == 1 ? "" : " \(number)").png")
            if !FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return file
    }

    static func write(_ image: CGImage, to file: URL, dpi: Double) throws {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        try (data as Data).write(to: file, options: .withoutOverwriting)
    }
}

@MainActor @Observable
final class MarkupModel {
    let file: URL
    private let dpi: Double
    private(set) var markup: Markup
    private(set) var shown: CGImage
    var tool = Markup.Tool.arrow
    /// Closing would lose marks that weren't copied or saved.
    private(set) var unsaved = false
    var asking = false

    init?(file: URL) {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        (self.file, markup, shown, dpi) = (file, Markup(image: image), image, details?[kCGImagePropertyDPIWidth] as? Double ?? 72)
    }

    func add(_ mark: Markup.Mark) { change { $0.append(mark) } }
    func undo() { change { _ = $0.popLast() } }

    private func change(_ edit: (inout [Markup.Mark]) -> Void) {
        var next = markup
        edit(&next.marks)
        guard let picture = next.picture() else { return ToolHooks.say("couldn't draw that") }
        (markup, shown, unsaved, asking) = (next, picture, !next.marks.isEmpty, false)
    }

    func copy() {
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects([NSImage(cgImage: shown, size: CGSize(width: Double(shown.width) * 72 / dpi, height: Double(shown.height) * 72 / dpi))])
        unsaved = false
        ToolHooks.say("copied the picture ✓")
    }

    func save() -> Bool {
        let new = Markup.newFile(beside: file)
        do {
            try Markup.write(shown, to: new, dpi: dpi)
            unsaved = false
            ToolHooks.say("saved \(new.lastPathComponent) ✓")
            return true
        } catch {
            ToolHooks.say("couldn't save it: \(error.localizedDescription)")
            return false
        }
    }
}

/// Mark up's window: the tools over the picture, as big as fits.
struct MarkupView: View {
    @Bindable var model: MarkupModel
    let close: () -> Void
    @State private var drag: (from: CGPoint, to: CGPoint)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Markup.Tool.allCases, id: \.self) { tool in
                    Button { model.tool = tool } label: { Label(tool.rawValue.capitalized, systemImage: Self.symbol(tool)) }
                        .buttonStyle(PaperButtonStyle(selected: model.tool == tool))
                        .accessibilityAddTraits(model.tool == tool ? .isSelected : [])
                }
                Spacer()
                if model.asking {
                    AskDelete(question: "Lose your marks?", yes: close, no: { model.asking = false }).frame(width: 230)
                } else {
                    Button { model.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .keyboardShortcut("z").disabled(model.markup.marks.isEmpty)
                    Button("Copy") { model.copy() }.keyboardShortcut("c")
                    Button("Save") { if model.save() { close() } }.keyboardShortcut("s")
                }
            }
            .buttonStyle(PaperButtonStyle())
            .padding(.horizontal, 12).frame(height: 48)
            .background(NotchController.Model.Tab.toolbox.note)
            GeometryReader { geometry in picture(in: geometry.size) }
                .padding(16)
                .background { PaperSheet() }
        }
        .foregroundStyle(Paper.ink)
        .environment(\.colorScheme, .light)
        .background { Button("", action: tryClose).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    private func tryClose() { if model.unsaved { model.asking = true } else { close() } }

    static func symbol(_ tool: Markup.Tool) -> String {
        switch tool {
        case .arrow: "arrow.up.right"
        case .box: "rectangle"
        case .blur: "eye.slash"
        case .crop: "crop"
        }
    }

    private func picture(in room: CGSize) -> some View {
        let bounds = model.markup.bounds, scale = min(room.width / bounds.width, room.height / bounds.height, 1.5)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        func pixel(_ point: CGPoint) -> CGPoint { CGPoint(x: bounds.minX + point.x / scale, y: bounds.minY + point.y / scale) }
        return Image(decorative: model.shown, scale: 1).resizable().interpolation(.high)
            .overlay {
                Canvas { context, _ in
                    guard let drag, let mark = model.markup.mark(model.tool, from: drag.from, to: drag.to) else { return }
                    let place = CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY).concatenating(CGAffineTransform(scaleX: scale, y: scale))
                    switch mark {
                    case .arrow, .box:
                        guard let strokes = model.markup.strokes(mark) else { return }
                        context.stroke(Path(strokes).applying(place), with: .color(Color(cgColor: Markup.red)),
                                       style: StrokeStyle(lineWidth: model.markup.line * scale, lineCap: .round, lineJoin: .round))
                    case .blur(let area):
                        context.fill(Path(area.applying(place)), with: .color(.black.opacity(0.45)))
                    case .crop(let area):
                        var outside = Path(CGRect(origin: .zero, size: size))
                        outside.addRect(area.applying(place))
                        context.fill(outside, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { drag = (pixel($0.startLocation), pixel($0.location)) }
                .onEnded { end in
                    drag = nil
                    if let mark = model.markup.mark(model.tool, from: pixel(end.startLocation), to: pixel(end.location)) { model.add(mark) }
                })
            .frame(width: size.width, height: size.height)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            .frame(width: room.width, height: room.height)
            .accessibilityLabel("Your screenshot. Drag on it to draw.")
    }
}

/// One window of its own, not a card: arrows and blurs need the picture big.
@MainActor
final class MarkupWindow: NSObject, NSWindowDelegate {
    static let shared = MarkupWindow()
    private var window: NSWindow?
    private var model: MarkupModel?

    func open(_ file: URL) {
        if let model, model.unsaved {  // still working on one
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        guard let model = MarkupModel(file: file) else { return ToolHooks.say("couldn't open \(file.lastPathComponent)") }
        self.model = model
        let room = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let window = self.window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Mark up"
        window.isReleasedWhenClosed = false
        window.sharingType = .none
        window.contentMinSize = CGSize(width: 680, height: 380)
        window.delegate = self
        window.contentView = NSHostingView(rootView: MarkupView(model: model) { [weak self] in self?.close() })
        let picture = CGSize(width: model.shown.width, height: model.shown.height), scale = min(room.width * 0.75 / picture.width, room.height * 0.75 / picture.height, 1)
        window.setContentSize(CGSize(width: max(680, picture.width * scale + 36), height: max(380, picture.height * scale + 84)))
        window.setFrameOrigin(CGPoint(x: room.midX - window.frame.width / 2, y: room.midY - window.frame.height / 2))
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func close() {
        window?.orderOut(nil)
        window?.contentView = nil
        model = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if model?.unsaved == true { model?.asking = true } else { close() }
        return false
    }
}
