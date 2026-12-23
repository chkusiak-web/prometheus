import Foundation

// Rules behind Today, kept apart from how it looks: which blocks are workouts, what goes in the
// catch-up card, how Close the day keeps its progress, and when the task sheet can add.

/// Body blocks that are workouts. Ticking one opens the workout to log sets; finishing the
/// workout ticks it. Closing without logging leaves it unticked, so Today and Body agree.
enum WorkoutBlocks {
    /// "Lower B · lighter" and "lower b" both read as "lower b".
    static func baseName(_ name: String) -> String {
        (name.components(separatedBy: " · ").first ?? name).trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// A Body block from the training week, tagged Strength or Cardio, or named like a known
    /// workout (`names`: sessions, templates and cardio activities, as `baseName`s).
    static func isWorkout(_ block: [String: Any], names: Set<String>) -> Bool {
        guard block["pillar"] as? String == "body" else { return false }
        if block["session"] is Int { return true }
        if let type = block["bodyType"] as? String { return type == "Strength" || type == "Cardio" }
        return names.contains(baseName(block["name"] as? String ?? ""))
    }

    /// Whether ticking this block opens the workout: an open workout block with no finished
    /// workout logged for it yet.
    static func needsLogging(_ block: [String: Any], finished: [NativeRun], names: Set<String>) -> Bool {
        guard isWorkout(block, names: names), block["done"] as? Bool != true else { return false }
        let id = PlanMath.id(block)
        return !finished.contains { $0.endedAt != nil && $0.blockId != nil && $0.blockId == id }
    }

    /// The block a finished workout ticks: the one it was opened from, else the first open
    /// workout block for the same session or with the same name. Nil: add a new done block.
    static func blockToTick(_ blocks: [[String: Any]], run: NativeRun, names: Set<String>) -> Int? {
        if let id = run.blockId, let index = blocks.firstIndex(where: { PlanMath.id($0) == id }) { return index }
        return blocks.firstIndex { block in
            guard block["done"] as? Bool != true, isWorkout(block, names: names) else { return false }
            if let session = run.bodySession, block["session"] as? Int == session { return true }
            return baseName(block["name"] as? String ?? "") == baseName(run.name)
        }
    }
}

/// Opening a workout from a Today block: its session, else a template or cardio activity.
struct WorkoutIntent: Identifiable, Equatable {
    var blockId: String
    var session: Int?
    var template: Int?
    var cardio: String?
    var id: String { blockId }
}

/// What Today shows above the schedule. Anything to catch up on (yesterday's forfeit, the
/// make-up task, a task whose time has passed, closing the day) goes in one card, one at a time,
/// so the schedule keeps its room.
enum CatchUp {
    enum Item: Equatable { case forfeit, makeUp, missed(String), close }

    /// The next open task: the next one still to come, else one with no time yet, else the last one
    /// whose time has passed (flagged missed).
    static func next(_ blocks: [[String: Any]], now: Int) -> (block: [String: Any], missed: Bool)? {
        let open = blocks.filter { $0["done"] as? Bool != true }
        if let upcoming = open.first(where: { block in
            guard let start = block["start"] as? Int else { return false }
            return start + (block["len"] as? Int ?? 30) > now
        }) { return (upcoming, false) }
        if let untimed = open.first(where: { !($0["start"] is Int) }) { return (untimed, false) }
        return open.last.map { ($0, true) }
    }

    /// In the order they're shown: forfeit, make-up task, missed task, then Close the day from 6 PM.
    static func items(forfeit: Bool, makeUp: Bool, blocks: [[String: Any]], now: Int, closed: Bool) -> [Item] {
        var items: [Item] = []
        if forfeit { items.append(.forfeit) }
        if makeUp { items.append(.makeUp) }
        if let next = next(blocks, now: now), next.missed, let id = PlanMath.id(next.block) { items.append(.missed(id)) }
        if now >= 18 * 60 && !closed { items.append(.close) }
        return items
    }
}

/// Close the day keeps each answer as you leave its step, so closing early loses nothing.
enum CloseDayProgress {
    /// The answers so far, and the step to reopen at (1 rating, 2 triangle, 3 tomorrow's plan).
    /// The triangle is kept only once three stars are chosen; an unanswered rating stays unset.
    static func save(_ day: inout [String: Any], rating: Int?, reflection: String, traits: Set<String>, step: Int) {
        if let rating { day["rating"] = rating }
        day["reflection"] = reflection.trimmingCharacters(in: .whitespacesAndNewlines)
        if traits.count == 3 { day["triangle"] = traits.sorted() }
        if day["closedAt"] == nil { day["closeStep"] = min(3, max(1, step)) }
    }

    /// The full close, when tomorrow's plan is locked in.
    static func finish(_ day: inout [String: Any], rating: Int?, reflection: String, traits: Set<String>, now: Double) {
        save(&day, rating: rating, reflection: reflection, traits: traits, step: 3)
        day["closedAt"] = now
        day.removeValue(forKey: "closeStep")
    }

    /// Where Close the day opens: the step you stopped at, or the start.
    static func resumeStep(_ day: [String: Any]) -> Int {
        guard day["closedAt"] == nil, let step = day["closeStep"] as? Int else { return 1 }
        return min(3, max(1, step))
    }
}

/// The task sheet: a name and a pillar are enough; area is optional and length starts at 30.
enum TaskDraft {
    static let defaultMinutes = 30

    static func ready(name: String, pillar: String?) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pillar != nil
    }
}
