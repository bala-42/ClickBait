import Testing
@testable import ClickBaitCore

struct NotchDeckTests {
    private let deck = ["job", "studio", "inventory", "home", "lookup", "playback"]

    @Test func stepsAlongAndStopsAtTheEnds() {
        #expect(NotchDeck.card(from: "home", by: 1, in: deck) == "lookup")
        #expect(NotchDeck.card(from: "studio", by: -1, in: deck) == "job")
        #expect(NotchDeck.card(from: "playback", by: 1, in: deck) == nil)
        #expect(NotchDeck.card(from: "job", by: -1, in: deck) == nil)
        #expect(NotchDeck.card(from: "settings", by: 1, in: deck) == nil)
    }

    @Test func scrollingRightIsTheNextCard() {
        var right = SwipeGesture()
        #expect(right.add(deltaX: -20, deltaY: 0, began: true) == nil)
        #expect(right.add(deltaX: -25, deltaY: 2) == 1)
        var left = SwipeGesture()
        #expect(left.add(deltaX: 50, deltaY: 0, began: true) == -1)
        var wheel = SwipeGesture()
        #expect(wheel.add(deltaX: -SwipeGesture.wheelLine, deltaY: 0, began: true) == nil)
        #expect(wheel.add(deltaX: -SwipeGesture.wheelLine, deltaY: 0) == 1)
    }

    @Test func theOpenNotchHasRoomForACardEitherSide() {
        let plain = NotchPanel.shape(.expanded, notch: nil, activity: false, hud: false)
        let deck = NotchPanel.shape(.expanded, notch: nil, activity: false, hud: false, deck: true)
        #expect(deck.width == plain.width + 2 * NotchPanel.deckPeek)
        #expect(deck.height == plain.height)
        #expect(NotchPanel.shape(.collapsed, notch: nil, activity: false, hud: false, deck: true).width == NotchPanel.pillSize.width)
    }

    @Test func oneCardAGesture() {
        var swipe = SwipeGesture()
        #expect(swipe.add(deltaX: -60, deltaY: 0, began: true) == 1)
        #expect(swipe.add(deltaX: -200, deltaY: 0) == nil)
        #expect(swipe.add(deltaX: 0, deltaY: 0, ended: true) == nil)
        #expect(swipe.add(deltaX: -60, deltaY: 0, began: true) == 1)
    }

    @Test func aGestureKeepsTheDirectionItStartedIn() {
        var scroll = SwipeGesture()
        #expect(scroll.add(deltaX: 1, deltaY: -10, began: true) == nil)
        #expect(scroll.add(deltaX: -90, deltaY: 0) == nil)
        #expect(!scroll.isSideways)
        var swipe = SwipeGesture()
        _ = swipe.add(deltaX: -10, deltaY: 3, began: true)
        _ = swipe.add(deltaX: 0, deltaY: 80)
        #expect(swipe.isSideways)
    }
}
