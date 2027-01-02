import Foundation

/// A pillar's goal for the year, as dated targets. Only the numbers' rules live here; the numbers
/// themselves are yours, so they stay in your data.
///
///     "yearGoals": { "body": { "weights": { "2030-01-31": 190 }, "from": { "2030-01-01": { "steps": 6000 } } } }
struct YearGoals {
    enum Key: String { case kcal, protein, lifts, steps, sleep, nights }

    /// Where the weekly average should be by each date.
    private(set) var weights: [String: Double]
    /// Daily and weekly targets, each holding from its date until a later one changes it.
    private(set) var from: [String: [String: Double]]

    init?(_ root: [String: Any], pillar: String = "body") {
        guard let saved = (root["yearGoals"] as? [String: Any])?[pillar] as? [String: Any] else { return nil }
        weights = saved["weights"] as? [String: Double] ?? [:]
        from = saved["from"] as? [String: [String: Double]] ?? [:]
        guard !weights.isEmpty else { return nil }
    }

    var saved: [String: Any] { ["weights": weights, "from": from] }

    /// "2030-01" for every month with a checkpoint, in order.
    var months: [String] { Set(weights.keys.map { String($0.prefix(7)) }).sorted() }

    /// The target that holds on a day. Nothing before the first one starts or after the last checkpoint.
    func value(_ key: Key, on day: String) -> Double? {
        guard let end = weights.keys.max(), day <= end else { return nil }
        return from.filter { $0.key <= day && $0.value[key.rawValue] != nil }.max { $0.key < $1.key }?.value[key.rawValue]
    }

    /// The next checkpoint from a day on.
    func checkpoint(on day: String) -> (date: String, pounds: Double)? {
        weights.filter { $0.key >= day }.min { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    /// The day a month's card speaks for: today in this month, the first in any other.
    static func day(in month: String, today: String) -> String { today.hasPrefix(month) ? today : month + "-01" }

    /// Pounds a week between the checkpoints around a day. Before the first, the pace after it.
    func pace(on day: String) -> Double? {
        let dates = weights.keys.sorted()
        guard dates.count > 1, let next = dates.firstIndex(where: { $0 >= day }) else { return nil }
        let end = max(1, next), start = dates[end - 1], stop = dates[end]
        guard let from = Self.date(start), let to = Self.date(stop), let a = weights[start], let b = weights[stop] else { return nil }
        return (a - b) / (to.timeIntervalSince(from) / 604_800)
    }

    /// Changes a target from a day on. A later date that already changes it still does.
    /// Changing it back to what already held leaves nothing behind.
    mutating func set(_ key: Key, _ value: Double, from day: String) {
        from[day]?[key.rawValue] = nil
        if self.value(key, on: day) != value { from[day, default: [:]][key.rawValue] = value }
        if from[day]?.isEmpty == true { from[day] = nil }
    }
    mutating func set(pounds: Double, by date: String) { weights[date] = pounds }

    /// "January"
    static func name(_ month: String) -> String {
        Int(month.suffix(2)).flatMap { Calendar.current.standaloneMonthSymbols.indices.contains($0 - 1) ? Calendar.current.standaloneMonthSymbols[$0 - 1] : nil } ?? month
    }

    /// "Jan 31"
    static func short(_ day: String) -> String { name(day.prefix(7).description).prefix(3) + " \(Int(day.suffix(2)) ?? 0)" }

    private static func date(_ day: String) -> Date? { ISO8601DateFormatter().date(from: day + "T12:00:00Z") }
}
