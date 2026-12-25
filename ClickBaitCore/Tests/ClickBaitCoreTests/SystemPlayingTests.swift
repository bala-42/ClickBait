import Foundation
import Testing
@testable import ClickBaitCore

struct SystemPlayingTests {
    private func parse(_ text: String) -> SystemPlaying? { SystemPlaying.parse(Data(text.utf8)) }

    @Test func readsTheTrackAndItsPicture() throws {
        let found = try #require(parse(#"{"app":"org.videolan.vlc","title":"Song","artist":"","duration":100,"elapsed":10,"at":1000,"rate":1,"artwork":"aGk="}"#))
        #expect(found.playing && found.artwork == Data("hi".utf8))
        #expect(found.position(at: Date(timeIntervalSince1970: 1005)) == 15)
        #expect(found.position(at: Date(timeIntervalSince1970: 9999)) == 100)  // never past the end
        #expect(found.isSame(as: " song ") && !found.isSame(as: "Another") && !found.isSame(as: ""))
    }

    @Test func nothingPlayingIsNothing() {
        #expect(parse("") == nil)
        #expect(parse(#"{"app":"a","title":"","artist":"","duration":0,"elapsed":0,"at":0,"rate":0}"#) == nil)
        #expect(parse(#"{"app":"a","title":"Paused","artist":"","duration":0,"elapsed":3,"at":0,"rate":0}"#)?.position(at: .now) == 3)
    }
}
