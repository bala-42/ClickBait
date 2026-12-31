import Foundation
import Testing
@testable import ClickBaitCore

struct NotePadTests {
    @Test("Past the newest page is a new one, back are the older ones, and an empty one is gone once left")
    func turning() {
        var pad = NotePad(["Milk", "  ", "Eggs"])
        #expect(pad.pages.map(\.text) == ["Milk", "Eggs"] && pad.text == "Milk")
        #expect(!pad.turn(-1) && pad.text == "Milk")
        #expect(pad.turn(1) && pad.text == "Eggs")
        #expect(pad.turn(1) && pad.text == "" && pad.pages.count == 3)
        #expect(!pad.turn(1) && pad.pages.count == 3, "one empty page is enough")
        #expect(pad.turn(-1) && pad.text == "Eggs" && pad.pages.count == 2)
        // An emptied page in the middle goes too, on to the one it was turned to.
        pad.turn(1); pad.text = "Bread"; pad.turn(-1); pad.text = ""
        #expect(pad.turn(1) && pad.text == "Bread" && pad.pages.map(\.text) == ["Milk", "Bread"])
        pad.turn(-1); pad.text = ""
        #expect(!pad.turn(-1) && pad.pages.count == 2, "the oldest has nothing before it")
    }

    @Test("A page thrown away comes back, and there is always a page")
    func binning() throws {
        var pad = NotePad(["Milk", "Eggs"])
        pad.turn(1); pad.discard()
        #expect(pad.text == "Milk" && pad.bin.map(\.text) == ["Eggs"])
        pad.discard()
        #expect(pad.pages.count == 1 && pad.text == "")
        pad.discard()
        #expect(pad.bin.count == 2, "an empty one isn't kept")
        pad.bringBack()
        #expect(pad.pages.map(\.text) == ["Milk"])
        pad.bringBack()
        #expect(pad.text == "Eggs" && pad.pages.count == 2 && pad.bin.isEmpty)
        pad.add(); pad.add()
        #expect(pad.pages.count == 3 && pad.at == 2)
        #expect(try JSONDecoder().decode(NotePad.self, from: JSONEncoder().encode(pad)) == pad)
        // The first of three thrown away: the one after it is on top.
        var three = NotePad(["a", "b", "c"]); three.discard()
        #expect(three.text == "b")
    }

    private let locale = Locale(identifier: "en_US")
    private func answers(_ lines: String..., rates: ExchangeRates? = nil) -> [Int: String] {
        PadPage.answers(lines.joined(separator: "\n"), rates: rates, locale: locale)
    }

    @Test("The first line's word says what a page is, and an ordinary note stays one")
    func kinds() {
        #expect(PadPage.kind(of: "math\n1") == .math && PadPage.kind(of: "Sum: groceries") == .sum && PadPage.kind(of: "list") == .list)
        #expect(PadPage.kind(of: "math homework is due") == nil && PadPage.kind(of: "listen") == nil && PadPage.kind(of: "\nmath") == nil)
        #expect(PadPage.timer("timer 10 min") == .countdown(600) && PadPage.timer("Timer: tea 4") == .countdown(240) && PadPage.timer("timer 2h") == .countdown(7200))
        #expect(PadPage.timer("timer pomodoro") == .pomodoro && PadPage.timer("timer") == .stopwatch && PadPage.timer("timer broke 3 min") == nil && PadPage.timer("timers") == nil)
        #expect(answers("Milk", "2 + 2 =").isEmpty)
    }

