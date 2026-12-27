import Foundation

/// The Health page's numbers in words (user's ask, 2026-11-02).
public enum HealthFormat {
    /// "92 KB/s", "2.3 MB/s", "0 KB/s".
    public static func rate(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        if value >= 1_000_000_000 { return String(format: "%.1f GB/s", value / 1_000_000_000) }
        if value >= 1_000_000 { return String(format: "%.1f MB/s", value / 1_000_000) }
        return "\(Int((value / 1000).rounded())) KB/s"
    }

    /// What the battery holds now against when new, as a percentage (nil without both).
    public static func batteryHealth(full: Int?, design: Int?) -> Int? {
        guard let full, let design, design > 0, full > 0 else { return nil }
        return min(100, Int((Double(full) / Double(design) * 100).rounded()))
    }

    /// The typical one of the sensors that are awake (a sleeping core's reads about 0): the middle,
    /// as each core also reports its hottest point, 10 to 20° up, which would pull an average.
    public static func typicalTemperature(_ celsius: [Double]) -> Double? {
        let awake = celsius.filter { $0 > 10 && $0 < 130 }.sorted()
        return awake.isEmpty ? nil : awake[awake.count / 2]
    }

    /// "46°C", or "115°F" where the Mac is set to that.
    public static func temperature(_ celsius: Double, fahrenheit: Bool) -> String {
        fahrenheit ? "\(Int((celsius * 9 / 5 + 32).rounded()))°F" : "\(Int(celsius.rounded()))°C"
    }

    /// How warm it runs, 0 cool … 3 very hot: by the CPU's temperature, or macOS's thermal state where
    /// that's worse (macOS says 0 until it slows down for heat, which can be past 98°: user's report, 2026-12-26).
    public static func heatLevel(state: Int, cpu: Double?) -> Int {
        let felt = cpu.map { $0 >= 100 ? 3 : $0 >= 85 ? 2 : $0 >= 70 ? 1 : 0 } ?? 0
        return min(3, max(0, state, felt))
    }

    /// Why a Mac kept awake with its lid closed should sleep after all: shut away it can't be seen
    /// running flat or hot. Nil: carry on.
    public static func lidStop(battery: Double?, onPower: Bool, heat: Int) -> String? {
        if heat >= 3 { return "your Mac got very hot, so it can sleep with the lid closed again" }
        if !onPower, let battery, battery <= 0.2 { return "battery's at \(Int((battery * 100).rounded()))%, so your Mac can sleep with the lid closed again" }
        return nil
    }

    /// How short of RAM macOS says it is: 1 normal, 2 high, 4 very high.
    public static func pressure(_ level: Int) -> String { level >= 4 ? "very high" : level >= 2 ? "high" : "normal" }

    public static func heat(_ level: Int) -> String {
        ["cool", "warm", "hot", "very hot"][min(3, max(0, level))]
    }
}
