import AppKit
import ClickBaitCore
import SwiftUI

/// Code, formulas and commands, in VS Code's Dark+ colours everywhere (user's ask, 2026-12-26):
/// a strip with the language and Copy, then the code. Always dark, whatever it sits on.
struct CodeBlock: View {
    let language: String?
    let code: String
    @State private var copied = false
    /// Said by the companion too (set by the app delegate).
    static var onCopy: () -> Void = {}

    var body: some View {
        let done = copied
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language?.lowercased() ?? "code").font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: 0xA6A6A6))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    Self.onCopy()
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                } label: {
                    Label(done ? "Copied" : "Copy", systemImage: done ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: 0xD4D4D4))
                        .padding(.vertical, 5).padding(.leading, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(done ? "Copied" : "Copy code")
            }
            .padding(.horizontal, 12)
            .background(Color(hex: 0x2D2D2D))

            // Long lines wrap: in a sideways scroll view a line wider than the card was shifted
            // left and cut off at both ends. Copy still gives the exact code.
            Text(Self.coloured(code, language: language))
                .font(.custom("Menlo", fixedSize: 12))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(12)
        }
        .background(Color(hex: 0x1E1E1E))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    static func coloured(_ code: String, language: String?) -> AttributedString {
        var text = AttributedString(code)
        text.foregroundColor = Color(hex: 0xD4D4D4)
        for part in CodeColors.parts(of: code, language: language) {
            guard let range = Range(part.range, in: text) else { continue }
            text[range].foregroundColor = Color(hex: hex(part.kind))
        }
        return text
    }

    private static func hex(_ kind: CodeColors.Kind) -> UInt32 {
        switch kind {
        case .comment: 0x6A9955
        case .string: 0xCE9178
        case .number: 0xB5CEA8
        case .keyword: 0x569CD6
        case .control: 0xC586C0
        case .function: 0xDCDCAA
        case .type: 0x4EC9B0
        case .property: 0x9CDCFE
        }
    }
}
