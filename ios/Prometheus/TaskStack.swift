import Foundation

/// The Task Stack: a day-free inbox of tasks. Any task row can add to it; a task leaves it when
/// it's placed on a day (it becomes a block with the same id) or deleted.
///
/// Stored as a top-level `stack` array in the backup, so it travels with export and import:
/// `{id, label, pillar, source: {kind, tag?, value?}, minutes, createdAt}`.
/// `kind` is mind, soul, goal, workout or custom; `tag`/`value` are copied onto the block when
/// it's placed (`area`, `trait`, `bodyType` or `goalId`), so a placed task counts like any other.
enum TaskStack {
    static let key = "stack"

    struct Source: Equatable {
        var kind: String
        var tag: String? = nil
        var value: String? = nil

        static let custom = Source(kind: "custom")
        /// A task you wrote yourself, tagged with its area, trait or body type so it counts like the rest.
        static func own(pillar: String, sub: String?) -> Source {
            let tag = ["mind": "area", "soul": "trait", "body": "bodyType"][pillar]
            return sub == nil || tag == nil ? custom : Source(kind: "custom", tag: tag, value: sub)
        }
        static func mind(area: String) -> Source { Source(kind: "mind", tag: "area", value: area) }
        static func soul(trait: String) -> Source { Source(kind: "soul", tag: "trait", value: trait) }
        static func goal(id: String) -> Source { Source(kind: "goal", tag: "goalId", value: id) }
        static func workout(session: Int) -> Source { Source(kind: "workout", value: String(session)) }

        var dictionary: [String: Any] {
            var out: [String: Any] = ["kind": kind]
            if let tag { out["tag"] = tag }
            if let value { out["value"] = value }
            return out
        }

        init(kind: String, tag: String? = nil, value: String? = nil) {
            self.kind = kind
            self.tag = tag
            self.value = value
        }

        init(_ raw: Any?) {
            let raw = raw as? [String: Any] ?? [:]
            kind = raw["kind"] as? String ?? "custom"
            tag = raw["tag"] as? String
            value = raw["value"] as? String
        }
    }

    static let bodyTypes = ["Strength", "Cardio", "Recovery"]

    enum AddResult: Equatable { case added(String), duplicate }

    static func items(_ root: [String: Any]) -> [[String: Any]] { root[key] as? [[String: Any]] ?? [] }
    static func id(_ item: [String: Any]) -> String? { item["id"] as? String }
    static func label(_ item: [String: Any]) -> String { item["label"] as? String ?? "Task" }
    static func minutes(_ item: [String: Any]) -> Int {
        min(PlanMath.maxLength, max(PlanMath.minLength, item["minutes"] as? Int ?? 30))
    }

    /// Adds a task unless the same one (same source and label) is already waiting.
    /// Tasks you write yourself are never treated as duplicates.
    @discardableResult
    static func add(_ stack: inout [[String: Any]], label: String, pillar: String, source: Source,
                    minutes: Int?, now: Date = Date(), id: String = UUID().uuidString) -> AddResult {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return .duplicate }
        if source.kind != "custom", stack.contains(where: { Source($0["source"]) == source && Self.label($0) == label }) {
            return .duplicate
        }
        stack.append(["id": id, "label": label, "pillar": pillar, "source": source.dictionary,
                      "minutes": minutes ?? 30, "createdAt": ISO8601DateFormatter().string(from: now)])
        return .added(id)
    }

    /// The stack once a plan is saved: every task that became one of the plan's blocks has left it.
    static func unplaced(_ stack: [[String: Any]], plan: [[String: Any]]) -> [[String: Any]] {
        let placed = Set(plan.compactMap(PlanMath.id))
        return stack.filter { !placed.contains(id($0) ?? "") }
    }

    static func remove(_ stack: inout [[String: Any]], id: String) {
        stack.removeAll { Self.id($0) == id }
    }

    /// The block a stack task becomes. It keeps the task's id, so the stack can tell it was placed.
    static func block(from item: [String: Any], start: Int) -> [String: Any] {
        var block: [String: Any] = ["id": id(item) ?? UUID().uuidString, "name": label(item),
                                    "pillar": item["pillar"] as? String ?? "todo",
                                    "start": start, "len": minutes(item), "done": false]
        let source = Source(item["source"])
        if let tag = source.tag, let value = source.value { block[tag] = value }
        // A training-week session remembers which one it is, so ticking it opens that workout.
        if source.kind == "workout", let session = source.value.flatMap(Int.init) { block["session"] = session }
        return block
    }

    /// First start at or after `from` (rounded up to the quarter hour) where `length` minutes
    /// overlap no timed block. Nil when the day is full.
    static func freeSlot(in blocks: [[String: Any]], length: Int, from: Int) -> Int? {
        let first = (max(0, from) + PlanMath.step - 1) / PlanMath.step * PlanMath.step
        let busy = blocks.compactMap { b in PlanMath.start(b).map { $0 ..< $0 + PlanMath.length(b) } }
        guard first <= PlanMath.lastMinute - length else { return nil }
        return stride(from: first, through: PlanMath.lastMinute - length, by: PlanMath.step).first { s in
            !busy.contains { $0.overlaps(s ..< s + length) }
        }
    }

    /// Takes task `id` off the stack and puts it on the day's blocks: at `minute` (snapped, later
    /// blocks cascade), or in the next free slot from `from`. Returns false, changing nothing,
    /// when the task is gone or the day has no room.
    @discardableResult
    static func place(_ stack: inout [[String: Any]], id: String, into blocks: inout [[String: Any]],
                      at minute: Int? = nil, from: Int = 7 * 60) -> Bool {
        guard let item = stack.first(where: { Self.id($0) == id }) else { return false }
        let length = minutes(item)
        guard let start = minute ?? freeSlot(in: blocks, length: length, from: from) else { return false }
        blocks.append(block(from: item, start: PlanMath.snap(start)))
        PlanMath.move(&blocks, id: id, to: start)
        remove(&stack, id: id)
        return true
    }
}
