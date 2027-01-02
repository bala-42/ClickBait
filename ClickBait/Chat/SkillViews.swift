import ClickBaitCore
import SwiftUI

/// Lookup's "/" skills by the field: every one that fits what's typed after the "/", and the one that's on
/// for the whole chat with its ✕. Blue on the chat's dark panel, ink on Lookup's blue card.
struct SkillPills: View {
    let chat: ChatModel
    let picked: Int
    let ink: Color
    let onInk: Color
    /// On Lookup's card, which has `createaskill` and the arrows' note in its corners.
    var onCard = false
    let pick: (ChatSkill) -> Void
    @State private var deleting: ChatSkill?

    var body: some View {
        let found = ChatSkill.matching(chat.draft, among: chat.skills.all)
        if chat.draft.hasPrefix("/"), !found.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    // Two whole rows, more by scrolling: a row that went sideways cut one in half (user's report, 2027-01-02).
                    ScrollViewReader { scroll in
                        ScrollView { PillRows { ForEach(found.filter { $0 != .creating }) { pill($0, found) } } }
                            .frame(maxHeight: 64).fixedSize(horizontal: false, vertical: true)
                            .onChange(of: picked) { if found.indices.contains(picked) { scroll.scrollTo(found[picked].name) } }
                    }
                    // Never scrolled out of sight.
                    if !onCard, found.contains(.creating) { pill(.creating, found).fixedSize() }
                }
                HStack(alignment: .top, spacing: 12) {
                    if found.indices.contains(picked) { line(found[picked]) }
                    Spacer(minLength: 0)
                    if !onCard { SkillKeys(several: found.count > 1, ink: ink) }
                }
            }
            .onChange(of: picked) { deleting = nil }
            .onChange(of: chat.draft) { deleting = nil }
        } else if chat.making != nil {
            on("making a skill") { chat.stopMaking() }.help("Your next message is about the skill. Click to stop").accessibilityLabel("Stop making a skill")
        } else if let skill = chat.skill {
            on(skill.name) { chat.skill = nil }
            .help("On for this chat: \(skill.hint). Click to turn it off")
            .accessibilityLabel("Turn off \(skill.name)")
        }
    }

    private func on(_ title: String, off: @escaping () -> Void) -> some View {
        Button(action: off) {
            HStack(spacing: 8) {
                Text(title)
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
            }
            .modifier(SkillPill(on: true, ink: ink, onInk: onInk))
        }
        .buttonStyle(.plain)
    }

    /// What the picked one does, all of it (user's report, 2027-01-02: cut off); the user's own can go from here.
    @ViewBuilder private func line(_ skill: ChatSkill) -> some View {
        HStack(alignment: .top, spacing: 4) {
            if deleting == skill {
                AskDelete(question: "Delete /\(skill.name)?") { chat.skills.delete(skill) } no: { deleting = nil }.fixedSize()
            } else {
                // One of their own can say a lot: a few lines, the rest by scrolling.
                ScrollView {
                    Text(skill.hint + (!skill.lasts ? "" : skill.hint.hasSuffix(".") ? " For the whole chat." : ", for the whole chat")).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: onCard ? 96 : 64).fixedSize(horizontal: false, vertical: true)
                .id(skill.name)
                if chat.skills.made.contains(skill), skill != .creating { RowMark(symbol: "xmark", label: "Delete /\(skill.name)", height: 20) { deleting = skill } }
            }
        }
        .foregroundStyle(ink)
        .frame(minHeight: 20, alignment: .top)
    }

    private func pill(_ skill: ChatSkill, _ found: [ChatSkill]) -> some View {
        let on = found.firstIndex(of: skill) == picked
        return SkillChoice(skill: skill, on: on, ink: ink, onInk: onInk) { pick(skill) }.id(skill.name)
    }
}

/// One skill in the "/" list.
struct SkillChoice: View {
    let skill: ChatSkill
    let on: Bool
    let ink: Color
    let onInk: Color
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 4) {
                if skill == .creating { Image(systemName: "plus").font(.system(size: 11, weight: .bold)) }
                Text(skill.name)
            }
            .modifier(SkillPill(on: on, ink: ink, onInk: onInk))
        }
        .buttonStyle(.plain)
        .help(skill.hint)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// User's ask, 2027-01-02: nothing said the arrows choose.
struct SkillKeys: View {
    let several: Bool
    let ink: Color

    var body: some View {
        HStack(spacing: 4) {
            if several {
                Image(systemName: "arrow.left")
                Image(systemName: "arrow.right")
                Text("to choose,")
            }
            Text("return to pick")
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(ink.opacity(0.75)).fixedSize().frame(height: 18)
        .accessibilityElement(children: .ignore).accessibilityLabel("Left and right arrows choose, Return picks")
    }
}

/// Pills side by side, on to the next row when one is full.
private struct PillRows: Layout {
    private func places(_ width: CGFloat, _ pills: Subviews) -> (points: [CGPoint], size: CGSize) {
        var (x, y, row, wide, points) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero, [CGPoint]())
        for pill in pills {
            let size = pill.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, row) = (0, y + row + 8, 0) }
            points.append(CGPoint(x: x, y: y))
            (x, row, wide) = (x + size.width + 8, max(row, size.height), max(wide, x + size.width))
        }
        return (points, CGSize(width: wide, height: y + row))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = places(proposal.width ?? .infinity, subviews).size
        return CGSize(width: proposal.width.map { $0.isFinite ? $0 : size.width } ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (pill, point) in zip(subviews, places(bounds.width, subviews).points) {
            pill.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}

private struct SkillPill: ViewModifier {
    let on: Bool
    let ink: Color
    let onInk: Color

    func body(content: Content) -> some View {
        content.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 12).frame(height: 28)
            .foregroundStyle(on ? onInk : ink)
            .background(on ? ink : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(ink.opacity(0.7), lineWidth: 1))
            .clipShape(Capsule())  // the line left a tick past each end
            .contentShape(Capsule())
    }
}

