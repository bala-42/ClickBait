import Testing
@testable import ClickBaitCore

struct ListeningPortsTests {
    @Test func eachProcessHasItsPortsOnce() {
        let output = "p658\nf11\nn*:61828\nf13\nn*:61828\np901\nf20\nn127.0.0.1:8080\nf21\nn[::1]:3000\np12\nf3\nn*:*\n"
        #expect(ListeningPorts.parse(output) == [658: [61828], 901: [3000, 8080]])
        #expect(ListeningPorts.parse("").isEmpty)
    }

    @Test func onlyMacOSsOwnAreLeftAlone() {
        #expect(ListeningPorts.isPartOfMacOS("/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"))
        #expect(ListeningPorts.isPartOfMacOS("/usr/libexec/rapportd"))
        #expect(!ListeningPorts.isPartOfMacOS("/usr/bin/ssh") && !ListeningPorts.isPartOfMacOS("/opt/homebrew/bin/node"))
    }
}
