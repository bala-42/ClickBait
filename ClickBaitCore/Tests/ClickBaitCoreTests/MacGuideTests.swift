import Testing
@testable import ClickBaitCore

struct MacGuideTests {
    @Test func knownTasksPlanAtOnce() throws {
        let hidden = try #require(MacGuide.plan(for: "how do I show hidden files"))
        #expect(hidden.steps.map(\.target) == ["⌘⇧."])
        #expect(hidden.steps.first?.app == "Finder")
        #expect(hidden.steps.first?.isShortcut == true)

        let history = try #require(MacGuide.plan(for: "show me how to clear my safari history"))
        #expect(history.steps.map(\.target) == ["History", "Clear History…"])
        #expect(history.steps.allSatisfy { $0.app == "Safari" })
    }

    @Test func menuBarTasksWorkFromAnyApp() throws {
        for asked in ["show me how to adjust terminal position in VSC", "how do I move the terminal to the right in VS Code"] {
            #expect(try #require(MacGuide.plan(for: asked, app: "Visual Studio Code"), "\(asked)").steps.map(\.target) == ["View", "Appearance", "Panel Position"])
        }
        let center = try #require(MacGuide.plan(for: "where is control center"))
        #expect(center.steps.first?.app == nil)
        let quit = try #require(MacGuide.plan(for: "how do I force quit an app"))
        #expect(quit.steps.map(\.target) == ["Apple", "Force Quit…"])
    }

    /// User's report, 2026-12-26: it showed all history and said "Done!".
    @Test func theGuideAnswersTheWholeRequestOrNotAtAll() throws {
        for asked in ["clear last hour of history in safari", "show me how to delete the last hour of my history in Safari", "how do I erase the past hour of browsing history in safari"] {
            let plan = try #require(MacGuide.plan(for: asked, app: "Safari"), "\(asked)")
            #expect(plan.steps.map(\.target) == ["History", "Clear History…", "Last Hour", "Clear History"])
            #expect(plan.steps.map { $0.inPopUp ?? false } == [false, false, true, false])
        }
        #expect(try #require(MacGuide.plan(for: "clear today's history in safari", app: "Safari")).steps[2].target == "Today")
        #expect(try #require(MacGuide.plan(for: "clear today and yesterday history in safari", app: "Safari")).steps[2].target == "Today and Yesterday")
        // More than the guide knows: the planner's, not the nearest entry's.
        for asked in ["delete one site from my history in safari", "clear last week of history in safari", "clear the last hour of history in chrome",
                      "export my bookmarks from safari", "move my downloads folder to another drive"] {
            #expect(MacGuide.plan(for: asked, app: "Safari") == nil, "\(asked)")
        }
        #expect(MacGuide.leftOver("clear last hour of history in safari", beyond: ["History", "Show All History", "Safari"]) == ["clear", "last", "hour"])
        #expect(MacGuide.leftOver("how do I see my history in safari", beyond: ["Show All History", "Safari"]).isEmpty)
    }

    @Test func aBoxsEdgeIsFoundFromItsMiddle() {
        let box = PartOutline(width: 200, height: 20)
        #expect(abs(box.radius(toward: 1, 0) - 100) < 0.01 && abs(box.radius(toward: 0, 1) - 10) < 0.01)
    }

    @Test func codeIsColouredByKind() {
        func kinds(_ code: String, _ language: String?) -> [String] { CodeColors.parts(of: code, language: language).map { "\(code[$0.range]):\($0.kind)" } }
        #expect(kinds("def add(a): return 1 # sum", "python") == ["def:keyword", "add:function", "return:control", "1:number", "# sum:comment"])
        #expect(kinds("let url = \"http://a.b\" // it", "swift") == ["let:keyword", "\"http://a.b\":string", "// it:comment"])
        #expect(kinds("SELECT name FROM users", "sql") == ["SELECT:keyword", "FROM:keyword"])
        #expect(kinds("{\"a\": 2}", "json") == ["\"a\":property", "2:number"])
        #expect(kinds("color: #fff;", "css") == ["color:property"])
        #expect(kinds("\"half", nil).isEmpty)  // still streaming in: no crash
    }

    @Test func longestPhraseWins() throws {
        // "clear chrome history" beats Safari's shorter "safari history"-free match.
        let chrome = try #require(MacGuide.plan(for: "how do I clear chrome history"))
        #expect(chrome.steps.first?.app == "Google Chrome")
    }