/// Answers to tap under a question, on one row when they fit; "skip" and "just write it" are fainter.
struct AnswerPills: View {
    let options: [String]
    let choose: (String) -> Void

    var body: some View {
        let blue = NotchController.Model.Tab.ask.note, asides = [ChatModel.skip, ChatModel.writeIt]
        let answers = options.filter { !asides.contains($0) }, others = options.filter(asides.contains)
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { pills(answers, blue) }
                VStack(alignment: .leading, spacing: 8) { pills(answers, blue) }
            }
            if !others.isEmpty { HStack(spacing: 8) { pills(others, blue).opacity(0.7) } }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pills(_ options: [String], _ blue: Color) -> some View {
        ForEach(options, id: \.self) { option in
            Button { choose(option) } label: { Text(option).lineLimit(1).modifier(SkillPill(on: false, ink: blue, onInk: blue)) }
        }
    }
}

/// A new skill, as Deckhand wrote it up, with a real answer it gave: edit it, have it changed, try it, keep it or
/// let it go. Kept, it only says so.
struct SkillCard: View {
    let chat: ChatModel
    let message: ChatModel.Message
    let skill: ChatSkill
    @State private var editing = false
    @State private var name = ""
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        let blue = NotchController.Model.Tab.ask.note, dark = Color(hex: 0x141518), shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let kept = chat.skills.made.contains(skill)
        VStack(alignment: .leading, spacing: 12) {
            if editing {
                HStack(spacing: 0) {
                    Text("/")
                    TextField("name", text: $name).textFieldStyle(.plain).accessibilityLabel("The skill's name")
                }
                .font(.system(size: 17, weight: .bold)).foregroundStyle(blue)
                TextField("What it should do", text: $words, axis: .vertical).textFieldStyle(.plain).font(.system(size: 14)).lineLimit(2...10)
                    .focused($typing).accessibilityLabel("What it tells Deckhand")
                    .padding(8).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button { editing = false } label: { Text("cancel").modifier(SkillPill(on: false, ink: blue, onInk: dark)) }
                    Button { editing = false; chat.edit(message, name: name, instruction: words) } label: { Text("done").modifier(SkillPill(on: true, ink: blue, onInk: dark)) }
                        .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .buttonStyle(.plain)
            } else {
                Text("/\(skill.name)").font(.system(size: 17, weight: .bold)).foregroundStyle(blue)
                Text(skill.instruction).font(.system(size: 14)).textSelection(.enabled)
                if let sample = message.sample { example(sample, blue) }
            }
            if editing {} else if kept {
                Label("kept. type /\(skill.name) any time", systemImage: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(blue)
            } else {
                HStack(spacing: 8) {
                    Button { (name, words, editing) = (skill.name, skill.instruction, true); typing = true } label: { Text("edit").modifier(SkillPill(on: false, ink: blue, onInk: dark)) }
                        .help("Change the name or the words yourself")
                    Button { chat.askForChange(message) } label: { Text("change it").modifier(SkillPill(on: false, ink: blue, onInk: dark)) }
                        .help("Say what should be different, and Deckhand writes it again")
                        .disabled(chat.isBusy)
                }
                .buttonStyle(.plain)
                HStack(spacing: 8) {
                    ForEach([false, true], id: \.self) { lasts in
                        Button { change(lasts) } label: {
                            Text(lasts ? "whole chat" : "one answer").modifier(SkillPill(on: skill.lasts == lasts, ink: blue, onInk: dark))
                        }
                        .help(lasts ? "Stays on until you turn it off" : "Changes one answer at a time")
                        .accessibilityAddTraits(skill.lasts == lasts ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                    RowMark(symbol: "xmark", label: "Don't keep it", height: 28) { chat.drop(message) }
                    Button { chat.tryOut(skill) } label: { Text("try it").modifier(SkillPill(on: false, ink: blue, onInk: dark)) }
                        .help("Use it now, before you decide")
                    Button { chat.skills.keep(skill) } label: {
                        Text(chat.skills.made.contains { $0.name == skill.name } ? "replace" : "keep").modifier(SkillPill(on: true, ink: blue, onInk: dark))
                    }
                    .help("Keeps it on this Mac, in the / list")
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Paper.ink)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 450)
        .background { CuttingMat(tone: blue).clipShape(shape) }
        .overlay(shape.strokeBorder(blue.opacity(0.6), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A message, and what the model really said to it with the skill on.
    private func example(_ sample: String, _ blue: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("for example").font(.system(size: 12, weight: .semibold)).foregroundStyle(blue)
            Text("“\(sample)”").font(.system(size: 13)).italic().foregroundStyle(Paper.ink.opacity(0.75))
            if let answer = message.example {
                AnswerBody(message: .init(role: .assistant, text: answer), size: 13)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("trying it out…").font(.system(size: 13))
                }
            }
        }
        .textSelection(.enabled)
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Capsule().fill(blue.opacity(0.6)).frame(width: 2) }
    }

    private func change(_ lasts: Bool) {
        guard let place = chat.messages.firstIndex(where: { $0.id == message.id }) else { return }
        chat.messages[place].skill?.lasts = lasts
        if chat.skills.trying?.name == skill.name { chat.skills.trying?.lasts = lasts }
    }
}
