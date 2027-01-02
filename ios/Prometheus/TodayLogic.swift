import Foundation

// Rules behind Today, kept apart from how it looks: which blocks are workouts and how
// Close the day keeps its progress.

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

/// Mind's counting and its check-in's rules.
enum MindLogic {
    static func count(_ area: String, in blocks: [[String: Any]]) -> Int {
        blocks.filter { $0["area"] as? String == area && $0["done"] as? Bool == true }.count
    }

    /// How far out a slice is filled. Square root, so one check-off already shows.
    static func fill(_ count: Int, of goal: Int) -> Double {
        (min(1, max(0, Double(count) / Double(max(1, goal))))).squareRoot()
    }

    /// The area a check-in calls for: stress at 4 or 5, or drive at either end.
    static func help(stress: Int, drive: Int) -> String? {
        stress >= 4 ? "Stress" : drive == 1 ? "Drive" : drive == 5 ? "Stability" : nil
    }

    static func mostUsed(_ words: [String], counts: [String: Int]) -> [String] {
        words.enumerated().sorted {
            let a = counts[$0.element, default: 0], b = counts[$1.element, default: 0]
            return a == b ? $0.offset < $1.offset : a > b
        }.map(\.element)
    }

    /// A journal page as it's saved.
    static func page(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: Soul

enum SoulLogic {
    /// A quest on today's plan (it has an id), or an idea for one.
    struct Quest: Equatable {
        var id: String?
        var name: String
        var trait: String?
        var minutes: Int
        var start: Int?
    }

    static func minutes(_ size: String) -> Int { ["S": 15, "M": 30, "L": 60][size] ?? 30 }

    /// How far toward each star the week's shape reaches, against the strongest trait. Empty with nothing to show.
    static func reach(_ scores: [Double]) -> [Double] {
        guard let peak = scores.max(), peak > 0 else { return [] }
        return scores.map { max(0, $0) / peak }
    }

    /// The traits to train, the one that needs it most first. Only your weak spots once you've picked them, otherwise
    /// every trait. `lived` counts how often each was in your daily triangle, `trained` its recent quests; ties rotate by day.
    static func training(_ traits: [String], weak: Set<String>, lived: [String: Int], trained: [String: Int], day: Int) -> [String] {
        let pool = traits.indices.map { traits[($0 + day) % traits.count] }.filter { weak.isEmpty || weak.contains($0) }
        let need = { (trait: String) in lived[trait, default: 0] + trained[trait, default: 0] }
        return pool.enumerated().sorted { (need($0.element), $0.offset) < (need($1.element), $1.offset) }.map(\.element)
    }

    /// One from each list in turn, until they run out.
    static func deal<Item>(_ lists: [[Item]]) -> [Item] {
        (0 ..< (lists.map(\.count).max() ?? 0)).flatMap { round in lists.compactMap { $0.indices.contains(round) ? $0[round] : nil } }
    }

    /// The quest to show. Planned ones come first, then ideas; once today's are done it rests on nil
    /// until you ask for another. Skipping goes around.
    static func pick(planned: [Quest], ideas: [Quest], anyDone: Bool, skips: Int) -> Quest? {
        var options: [Quest?] = planned + ideas
        if planned.isEmpty && anyDone { options.insert(nil, at: 0) }
        return options.isEmpty ? nil : options[skips % options.count]
    }
}

extension SoulLogic.Quest {
    init(block: [String: Any]) {
        self.init(id: PlanMath.id(block), name: block["name"] as? String ?? "Quest", trait: block["trait"] as? String,
                  minutes: block["len"] as? Int ?? 30, start: PlanMath.start(block))
    }
}
