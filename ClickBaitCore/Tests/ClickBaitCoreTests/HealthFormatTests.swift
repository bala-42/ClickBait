import Testing
@testable import ClickBaitCore

struct HealthFormatTests {
    @Test func words() {
        #expect(HealthFormat.rate(92_400) == "92 KB/s")
        #expect(HealthFormat.rate(2_300_000) == "2.3 MB/s")
        #expect(HealthFormat.rate(-5) == "0 KB/s")
        #expect(HealthFormat.batteryHealth(full: 5621, design: 6249) == 90)
        #expect(HealthFormat.batteryHealth(full: nil, design: 6249) == nil)
        #expect(HealthFormat.heat(0) == "cool" && HealthFormat.heat(3) == "very hot")
        #expect([1, 2, 4].map(HealthFormat.pressure) == ["normal", "high", "very high"])
    }

    @Test func aClosedLidSleepsWhenLowOrHot() {
        #expect(HealthFormat.lidStop(battery: 0.27, onPower: false, heat: 2) == nil)
        #expect(HealthFormat.lidStop(battery: 0.2, onPower: false, heat: 0) != nil)
        #expect(HealthFormat.lidStop(battery: 0.1, onPower: true, heat: 0) == nil)
        #expect(HealthFormat.lidStop(battery: 0.9, onPower: true, heat: 3) != nil)
    }

    @Test func temperatures() {
        #expect(HealthFormat.typicalTemperature([50, 56, 72, 0, -4, 5]) == 56)  // sleeping cores left out
        #expect(HealthFormat.typicalTemperature([0, 2]) == nil && HealthFormat.typicalTemperature([]) == nil)
        #expect(HealthFormat.temperature(46.4, fahrenheit: false) == "46°C" && HealthFormat.temperature(46, fahrenheit: true) == "115°F")
        #expect(HealthFormat.heatLevel(state: 0, cpu: 98) == 2 && HealthFormat.heatLevel(state: 0, cpu: 47) == 0)
        #expect(HealthFormat.heatLevel(state: 3, cpu: 47) == 3 && HealthFormat.heatLevel(state: 1, cpu: nil) == 1)
    }
}
