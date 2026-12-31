import Foundation
import Testing
@testable import ClickBaitCore

struct MarkdownPageTests {
    private func words(_ block: MarkdownPage.Block) -> String { String(block.text.characters) }

    @Test func blocksComeBackInOrder() {
        let page = MarkdownPage("# Title *it*\n\nOne\ntwo **b**<br>three\n\n```swift\nlet a = 1\n\nlet b = 2\n```\n\n---\nEnd")
        #expect(page.blocks.map(\.kind) == [.heading(1), .paragraph, .code("swift"), .rule, .paragraph])
        #expect(page.blocks.map(words) == ["Title it", "One two b\nthree", "let a = 1\n\nlet b = 2", "", "End"])
        #expect(page.blocks.map(\.id) == Array(0..<5))
        #expect(MarkdownPage("").blocks.isEmpty && MarkdownPage(" \n").blocks.isEmpty)
    }

    @Test func listsKeepTheirMarks() {
        let page = MarkdownPage("- [ ] todo\n- [x] done\n  1. nested\n\n     more\n- last\n\n3. three")
        #expect(page.blocks.map(\.marker) == ["☐", "☑", "1.", nil, "•", "3."])
        #expect(page.blocks.map(\.indent) == [1, 1, 2, 2, 1, 1])
        #expect(page.blocks.map(words) == ["todo", "done", "nested", "more", "last", "three"])
    }

    @Test func quotesAndAlerts() {
        let page = MarkdownPage("> [!WARNING]\n> Careful\n>\n> - in it\n\n> Just said\n\nAfter")
        #expect(page.blocks.map(\.alert) == [.warning, .warning, nil, nil] && page.blocks.map(words) == ["Careful", "in it", "Just said", "After"])
        #expect(page.blocks[0].quote == page.blocks[1].quote && page.blocks[1].quote != page.blocks[2].quote && page.blocks[3].quote == nil)
    }

    @Test func tablesKeepTheirEmptyCells() throws {
        let page = MarkdownPage("| A | B |\n|:--|--:|\n| 1 |  |\n|  | 2 |\n\n| C |\n|---|\n| 3 |")
        guard case .table(let rows, let heading, let right) = try #require(page.blocks.first).kind else { Issue.record("no table"); return }
        #expect(rows.map { $0.map { String($0.characters) } } == [["A", "B"], ["1", ""], ["", "2"]] && heading && right == [1])
        #expect(page.blocks.count == 2)
    }

    @Test func footnotesAreNumbered() {
        let page = MarkdownPage("Sea[^b] and sun[^a], not `[^a]`.\n\n[^b]: Cold *water*,\n    most days.\n[^a]: Hot.\n\n```\n[^c]: code\n```\nEnd")
        #expect(page.blocks.map(words) == ["Sea1 and sun2, not [^a].", "[^c]: code", "End", "", "Cold water, most days.", "Hot."])
        #expect(page.blocks.suffix(2).map(\.marker) == ["1.", "2."])
        #expect(page.blocks[0].text.runs.compactMap(\.link?.scheme) == [MarkdownPage.noteScheme, MarkdownPage.noteScheme])
    }

    @Test func frontMatterIsATable() {
        let page = MarkdownPage("---\ntitle: \"Trip\"\ntags:\n  - sea\n  - sun\n---\n# Go")
        guard case .table(let rows, false, _) = page.blocks.first?.kind else { Issue.record("no facts"); return }
        #expect(rows.map { $0.map { String($0.characters) } } == [["title", "Trip"], ["tags", "sea, sun"]] && page.blocks.count == 2)
        #expect(MarkdownPage("---\nJust words\n---").blocks.contains { words($0).contains("Just words") })
    }

    /// Nothing is ever fetched: a picture from the internet, or from elsewhere on the Mac, is only its description.
    @Test func onlyPicturesBesideTheFileAreShown() {
        let page = MarkdownPage("Look ![Cat](img/cat.png) here ![Badge](https://a.b/c.svg)\n\n<p align=\"center\"><img src=\"docs/x.png\" alt=\"X\"> <b>Big &amp; bold</b></p>\n<!-- hidden -->\n\n![F](file:///etc/x.png) ![R](/etc/x.png) ![S](//server/x.png)")
        #expect(page.blocks.map(\.kind) == [.paragraph, .picture("img/cat.png"), .paragraph, .picture("docs/x.png"), .paragraph, .paragraph])
        #expect(page.blocks.map(words) == ["Look ", "Cat", " here Badge", "X", "Big & bold", "F R S"])
    }
}
