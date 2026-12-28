import ClickBaitCore
import SwiftUI

/// Units in the middle card: the machine, what's typed and its answer, and six more ways to say it.
struct UnitsPage: View {
    @Bindable var units = UnitsModel.shared
    @FocusState private var typing: Bool

    private var money: Bool { units.kind == .currency }

    var body: some View {
        HStack(spacing: 12) {
            machine
            VStack(spacing: 8) {
                VStack(spacing: 8) { question; reply }
                    .overlay { swap }
                if money, units.rates == nil {
                    noRates
                } else {
                    more
                    foot.frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .foregroundStyle(Paper.ink)
        .onAppear {
            units.refresh()
            LookupField.takeNotchKeyboard()
            Task {
                try? await Task.sleep(for: .milliseconds(300))  // once the card has grown
                typing = true
            }
        }
    }

    private var machine: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            UnitsMachine(kind: units.kind, answer: units.answer.map { "\(UnitMath.words($0, units.to)) \(units.to.symbol)" } ?? "–") { units.choose($0) }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                CardMenu(name: "What to convert", items: UnitKind.allCases.map { kind in .init(title: kind.rawValue.capitalized, chosen: kind == units.kind) { units.choose(kind) } }) {
                    Text(units.kind.rawValue.capitalized)
                }
                .fixedSize()
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
                    Text("choose another.").font(.system(size: 12))
                }
                .foregroundStyle(Paper.soft).fixedSize()
            }
        }
        .padding(12)
        .frame(width: 262)
        .paperPanel(Color(hex: 0xFDE4DF), corner: 18)
    }

    private var question: some View {
        HStack(spacing: 8) {
            TextField("", text: $units.text, prompt: Text("5 ft to cm").foregroundStyle(NotchPalette.tertiary))
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .semibold))
                .focused($typing)
                .onSubmit { copy() }
                .accessibilityLabel("What to convert")
            menu("From", units.from) { units.chooseFrom($0) }
        }
        .padding(.leading, 12).padding(.trailing, 12)
        .frame(height: 54)
        .paperPanel(Color.white.opacity(0.72), corner: 14)
    }

    private var reply: some View {
        HStack(spacing: 8) {
            Button { copy() } label: {
                Text(units.answer.map { UnitMath.words($0, units.to) } ?? "–")
                    .font(.system(size: 26, weight: .bold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(units.answer == nil)
            .help("Click to copy")
            .accessibilityLabel(units.answer.map { "\(UnitMath.words($0, units.to)) \(units.to.name)" } ?? "No answer")
            .accessibilityHint("Copies it")
            menu("To", units.to) { units.chooseTo($0) }
        }
        .padding(.leading, 12).padding(.trailing, 12)
        .frame(height: 54)
        .paperPanel(Color(hex: 0xFDE4DF), corner: 14)
    }

    private var swap: some View {
        Button { units.swap() } label: {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(hex: 0xFDE4DF))
                .frame(width: 28, height: 28)
                .background(Paper.ink, in: Circle())
        }
        .buttonStyle(PlayerPressStyle())
        .help("Swap them")
        .accessibilityLabel("Swap the units")
    }

    private func menu(_ name: String, _ chosen: MeasureUnit, _ choose: @escaping (MeasureUnit) -> Void) -> some View {
        CardMenu(name: name, items: MeasureUnit.all(units.kind).map { unit in .init(title: "\(unit.name) (\(unit.symbol))", chosen: unit == chosen) { choose(unit) } }) {
            Text(chosen.symbol)
        }
        .fixedSize()
    }

    /// Six more, two rows of three; as many places kept when there are fewer, so nothing jumps.
    private var more: some View {
        let also = units.also
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("also equals").font(.system(size: 12, weight: .medium)).foregroundStyle(Paper.soft)
                    .opacity(also.isEmpty ? 0 : 1)
                Spacer(minLength: 0)
                if money, let internet = units.internet { live(internet) }
            }
            .frame(height: 24)  // the same for every kind, so the tiles don't move
            Grid(horizontalSpacing: 8, verticalSpacing: 4) {
                ForEach([0, 3], id: \.self) { row in
                    GridRow {
                        ForEach(row..<row + 3, id: \.self) { index in
                            if index < also.count { tile(also[index].unit, also[index].value) } else { Color.clear.frame(height: 40) }
                        }
                    }
                }
            }
        }
    }

    /// Internet Mode, on for the day's rates (user's ask, 2026-12-28).
    private func live(_ internet: InternetMode) -> some View {
        Button { internet.toggle(); typing = true } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe").font(.system(size: 12, weight: .medium)).offset(y: -0.5)  // it lands a pixel low
                Text("live rates").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(internet.isOn ? Color(hex: 0xFDE4DF) : Paper.ink)
            .padding(.horizontal, 8).frame(height: 24)
            .background { if internet.isOn { Capsule().fill(Paper.ink) } else { Capsule().strokeBorder(Paper.ink.opacity(0.4), lineWidth: 1) } }
            .contentShape(Capsule())
        }
        .buttonStyle(PlayerPressStyle())
        .help(internet.isOn ? "Turn Internet Mode off: the saved rates stay" : "Turn on Internet Mode for the day's rates")
        .accessibilityLabel("Live rates")
        .accessibilityValue(internet.isOn ? "On" : "Off")
        .accessibilityHint("Turns Internet Mode on or off")
    }

    private func tile(_ unit: MeasureUnit, _ value: Double) -> some View {
        Button { units.copy(value, unit) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(UnitMath.words(value, unit)).font(.system(size: 14, weight: .bold)).monospacedDigit().minimumScaleFactor(0.6)
                Text(unit.symbol).font(.system(size: 12)).foregroundStyle(Paper.soft)
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40, alignment: .leading)
            .paperPanel(Color.white.opacity(0.45), corner: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .help("\(unit.name): click to copy")
        .accessibilityLabel("\(UnitMath.words(value, unit)) \(unit.name)")
        .accessibilityHint("Copies it")
    }

    /// Money before its first rates.
    private var noRates: some View {
        VStack(spacing: 4) {
            Text(units.fetching ? "Getting the latest rates…" : units.failed ? "Couldn't get the rates" : "Money needs its rates first").font(.system(size: 15, weight: .bold))
            Text("They're saved on this Mac, so they work offline after that.")
                .font(.system(size: 13)).foregroundStyle(Paper.soft).multilineTextAlignment(.center)
            if !units.fetching { getRates.padding(.top, 4) }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .paperPanel(Color.white.opacity(0.45), corner: 14)
    }

    /// Internet Mode is only turned on here by this button or `live`'s.
    @ViewBuilder private var getRates: some View {
        if let internet = units.internet, !internet.isOn {
            Button("Turn on Internet Mode") { if !internet.isOn { internet.toggle() } }.buttonStyle(PaperButtonStyle(compact: true))
        } else if units.failed {
            Button("Try again") { units.refresh() }.buttonStyle(PaperButtonStyle(compact: true))
        }
    }

    private var foot: some View {
        HStack(spacing: 8) {
            if money {
                let old = units.rates?.isOld() ?? true
                Label(rateWords, systemImage: old && !units.fetching ? "exclamationmark.triangle.fill" : "clock")
                    .fontWeight(old ? .bold : .regular)
                    .foregroundStyle(old ? Paper.ink : Paper.soft)
                Spacer(minLength: 0)
                if units.failed, units.internet?.isOn == true { getRates } else { copyHint }
            } else {
                copyHint
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .frame(height: 24)
    }

    private var copyHint: some View { Text("click on the number to copy.").foregroundStyle(Paper.soft) }

    private var rateWords: String {
        if units.fetching { return "getting the latest rates…" }
        guard let day = units.rates?.day else { return "" }
        let date = day.formatted(.dateTime.day().month(.abbreviated).locale(.current))
        return units.failed ? "rates from \(date), no newer ones" : "rates from \(date)"
    }

    private func copy() {
        if let answer = units.answer { units.copy(answer, units.to) }
        typing = true
    }
}
