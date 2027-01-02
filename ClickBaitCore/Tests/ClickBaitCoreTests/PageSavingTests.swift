import Foundation
import Testing
@testable import ClickBaitCore

@Suite struct PageSavingTests {
    private func allows(_ rules: String, _ path: String) -> Bool { RobotsRules(rules).allows(URL(string: "https://example.com\(path)")!) }

    @Test func theLongestRuleWins() {
        let rules = "User-agent: *\nDisallow: /private\nAllow: /private/open\nDisallow:"
        #expect(allows(rules, "/") && allows(rules, "") && !allows(rules, "/private/x") && allows(rules, "/private/open/a"))
        #expect(allows("User-agent: *\nDisallow: /a\nAllow: /a", "/a"))  // a tie
        #expect(!allows("User-agent: *\nDisallow: /", "/anything?x=1"))
    }

    @Test func aGroupNamingUsReplacesEveryones() {
        let rules = "# hello\r\nUser-Agent: *\r\nDisallow: /\r\n\r\nuser-agent: OtherBot\r\nUser-agent: ClickBait/0.1\r\nCrawl-delay: 5\r\nDisallow: /no # not here"
        #expect(allows(rules, "/yes") && !allows(rules, "/no"))
        #expect(!allows("User-agent: clickbait\nDisallow: /\nUser-agent: *\nAllow: /", "/"))
        #expect(allows("User-agent: clickbait\nDisallow:\nUser-agent: *\nDisallow: /", "/"))
        #expect(allows("User-agent: OtherBot\nDisallow: /", "/"))
    }

    @Test func starsAndEnds() {
        let rules = "User-agent: *\nDisallow: /*.pdf$\nDisallow: /*?sort=\nDisallow: /caf%C3%A9\nDisallow: /exact$"
        #expect(!allows(rules, "/a/b.pdf") && allows(rules, "/a/b.pdf?x") && !allows(rules, "/list?sort=up"))
        #expect(!allows(rules, "/caf%c3%a9/menu") && !allows(rules, "/exact") && allows(rules, "/exactly"))
        #expect(!allows("User-agent: *\nDisallow: /a*b*$", "/axxb/c"))
    }

    @Test func aSiteThatCannotSayIsANo() {
        #expect(RobotsRules(status: 404, text: "<html>")?.allows(URL(string: "https://example.com/")!) == true)
        #expect(RobotsRules(status: 503, text: "") == nil && RobotsRules(status: 429, text: "") == nil)
        #expect(RobotsRules.address(for: URL(string: "https://example.com:8443/a?b#c")!)?.absoluteString == "https://example.com:8443/robots.txt")
    }

    @Test func onlyALinkByItself() {
        func link(_ text: String) -> String? { PageLink.only(in: text)?.absoluteString }
        #expect(link(" https://example.com/a?b=1#part\n") == "https://example.com/a?b=1")
        #expect(link("http://example.com/a") == "https://example.com/a" && link("http://localhost:3000/") == "http://localhost:3000/")
        for no in ["see https://example.com", "example.com", "ftp://example.com", "https://me:pw@example.com", "file:///etc/hosts", "https://router/", "mailto:a@b.com", ""] { #expect(link(no) == nil, "\(no)") }
        #expect(link("https://example.com/" + String(repeating: "a", count: 2000)) == nil)
        #expect(!PageLink.allows(URL(string: "http://example.com")!) && PageLink.allows(URL(string: "https://example.com")!))
    }

    @Test func aTitleMakesAFileName() {
        #expect(PageLink.fileName(title: " Soup: hot/cold\n ", host: "x.com") == "Soup hot cold")
        #expect(PageLink.fileName(title: "../..", host: "x.com") == "x.com" && PageLink.fileName(title: "", host: "x.com") == "x.com")
    }
}
