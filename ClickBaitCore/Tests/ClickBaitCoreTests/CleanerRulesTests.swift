import Testing
@testable import ClickBaitCore

struct CleanerRulesTests {
    let rules = CleanerRules(installed: [.init(id: "com.spotify.client", name: "Spotify"), .init(id: "md.obsidian", name: "obsidian"), .init(id: "com.google.Chrome", name: "Google Chrome")],
                             running: [.init(id: "com.google.Chrome", name: "Google Chrome"), .init(id: "com.spotify.client", name: "Spotify")],
                             helpers: ["com.docker.vmnetd.plist"])

    @Test func applesAndDeckhandsOwnNeverShow() {
        for name in ["com.apple.Safari", "ClickBait", "org.clickbait.ClickBait", "Deckhand", ".DS_Store"] {
            #expect(!rules.offers(name) && rules.leftover(name) == nil, "\(name)")
        }
    }

    @Test func onlyNamesItKnowsAreOffered() {
        for name in ["com.spotify.client", "md.obsidian", "obsidian", "org.gone.app", "Homebrew", "Google"] { #expect(rules.offers(name), "\(name)") }
        for name in ["CloudKit", "GeoServices", "familycircled", "ms-playwright", "My Folder", "group.is.workflow.shortcuts"] { #expect(!rules.offers(name), "\(name)") }
    }

    @Test func openAppsKeepTheirCaches() {
        #expect(rules.isInUse("com.spotify.client") && rules.isInUse("com.spotify.client.helper") && rules.isInUse("Google"))
        #expect(!rules.isInUse("md.obsidian") && !rules.isInUse("Homebrew"))
    }

    @Test func leftoversAreOnlyFromMakersWithNothingHere() {
        #expect(rules.leftover("org.gone.app.plist") == "org.gone.app")
        #expect(rules.leftover("org.gone.app.savedState") == "org.gone.app")
        #expect(rules.leftover("com.google.Keystone.plist") == nil)  // Chrome is here
        #expect(rules.leftover("com.docker.docker") == nil)  // its helper is here
        #expect(rules.leftover("Code") == nil && rules.leftover("ABCDE12345.com.gone.app") == nil)
    }
}
