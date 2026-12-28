import SwiftUI

extension EnvironmentValues {
    /// What's written on an open dropdown and its button, which are black: the open card's colour (`cardMenus`).
    @Entry var menuTint: Color = .white
}

/// A dropdown that belongs to its card, in place of macOS's grey menu (user's ask, 2026-12-27): its button is
/// the card's pill, and its list opens inside the card, black with the card's colour on it.
struct CardMenu<Face: View>: View {
    struct Item {
        let title: String
        var chosen = false
        /// A line above it.
        var apart = false
        let action: () -> Void
    }

    /// What it's for, said by VoiceOver.
    let name: String
    let items: [Item]
    /// Its button is the pill; else just the label.
    var pill = true
    @ViewBuilder let face: () -> Face
    @State private var open = false
    @Environment(\.menuTint) private var tint

    var body: some View {
        Button { open.toggle() } label: {
            if pill {
                HStack(spacing: 8) {
                    face().lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isOpen ? tint : Paper.ink)
                .padding(.horizontal, 12).frame(height: 28)
                .background(isOpen ? CardMenuList.ink : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(isOpen ? .clear : Paper.ink.opacity(0.35), lineWidth: 1))
                .contentShape(Capsule())
            } else {
                face()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(items.first { $0.chosen }?.title ?? "")
        .accessibilityHint(isOpen ? "Closes the list" : "Opens a list")
        .anchorPreference(key: OpenCardMenu.self, value: .bounds) { place in
            isOpen ? OpenCardMenu.Shown(place: place, list: CardMenuList(name: name, rows: items.map { item in
                .init(title: item.title, chosen: item.chosen, apart: item.apart) { open = false; item.action() }
            }), close: { open = false }) : nil
        }
    }

    private var isOpen: Bool {
        #if DEBUG
        if CardMenuList.pictured == name { return true }
        #endif
        return open
    }
}

/// The open dropdown, handed up to the card, which draws it over everything in it.
struct OpenCardMenu: PreferenceKey {
    struct Shown {
        let place: Anchor<CGRect>
        let list: CardMenuList
        let close: () -> Void
    }
    static var defaultValue: Shown? { nil }
    static func reduce(value: inout Shown?, nextValue: () -> Shown?) { value = value ?? nextValue() }
}

struct CardMenuList: View {
    struct Row { let title: String, chosen: Bool, apart: Bool, action: () -> Void }
    let name: String
    let rows: [Row]
    @State private var hovered: Int?
    @Environment(\.menuTint) private var tint

    static let ink = Color(hex: 0x141518)
    /// `edge` and a row's own 8 make 12, the button's: its words sit right under the button's.
    static let row: CGFloat = 28, line: CGFloat = 9, edge: CGFloat = 4, gap: CGFloat = 4
    static let widths: ClosedRange<CGFloat> = 130...280
    /// Closes the one that's open, for Esc.
    @MainActor static var close: (() -> Void)?
    @MainActor private static var closed = ContinuousClock.now - .seconds(1)
    /// Esc was for the list, not the card. The same press can come twice (the key tap, then the notch's own monitor).
    @MainActor static func tookEscape() -> Bool {
        if let close {
            close()
            self.close = nil
            closed = .now
            return true
        }
        return ContinuousClock.now - closed < .milliseconds(200)
    }
    #if DEBUG
    /// The one drawn open in a test's picture.
    @MainActor static var pictured: String?
    #endif

    var height: CGFloat { CGFloat(rows.count) * Self.row + CGFloat(rows.filter(\.apart).count) * Self.line + 2 * Self.edge }

    /// As wide as its longest row, within bounds.
    var width: CGFloat {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let longest = rows.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return min(max(longest.rounded(.up) + 56, Self.widths.lowerBound), Self.widths.upperBound)
    }

    /// Under its button, or over it when there's more room there; always inside `card`, scrolling if it must.
    static func frame(button: CGRect, size: CGSize, in card: CGRect) -> CGRect {
        let below = card.maxY - button.maxY - gap, above = button.minY - card.minY - gap
        let down = size.height <= below || below >= above
        let height = min(size.height, max(down ? below : above, row + 2 * edge))
        let x = min(max(button.minX, card.minX), max(card.maxX - size.width, card.minX))
        return CGRect(x: x, y: down ? button.maxY + gap : button.minY - gap - height, width: size.width, height: height)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if row.apart { Rectangle().fill(tint.opacity(0.25)).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 8) }
                    Button(action: row.action) {
                        HStack(spacing: 8) {
                            Text(row.title).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 0)
                            if row.chosen { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).frame(width: 16, alignment: .trailing) }
                        }
                        .font(.system(size: 13, weight: row.chosen ? .semibold : .medium))
                        .foregroundStyle(hovered == index ? Self.ink : tint)
                        .padding(.horizontal, 8).frame(height: Self.row)
                        .background(hovered == index ? tint : .clear, in: RoundedRectangle(cornerRadius: Paper.corner - Self.edge, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? index : hovered == index ? nil : hovered }
                    .help(row.title)
                    .accessibilityAddTraits(row.chosen ? .isSelected : [])
                }
            }
            .padding(Self.edge)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Self.ink, in: RoundedRectangle(cornerRadius: Paper.corner, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Paper.corner, style: .continuous))
        // Its edge shows on the agents' charcoal too.
        .overlay(RoundedRectangle(cornerRadius: Paper.corner, style: .continuous).strokeBorder(tint.opacity(0.25), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

extension View {
    /// Draws the dropdown open anywhere in this card (its top `top` down): a click beside it closes it.
    func cardMenus(tint: Color, top: CGFloat) -> some View {
        overlayPreferenceValue(OpenCardMenu.self) { shown in
            GeometryReader { proxy in
                if let shown {
                    let card = CGRect(x: (proxy.size.width - DeckLayout.card.width) / 2, y: top, width: DeckLayout.card.width, height: DeckLayout.card.height)
                    let button = proxy[shown.place], frame = CardMenuList.frame(button: button, size: CGSize(width: max(shown.list.width, min(button.width, CardMenuList.widths.upperBound)), height: shown.list.height), in: card.insetBy(dx: 10, dy: 10))
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle()).onTapGesture(perform: shown.close).accessibilityHidden(true)
                        shown.list.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
                    }
                    .transition(.opacity)
                    .onAppear { CardMenuList.close = shown.close }
                    .onDisappear { CardMenuList.close = nil }
                }
            }
            .animation(.easeOut(duration: 0.12), value: shown != nil)
        }
        .environment(\.menuTint, tint)
    }
}
