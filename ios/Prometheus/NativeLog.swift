import Foundation
import Observation

@Observable
final class NativeLog {
    private(set) var root: [String: Any] = ["v": 1, "days": [:]]
    var error: String?
    private let storage: BackupStorage?

    init(storage: BackupStorage? = try? .appStorage()) {
        self.storage = storage
        reload()
    }

    func reload() {
        do {
            if let snapshot = try storage?.load(),
               let value = try JSONSerialization.jsonObject(with: snapshot.data) as? [String: Any] {
                root = value
            }
        } catch { self.error = error.localizedDescription }
    }

    @discardableResult
    func update(_ change: (inout [String: Any]) throws -> Void) -> Bool {
        do {
            guard let storage else { throw CocoaError(.fileWriteUnknown) }
            // Start from what is on disk, not from memory: a backup import (Hero → Settings)
            // writes the file directly, and an edit made from a stale copy would overwrite it.
            var next = root
            if let snapshot = try storage.load() {
                guard let disk = try JSONSerialization.jsonObject(with: snapshot.data) as? [String: Any]
                else { throw CocoaError(.fileReadCorruptFile) }
                next = disk
            }
            root = next
            try change(&next)
            if next["since"] == nil { next["since"] = BodyDate.today }
            let data = try JSONSerialization.data(withJSONObject: next, options: [.sortedKeys])
            try storage.save(BackupSnapshot(data: data))
            // Keep the parsed JSON, not the Swift values the change wrote, so readers see the
            // same NSNumber-backed values they get after a relaunch (Int and Double casts both work).
            root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? next
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    var food: [String: [[String: Any]]] { root["food"] as? [String: [[String: Any]]] ?? [:] }
    var workouts: [[String: Any]] { root["workouts"] as? [[String: Any]] ?? [] }
    var liftingTarget: Int {
        let plan = root["plan"] as? [String: Any]
        return min(7, max(1, goal(.lifts).map { Int($0) } ?? plan?["workouts"] as? Int ?? 5))
    }

    // MARK: The year's goals

    var yearGoals: YearGoals? { YearGoals(root) }
    func goal(_ key: YearGoals.Key, on day: String = BodyDate.today) -> Double? { yearGoals?.value(key, on: day) }
    var stepGoal: Double { max(1, goal(.steps) ?? BodyLogic.stepGoal) }
    var sleepGoal: Double { max(1, goal(.sleep) ?? Double(BodyLogic.sleepGoal)) }
    /// The next checkpoint, or the plan's goal in a year without any.
    var weightGoal: Double {
        yearGoals?.checkpoint(on: BodyDate.today)?.pounds ?? (root["plan"] as? [String: Any])?["goal"] as? Double ?? 200
    }

    @discardableResult
    func changeGoals(_ change: (inout YearGoals) -> Void) -> Bool {
        guard var goals = yearGoals else { return false }
        change(&goals)
        return update { root in
            var all = root["yearGoals"] as? [String: Any] ?? [:]
            all["body"] = (all["body"] as? [String: Any] ?? [:]).merging(goals.saved) { $1 }
            root["yearGoals"] = all
        }
    }

    /// The average weigh-in over seven days, `back` days ago.
    func weekWeight(back: Int = 0) -> Double? {
        let weights = root["weights"] as? [String: Double] ?? [:]
        let found = (back ..< back + 7).compactMap { weights[BodyDate.add(BodyDate.today, days: -$0)] }
        return found.isEmpty ? nil : found.reduce(0, +) / Double(found.count)
    }

    var foodTarget: Int { foodTarget(on: BodyDate.today) }

    func foodTarget(on day: String) -> Int {
        if let kcal = goal(.kcal, on: day), (1...100_000).contains(kcal) { return Int(kcal) }
        let plan = root["plan"] as? [String: Any] ?? [:]
        let maint = plan["maint"] as? Double ?? 3150
        let pace = plan["pace"] as? Double ?? 1.5
        let floor = plan["floor"] as? Double ?? 1800
        let value = max(floor, (maint - pace * 500).rounded())
        return value.isFinite && (1...100_000).contains(value) ? Int(value) : 2400
    }
    var caloriesToday: Int {
        (food[BodyDate.today] ?? []).reduce(0) { $0 + ($1["kcal"] as? Int ?? 0) }
    }

    func addFood(_ entry: [String: Any]) -> Bool {
        update { data in
            var meals = food
            meals[BodyDate.today, default: []].append(entry)
            data["food"] = meals
        }
    }

    func decode<Value: Decodable>(_ value: Any?, as type: Value.Type) -> Value? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

enum BodyDate {
    static var today: String {
        let now = Date()
        let calendar = Calendar.current
        let day = calendar.component(.hour, from: now) < 4
            ? calendar.date(byAdding: .day, value: -1, to: now) ?? now : now
        return key(day)
    }

    static func key(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func add(_ day: String, days: Int) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let result = Calendar.current.date(byAdding: .day, value: days, to: date)
        else { return day }
        return key(result)
    }
}
