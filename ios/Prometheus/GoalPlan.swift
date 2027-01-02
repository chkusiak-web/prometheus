import Foundation

/// A pillar's year goal and the things that move it: dated steps to finish once, and habits that come back.
/// Like the year's numbers, what they say is yours and lives in your data, next to them in "yearGoals":
///
///     "mind": { "title": "Finish the book",
///               "steps": [{ "id": "s1", "name": "Write the outline", "by": "2030-01-10", "group": "Book" }],
///               "habits": [{ "id": "h1", "name": "Read", "minutes": 30, "times": 3 }] }
struct GoalPlan {
    struct Step: Equatable {
        let id: String
        let name: String
        /// The day it's due.
        let by: String
        /// What it's part of.
        var group = ""
        var minutes = 60
        /// The Mind area it counts toward.
        var area: String?
    }

    struct Habit: Equatable {
        let id: String
        let name: String
        var note = ""
        var minutes = 30
        /// Days a week it's meant for.
        var times = 7
        /// Comes round every so many days instead, counted from the last time.
        var every: Int?
        var area: String?
        var from = ""
        var until = "9999"
    }

    let title: String
    let steps: [Step]
    let habits: [Habit]

    init?(_ root: [String: Any], pillar: String) {
        guard let saved = (root["yearGoals"] as? [String: Any])?[pillar] as? [String: Any], let title = saved["title"] as? String else { return nil }
        self.title = title
        steps = (saved["steps"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["id"] as? String, let name = item["name"] as? String, let by = item["by"] as? String else { return nil }
            return Step(id: id, name: name, by: by, group: item["group"] as? String ?? "", minutes: item["minutes"] as? Int ?? 60, area: item["area"] as? String)
        }
        habits = (saved["habits"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["id"] as? String, let name = item["name"] as? String else { return nil }
            return Habit(id: id, name: name, note: item["note"] as? String ?? "", minutes: item["minutes"] as? Int ?? 30, times: item["times"] as? Int ?? 7,
                         every: item["every"] as? Int, area: item["area"] as? String,
                         from: item["from"] as? String ?? "", until: item["until"] as? String ?? "9999")
        }
    }

    /// Steps still to do, soonest first. `done` holds, for each step and habit, the days it was finished.
    func open(_ done: [String: [String]]) -> [Step] {
        steps.enumerated().filter { done[$0.element.id] == nil }
            .sorted { ($0.element.by, $0.offset) < ($1.element.by, $1.offset) }.map(\.element)
    }

    /// Open steps due this month, and any that are late.
    func left(in month: String, done: [String: [String]]) -> Int { open(done).filter { String($0.by.prefix(7)) <= month }.count }

    /// The habits to offer on a day. One with a gap shows once the gap is over, and on the day it was done.
    func habits(on day: String, done: [String: [String]], add: (String, Int) -> String) -> [Habit] {
        habits.filter { habit in
            guard habit.from <= day, day <= habit.until else { return false }
            guard let every = habit.every, let last = done[habit.id]?.max(), last != day else { return true }
            return add(last, every) <= day
        }
    }

    /// Every finished task that belongs to a goal: its id, and the days it was done.
    static func done(_ root: [String: Any]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (day, value) in root["days"] as? [String: [String: Any]] ?? [:] {
            for block in value["blocks"] as? [[String: Any]] ?? [] where block["done"] as? Bool == true {
                if let id = block["goalId"] as? String { out[id, default: []].append(day) }
            }
        }
        return out
    }
}
