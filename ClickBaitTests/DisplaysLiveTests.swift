import ClickBaitCore
import CoreGraphics
import Foundation
import Testing
@testable import ClickBait

/// The real monitor, through the page's own model: two steps down to dim and back (opt-in: `TEST_RUNNER_CLICKBAIT_MONITOR=1`).
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_MONITOR"] != nil))
struct DisplaysLiveTests {
    @Test func aMonitorTakesItsLevel() async throws {
        let model = DisplaysModel.shared
        defer { model.debugFill([], keyboard: nil, nightShift: nil, trueTone: nil) }
        await model.refresh(live: true)
        let monitor = try #require(model.screens.first { !$0.builtIn }), was = try #require(monitor.level)
        var bright: [Double] = []
        for level in [0.52, 0.3, was] {
            model.setLevel(level, on: monitor.id)
            try await Task.sleep(for: .milliseconds(500))
            model.debugFill([], keyboard: nil, nightShift: nil, trueTone: nil)  // so it's the monitor's answer, not what was asked
            await model.refresh(live: true)
            let now = try #require(model.screens.first { $0.id == monitor.id }?.level)
            print("MONITOR \(monitor.name) \(level) → \(now), inputs \(monitor.inputs), on \(String(describing: monitor.input))")
            #expect(abs(now - level) < 0.006)
            var (red, green, blue, count) = ([CGGammaValue](repeating: 0, count: 256), [CGGammaValue](repeating: 0, count: 256), [CGGammaValue](repeating: 0, count: 256), UInt32(0))
            CGGetDisplayTransferByTable(monitor.id, 256, &red, &green, &blue, &count)
            bright.append(Double(red[Int(count) - 1]))
        }
        print("MONITOR white at", bright)
        #expect(abs(bright[0] - 1) < 0.01 && abs(bright[1] - MonitorLink.split(0.3).picture) < 0.02 && abs(bright[2] - 1) < 0.01)
    }
}