    @Test func aTaskBothBrowsersHaveFollowsTheAppInFront() throws {
        #expect(try #require(MacGuide.plan(for: "reopen closed tab", app: "Google Chrome")).steps.first?.app == "Google Chrome")
        #expect(try #require(MacGuide.plan(for: "reopen closed tab", app: "Safari")).steps.first?.app == "Safari")
        #expect(try #require(MacGuide.plan(for: "open a private window", app: "Google Chrome")).steps.last?.target == "New Incognito window")
    }

    @Test func picksThisMacsSpelling() throws {
        let british = try #require(MacGuide.plan(for: "empty the bin", outline: ["Finder ▸ Empty Bin…"]))
        #expect(british.steps.last?.target == "Empty Bin…")
        #expect(british.steps.last?.instruction == "Choose Empty Bin…")
        #expect(try #require(MacGuide.plan(for: "empty trash")).steps.last?.target == "Empty Trash…")
    }

    @Test func unknownTasksAreLeftToThePlanner() {
        #expect(MacGuide.plan(for: "how do I make this paragraph bold") == nil)
        #expect(MacGuide.plan(for: "what does this error mean") == nil)
    }

    @Test func factsFavourTheAppAndAddPlaceNotes() {
        let facts = MacGuide.facts(for: "how do I see my downloads", app: "Google Chrome")
        #expect(facts.first?.hasPrefix("Google Chrome:") == true)
        #expect(facts.contains { $0.hasPrefix("Chrome: the address bar") })
        #expect(MacGuide.facts(for: "how do I find history on youtube", app: "Safari").contains { $0.hasPrefix("YouTube:") })
        #expect(MacGuide.facts(for: "hi", app: nil).isEmpty)
    }

    @Test func rememberedMenusGiveAPath() {
        let lines = ["History ▸ Show All History", "History ▸ Clear History…", "View ▸ Show Reader"]
        #expect(MenuOutline.path(to: "Clear History", in: lines) == ["History", "Clear History…"])
        #expect(MenuOutline.path(to: "clear history…", in: lines) == ["History", "Clear History…"])
        #expect(MenuOutline.path(to: "History", in: lines) == nil)  // a menu, not an item
        #expect(MenuOutline.path(to: "Print", in: lines) == nil)
    }

    @Test func fillerWordsDontMatter() throws {
        let plan = try #require(MacGuide.plan(for: "how do I clear my history in safari", app: "Safari"))
        #expect(plan.steps.map(\.target) == ["History", "Clear History…"])
        #expect(MacGuide.plan(for: "show me the path bar in finder")?.steps.first?.app == "Finder")
    }

    @Test func togglesKnowTheirOtherSide() {
        #expect(TutorialPlan.opposite(of: "Show Path Bar") == "Hide Path Bar")
        #expect(TutorialPlan.opposite(of: "Hide Status Bar") == "Show Status Bar")
        #expect(TutorialPlan.opposite(of: "Turn On Do Not Disturb") == "Turn Off Do Not Disturb")
        #expect(TutorialPlan.opposite(of: "Clear History…") == nil)
    }

    @Test func britishAndAmericanSpellingsMatch() {
        let centre = ScreenElement(role: "AXMenuBarItem", label: "Control Centre", frame: Rect(x: 1400, y: 0, width: 30, height: 24))
        #expect(InstantAnswer.uniqueElement(named: "control center", in: [centre]) != nil)
        #expect(LabelMatcher.similarity("Control Center", "Control Centre") == 1)
    }

    @Test func theAppInFrontDecidesEverydayWords() throws {
        #expect(try #require(MacGuide.plan(for: "show me my downloads", app: "Google Chrome")).steps.first?.app == "Google Chrome")
        #expect(try #require(MacGuide.plan(for: "show me my downloads", app: "Safari")).steps.first?.app == "Safari")
        #expect(try #require(MacGuide.plan(for: "show me my downloads", app: "Notes")).steps.first?.app == "Finder")
        #expect(try #require(MacGuide.plan(for: "show my downloads in finder", app: "Google Chrome")).steps.first?.app == "Finder")
        #expect(try #require(MacGuide.plan(for: "how do I see my history", app: "Google Chrome")).steps.last?.target == "Show Full History")
        #expect(try #require(MacGuide.plan(for: "clear my history in safari", app: "Google Chrome")).steps.first?.app == "Safari")
    }

    @Test func everyEntryIsUsable() {
        for entry in MacGuide.entries {
            #expect(!entry.phrases.isEmpty && !entry.steps.isEmpty)
            for phrase in entry.phrases { #expect(phrase == ImpliedPointer.normalized(phrase), "\(phrase)") }
        }
    }
}