    @Test("Sums among words, percentages, names that change, ans and total")
    func maths() {
        #expect(answers("math", "12 * 4 =", "2 + 2", "// 3 + 3 =", "", "100 + 15% =", "50% of 200 =", "1,200 / 5 =", "2 ** 3 =", "sqrt(16) + √9 =")
            == [1: "= 48", 5: "= 115", 6: "= 100", 7: "= 240", 8: "= 8", 9: "= 7"])
        #expect(answers("math", "Guests : 9", "guests * 2 =", "table for guests + 1 =", "rent : 900 x 2", "rent / 2 =") == [2: "= 18", 3: "= 10", 4: "= 1,800", 5: "= 900"])
        #expect(answers("math", "10 * 2 =", "ans + 5 =", "total =", "1 + 1 =", "total =") == [1: "= 20", 2: "= 25", 3: "= 45", 4: "= 2", 5: "= 2"])
        #expect(answers("math", "2 * 3 =", "10 cm to in", "total =")[3] == "= 6", "inches aren't added to it")
        #expect(answers("math", "3 apples 4 pears =", "1 / 0 =", "hello =", "ans =", "lunch at 12:30").isEmpty)
        #expect(answers("math", "follow-up 3 + 1 =", "$20 tip + $5 =", "10 / 3 =") == [1: "= 4", 2: "= 25", 3: "= 3.3333"])
    }

    @Test("Conversions by what the units are called; money only with the saved rates")
    func conversions() throws {
        #expect(answers("math", "10 cm to in", "10\" to cm =", "5 km in miles", "20 c to f") == [1: "= 3.93701 in", 2: "= 25.4 cm", 3: "= 3.10686 mi", 4: "= 68 °F"])
        #expect(answers("math", "$10 to JPY").isEmpty)
        let row = #"{"date":"2026-12-28","base":"EUR","quote":"%@","rate":%@}"#
        let json = "[" + [("USD", "1.25"), ("JPY", "200")].map { String(format: row, $0.0, $0.1) }.joined(separator: ",") + "]"
        let rates = try #require(ExchangeRates(answer: Data(json.utf8)))
        #expect(answers("math", "$10 to JPY", "10 usd to eur", "ans * 2 =", rates: rates) == [1: "= 1,600.00 JPY", 2: "= 8.00 EUR", 3: "= 16"])
    }

    @Test("sum, avg and count take in the page")
    func totals() {
        #expect(answers("sum", "Milk $3.50", "Eggs 4", "2 * 3 =", "// not 100") == [0: "= 13.5", 3: "= 6"])
        #expect(answers("avg", "10", "20")[0] == "= 15" && answers("sum", "nothing") == [:])
        #expect(answers("count", "Two words", "// left out", "One")[0] == "2 lines · 3 words · 12 characters")
        #expect(PadPage.written("math\n12 * 4 =\n10 cm to mm", locale: locale) == "math\n12 * 4 = 48\n10 cm to mm = 100 mm")
    }

    @Test("A list page starts with a box") func lists() {
        #expect(NoteEditing.newline(in: "list: shop", at: 10)?.text == "list: shop\n☐ ")
        #expect(NoteEditing.newline(in: "Shop", at: 4) == nil)
    }

    @Test("Every way to write a timer") func timers() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Singapore"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20, minute: 45)))
        func timer(_ line: String) -> PadPage.Clock? { PadPage.timer(line, now: now, calendar: calendar) }
        #expect(timer("timer 3.5") == .countdown(210) && timer("timer 3:30") == .countdown(210) && timer("timer 90 s") == .countdown(90))
        #expect(timer("timer 21:15") == .countdown(1800) && timer("timer 9PM") == .countdown(900) && timer("timer 9am") == .countdown(12.25 * 3600))
        #expect(timer("timer 5: Do laundry") == .countdown(300) && timer("timer pomo") == .pomodoro && timer("timer 13pm") == nil)
        #expect(timer("timer p") == .pause && timer("timer r") == .restart && timer("timer s") == .stop && timer("timer 0") == .stop)
    }

    @Test("Marks typed become a list, /x ticks, and sums stay sums") func typing() {
        func typed(_ text: String) -> String? { NoteEditing.typed(in: text, at: text.utf16.count)?.text }
        #expect(typed("- ") == "• " && typed("a\n[] ") == "a\n☐ " && typed("• [x] ") == "☑ " && typed("  - ") == "  • ")
        #expect(typed("☐ Milk /x") == "☑ Milk" && typed("☑ Milk/x") == "☐ Milk" && typed("Milk /x") == nil && typed("a - ") == nil)
        #expect(typed("math\n- ") == nil && typed("code\n- ") == nil)
        #expect(NoteEditing.newline(in: "1. a\n2. b", at: 4) == .init(text: "1. a\n2. \n3. b", caret: 8))
        #expect(NoteEditing.newline(in: "math\n1. 5", at: 9) == nil)
        #expect(NoteEditing.newline(in: "list\nMilk\n\n// no", at: 4)?.text == "list\n☐ \n☐ Milk\n\n// no")
    }

    @Test("Its shortcuts change the lines selected and keep them selected") func shortcuts() {
        let two = "a\nb", all = NSRange(location: 0, length: 3)
        let boxes = NoteEditing.cycle(in: two, range: all), bullets = NoteEditing.cycle(in: boxes.text, range: NSRange(location: 0, length: boxes.length))
        #expect(boxes.text == "☐ a\n☐ b" && bullets.text == "• a\n• b")
        #expect(NoteEditing.cycle(in: bullets.text, range: NSRange(location: 0, length: 7)).text == "1. a\n2. b")
        #expect(NoteEditing.check(in: "☐ a", range: NSRange(location: 3, length: 0)).text == "☑ a")
        #expect(NoteEditing.remark(in: two, range: all).text == "// a\n// b" && NoteEditing.remark(in: "// a", range: NSRange()).text == "a")
        #expect(NoteEditing.heading(in: "a", range: NSRange(location: 1, length: 0)) == .init(text: "# a", caret: 3) && NoteEditing.heading(in: "### a", range: NSRange()).text == "a")
        #expect(NoteEditing.wrap("**", in: "so big", range: NSRange(location: 4, length: 0)) == .init(text: "so **big**", caret: 5, length: 3))
        #expect(NoteEditing.wrap("**", in: "so **big**", range: NSRange(location: 5, length: 3)) == .init(text: "so big", caret: 3, length: 3))
        #expect(NoteEditing.wrap("*", in: "**big**", range: NSRange(location: 2, length: 3)).text == "***big***")
        #expect(NoteEditing.move(in: "a\nbb\nc", range: NSRange(location: 5, length: 0), up: true) == .init(text: "a\nc\nbb", caret: 2))
        #expect(NoteEditing.move(in: "a\nb", range: NSRange(location: 2, length: 0), up: false) == nil)
        #expect(NoteEditing.move(in: "a\nb\nc", range: all, up: false) == .init(text: "c\na\nb", caret: 2, length: 3))
    }

    @Test("Pasted plain, but code as it is") func pasting() {
        #expect(NoteEditing.pasted("  • one\n 2) two \n- [link]", on: "Note") == "one\ntwo\n[link]")
        #expect(NoteEditing.pasted("  - 5", on: "math") == "- 5" && NoteEditing.pasted("    x\n- y", on: "code: py") == "    x\n- y")
        #expect(PadPage.paste("paste") == "\n" && PadPage.paste("Paste(, )") == ", " && PadPage.paste("paste it") == nil)
    }

    @Test("Headings, bold and the rest, and never in sums or code") func styles() {
        func looks(_ text: String) -> [PadStyle.Look] { PadStyle.parts(of: text).map(\.look).filter { $0 != .mark } }
        #expect(looks("## Hi\n**b** and *i* ~~s~~ __u__\n// no\n☑ done") == [.heading(2), .bold, .italic, .strike, .underline, .remark, .done])
        #expect(looks("2 * 3 * 4, 2*3*4, #tag snake__case__x ** a **") == [] && looks("math\n2 *3* 4") == [] && looks("code\n# x") == [])
        #expect(PadStyle.parts(of: "a **b**").first?.range == NSRange(location: 2, length: 5))
    }

    @Test("A name begun is finished, from the lines above") func completing() {
        func rest(_ text: String) -> String? { PadPage.completion(in: text, at: text.utf16.count) }
        #expect(rest("math\nnumber of guests : 9\n2 * num") == "ber of guests" && rest("math\nguests : 9\ngu") == nil && rest("guests : 9\ngue") == nil)
        #expect(rest("math\nguests : 9\nmygue") == nil && rest("math\nguests : 9\nguests") == nil)
        #expect(answers("math", "log2(8) =", "ceil(1.2) =", "∛27 =") == [1: "= 3", 2: "= 2", 3: "= 3"])
        #expect(PadPage.language(of: "code: py\nx") == "py" && PadPage.language(of: "code") == nil)
    }

    @Test("Found by its words, brought to the front") func finding() {
        var pad = NotePad(["Milk and eggs", "Call Ana", "Milk"])
        #expect(pad.search("milk").map(\.text) == ["Milk", "Milk and eggs"] && pad.search("eggs MILK").count == 1 && pad.search("").count == 3 && pad.search("x").isEmpty)
        pad.promote()
        #expect(pad.pages.map(\.text) == ["Call Ana", "Milk", "Milk and eggs"] && pad.at == 2)
        pad.add(); pad.open(pad.pages[0].id)
        #expect(pad.text == "Call Ana" && pad.pages.count == 3, "the empty page is gone")
    }

    @Test("A long link keeps its site and its end") func links() throws {
        let text = "see https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL1234567890 ok 👍"
        let found = try #require(ShortLink.cuts(in: text).first)
        var shown = text as NSString
        for cut in found.cuts.reversed() { shown = shown.replacingCharacters(in: cut.range, with: cut.dots ? "…" : "") as NSString }
        #expect(shown == "see youtube.com/…1234567890 ok 👍")
        #expect(found.url.absoluteString.hasSuffix("PL1234567890"))
        #expect(ShortLink.cuts(in: "example.com and mail@example.com").isEmpty)
        #expect(ShortLink.cuts(in: "https://a.io/b").first?.cuts.count == 1)
    }
}
