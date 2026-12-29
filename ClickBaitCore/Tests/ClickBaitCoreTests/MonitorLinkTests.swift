import Testing
@testable import ClickBaitCore

/// Against what a real monitor (an X270 PRO) answered, 2026-12-30.
struct MonitorLinkTests {
    private let light: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x1F, 0xDF]
    private let input: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x60, 0x00, 0x00, 0x12, 0x00, 0x11, 0xD7]

    @Test func readsAnAnswer() throws {
        let level = try #require(MonitorLink.value(in: light, of: .brightness)), now = try #require(MonitorLink.value(in: input, of: .input))
        #expect(level == (31, 100) && MonitorLink.inputName(UInt8(now.now)) == "HDMI 1")
        #expect(MonitorLink.value(in: input, of: .brightness) == nil)
        var garbled = light
        garbled[9] = 0x50
        #expect(MonitorLink.value(in: garbled, of: .brightness) == nil && MonitorLink.value(in: [], of: .input) == nil)
    }

    @Test func zeroIsAlmostNoLight() {
        #expect(MonitorLink.split(1) == (1, 1) && MonitorLink.split(0.5) == (0, 1) && MonitorLink.split(0) == (0, MonitorLink.darkest))
        #expect(MonitorLink.split(-1) == MonitorLink.split(0) && MonitorLink.split(2) == (1, 1))
        for level in [0, 0.2, 0.45, 0.5, 0.65, 1] {
            let (backlight, picture) = MonitorLink.split(level)
            #expect(abs(MonitorLink.level(backlight: backlight, picture: picture) - level) < 0.0001)
        }
    }

    @Test func packetsAreSealed() {
        #expect(MonitorLink.ask(.brightness) == [0x82, 0x01, 0x10, 0xAC])
        #expect(MonitorLink.set(.brightness, to: 31) == [0x84, 0x03, 0x10, 0x00, 0x1F, 0xB7])
        for packet in [MonitorLink.set(.input, to: 0x12), MonitorLink.askAbilities(from: 300)] { #expect(packet.reduce(0x6E ^ 0x51, ^) == 0) }
    }

    @Test func listsItsInputs() {
        #expect(MonitorLink.inputs(in: "(vcp(02 10 14(02 05) 52 60(11120F10) 62 87)type(LCD))") == [0x11, 0x12, 0x0F, 0x10])
        #expect(MonitorLink.inputs(in: "vcp(10 60(0F 11 1B )D6(01))") == [0x0F, 0x11, 0x1B])
        #expect(MonitorLink.inputs(in: "vcp(10 12 A60(11))").isEmpty && MonitorLink.inputs(in: "").isEmpty)
    }

    @Test func knowsWhichMonitorItIs() {
        let edid: [UInt8] = [0, 255, 255, 255, 255, 255, 255, 0, 0x31, 0x03, 0xFF, 0xFF, 1, 0, 0, 0]
        #expect(MonitorLink.Identity(edid: edid) == .init(vendor: 0x3103, model: 0xFFFF, serial: 1) && MonitorLink.Identity(edid: []) == nil)
    }
}
