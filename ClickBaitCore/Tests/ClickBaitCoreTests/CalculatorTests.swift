import Foundation
import Testing
@testable import ClickBaitCore

struct CalculatorTests {
    /// Keys as written on them, spaces between.
    private func after(_ keys: String, _ start: Calculator = .init()) throws -> Calculator {
        try keys.split(separator: " ").reduce(into: start) { $0.press(try #require(CalcKey(rawValue: String($1)))) }
    }

    @Test(arguments: [
        ("0 . 1 + 0 . 2", "0.3"), ("2 + 3 × 4", "14"), ("( 2 + 3 ) × 4", "20"), ("9 − 4 − 3", "2"), ("2 0 0 + 1 0 %", "220"), ("1 0 %", "0.1"),
        ("sin 3 0", "0.5"), ("sin 1 8 0 )", "0"), ("cos 9 0", "0"), ("cos 6 0", "0.5"), ("deg sin π", "0"), ("2nd sin 0 . 5", "30"),
        ("2 xʸ 3 xʸ 2", "512"), ("2 xʸ 2 ±", "0.25"), ("√ 2 ) x²", "2"), ("2nd √ 2 7", "3"), ("5 x!", "120"), ("4 2nd x/y", "0.25"), ("2 π", "6.28318530718"),
        ("2nd ln 1", "2.71828182846"), ("5 2nd log 3", "5000"), ("log 1 0 0 0", "3"), ("6 × − 2", "−12"), ("5 + × 2", "10"), ("1 . . 5 + 1", "2.5"),
        ("1 x/y 2 + 1 x/y 3", "5/6"), ("1 x/y 2 + 1 x/y 2", "1"), ("7 0 x! × 1 0", "1.19785717e101"), ("1 ÷ 3 ÷ 1 0 0 0 0 0 0", "3.33333333e−7"), ("7 2nd x² ⌫ +  1 =", "8"),
    ]) func sums(_ keys: String, _ answer: String) throws {
        #expect(try after(keys + " =").screen == answer, "\(keys)")
    }

    @Test(arguments: [("1 ÷ 0", "can't divide by 0"), ("tan 9 0", "check the sum"), ("√ 1 ±", "check the sum"), ("( ", "check the sum"), ("ln 0", "check the sum"),
                      ("1 7 1 x!", "too big"), ("2 )", "check the sum"), ("1 . 5 x!", "check the sum")]) func whatCantBeWorkedOut(_ keys: String, _ says: String) throws {
        var calculator = try after(keys)
        #expect(!calculator.press(.equals) && calculator.note == says && calculator.paper.isEmpty && !calculator.done)
        calculator.press(.clear)
        #expect(calculator.screen == "0" && calculator.note.isEmpty)
    }

    @Test func carriesOnFromItsAnswer() throws {
        var calculator = try after("1 2 × 3 = + 4 =")
        #expect(calculator.screen == "40" && calculator.note == "ans + 4 =")
        #expect(calculator.paper.map(\.sum) == ["12 × 3", "ans + 4"] && calculator.paper.map(\.answer) == ["36", "40"])
        #expect(try after("7", calculator).screen == "7")  // a number starts afresh
        calculator = try after("5 ×", calculator)
        calculator.reuse(calculator.paper[0])
        #expect(calculator.screen == "5 × 36" && calculator.press(.equals) && calculator.screen == "180")
        #expect(try after("M+ C MR + 1 =", calculator).screen == "181")
        #expect(try after("±", calculator).screen == "−ans")
    }

    @Test func aFractionAndBack() throws {
        var calculator = try after("0 . 7 5 =")
        calculator.press(.fraction)
        #expect(calculator.screen == "3/4" && calculator.paper.last?.answer == "3/4")
        calculator.press(.fraction)
        #expect(calculator.screen == "0.75" && calculator.paper.last?.answer == "0.75")
        #expect(Calculator.fraction(.pi) == nil && Calculator.fraction(3) == nil && Calculator.fraction(-1.25) == "−5/4")
    }

    @Test func thePaperKeepsFifty() throws {
        var calculator = Calculator()
        for _ in 0..<60 { calculator = try after("1 + 1 =", calculator) }
        #expect(calculator.paper.count == Calculator.most)
        let kept = try JSONDecoder().decode([Calculator.Line].self, from: JSONEncoder().encode(calculator.paper))
        #expect(Calculator(paper: kept).paper == calculator.paper && Calculator(paper: kept).value == 2)
        calculator.press(.tear)
        #expect(calculator.paper.isEmpty && calculator.screen == "2")
        for _ in 0..<100 { calculator.press(.nine) }
        #expect(calculator.words.count == Calculator.longest)
    }

    @Test func everyKeyIsThereOnce() {
        let keys = CalcKey.rows.flatMap(\.self)
        #expect(Set(keys) == Set(CalcKey.allCases).subtracting([.tear]) && keys.count == Set(keys).count)
        #expect("0123456789.+-*/()%=".allSatisfy { CalcKey(typed: $0) != nil } && CalcKey(typed: "q") == nil)
    }
}
