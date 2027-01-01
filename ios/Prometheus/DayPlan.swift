import Foundation

/// The rules behind Today's cards and the planner, working on the saved data and kept apart from
/// how it looks: what comes next, sharing a time, where a waiting task goes, bedtime and Undo.
///
/// Tasks may overlap. Moving or stretching one never pushes another.
enum DayPlan {
    // MARK: Bedtime

    static let defaultBedtime = 23 * 60

    /// Your bedtime in app minutes: a bedtime after midnight counts past 1440.
    static func bedtime(_ root: [String: Any]) -> Int {
        let saved = root["bedtime"] as? Int ?? defaultBedtime
        return min(PlanMath.lastMinute, saved < 12 * 60 ? saved + 1440 : saved)
    }

    /// An hour before bed: the planner stops here and "Close the day" shows up.
    static func windDown(_ root: [String: Any]) -> Int { bedtime(root) - 60 }

    // MARK: Reading a day

    static func blocks(_ root: [String: Any], _ day: String) -> [[String: Any]] {
        (root["days"] as? [String: [String: Any]])?[day]?["blocks"] as? [[String: Any]] ?? []
    }

    static func setBlocks(_ root: inout [String: Any], _ day: String, _ blocks: [[String: Any]]) {
        var days = root["days"] as? [String: [String: Any]] ?? [:]
        days[day, default: [:]]["blocks"] = PlanMath.sorted(blocks)
        root["days"] = days
    }

    static func isDone(_ block: [String: Any]) -> Bool { block["done"] as? Bool == true }

    /// The day's soul quest: an untimed Soul task with a trait. It isn't on the planner's line.
    static func isQuest(_ block: [String: Any]) -> Bool {
        block["pillar"] as? String == "soul" && block["trait"] is String && PlanMath.start(block) == nil
    }

    /// Your own open tasks with a time: what the planner counts.
    static func planned(_ blocks: [[String: Any]]) -> [[String: Any]] {
        blocks.filter { !isDone($0) && !PlanMath.isFixed($0) && PlanMath.start($0) != nil }
    }

    /// Today's open tasks in the order their cards stack: what's on now or still to come, then
    /// anytime tasks, then ones whose time has passed.
    static func order(_ blocks: [[String: Any]], now: Int) -> [[String: Any]] {
        func rank(_ block: [String: Any]) -> Int {
            PlanMath.end(block).map { $0 > now ? 0 : 2 } ?? 1
        }
        let open = PlanMath.sorted(blocks.filter { !isDone($0) })
        return [0, 1, 2].flatMap { group in open.filter { rank($0) == group } }
    }

    // MARK: Sharing a time

    struct Lane: Equatable { var index: Int; var count: Int }

    /// Tasks that share a time sit side by side: each one's lane, and how many lanes its group needs.
    static func lanes(_ blocks: [[String: Any]]) -> [String: Lane] {
        var out: [String: Lane] = [:]
        var group: [String] = [], ends: [Int] = [], groupEnd = Int.min
        func close() {
            for id in group { out[id]?.count = ends.count }
            group = []; ends = []
        }
        for block in PlanMath.sorted(blocks) {
            guard let id = PlanMath.id(block), let start = PlanMath.start(block), let end = PlanMath.end(block) else { continue }
            if start >= groupEnd { close(); groupEnd = Int.min }
            let lane = ends.firstIndex { $0 <= start } ?? ends.count
            if lane == ends.count { ends.append(end) } else { ends[lane] = end }
            out[id] = Lane(index: lane, count: 1)
            group.append(id)
            groupEnd = max(groupEnd, end)
        }
        close()
        return out
    }

    /// Names of the other open tasks that share any time with this stretch.
    static func sharing(_ start: Int, _ length: Int, in blocks: [[String: Any]], except id: String?) -> [String] {
        blocks.filter { other in
            guard let s = PlanMath.start(other), let e = PlanMath.end(other), !isDone(other) else { return false }
            return PlanMath.id(other) != id && s < start + length && start < e
        }.map { $0["name"] as? String ?? "a task" }
    }

    /// The first quarter hour from `from` where `length` minutes are free and end by `limit`.
    static func freeSlot(in blocks: [[String: Any]], length: Int, from: Int, limit: Int) -> Int? {
        let first = PlanMath.planStart(now: from), open = blocks.filter { !isDone($0) }
        guard first + length <= limit else { return nil }
        return stride(from: first, through: limit - length, by: PlanMath.step).first { PlanMath.fits($0, length, in: open) }
    }

    /// Where planning tomorrow looks first for a free slot.
    static let morning = 9 * 60

    // MARK: Waiting tasks

    struct Waiting: Identifiable, Equatable {
        let id: String
        let name: String
        let pillar: String
        let minutes: Int
        /// Left over from today.
        var notDone = false
    }

    /// The row under the planner: the day's own tasks with no time yet, what today left unfinished,
    /// then the saved tasks, newest first.
    static func waiting(_ root: [String: Any], planning day: String, today: String, now: Int) -> [Waiting] {
        func item(_ block: [String: Any], notDone: Bool = false) -> Waiting? {
            PlanMath.id(block).map { Waiting(id: $0, name: block["name"] as? String ?? "Task", pillar: block["pillar"] as? String ?? "todo",
                                             minutes: PlanMath.length(block), notDone: notDone) }
        }
        let open = blocks(root, day).filter { !isDone($0) && !PlanMath.isFixed($0) }
        var out: [Waiting] = []
        if day == today {
            out = open.compactMap { block in
                guard let end = PlanMath.end(block) else { return item(block) }
                return end <= now ? item(block, notDone: true) : nil
            }
        } else {
            out = open.filter { PlanMath.start($0) == nil && !isQuest($0) }.compactMap { item($0) }
            out += leftover(root, today: today, now: now).compactMap { item($0, notDone: true) }
        }
        out += TaskStack.items(root).reversed().compactMap { task in
            TaskStack.id(task).map { Waiting(id: $0, name: TaskStack.label(task), pillar: task["pillar"] as? String ?? "todo",
                                             minutes: TaskStack.minutes(task)) }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }

    /// Today's tasks that could go to tomorrow: untimed or over. Once it's time to close the day, all of them.
    static func leftover(_ root: [String: Any], today: String, now: Int) -> [[String: Any]] {
        PlanMath.carryable(blocks(root, today), now: now >= windDown(root) ? Int.max : now)
    }

    /// Puts a waiting task on the day at `start`. False, changing nothing, when it's gone.
    @discardableResult
    static func place(_ root: inout [String: Any], id: String, on day: String, today: String, at start: Int) -> Bool {
        var plan = blocks(root, day)
        if let i = plan.firstIndex(where: { PlanMath.id($0) == id }) {
            plan[i]["start"] = start
        } else if let old = blocks(root, today).first(where: { PlanMath.id($0) == id }) {
            var carried = PlanMath.carried(old, start: start)
            carried["carriedFrom"] = PlanMath.start(old)
            plan.append(carried)
            setBlocks(&root, today, blocks(root, today).filter { PlanMath.id($0) != id })
        } else if let task = TaskStack.items(root).first(where: { TaskStack.id($0) == id }) {
            plan.append(TaskStack.block(from: task, start: start))
            root[TaskStack.key] = TaskStack.items(root).filter { TaskStack.id($0) != id }
        } else { return false }
        setBlocks(&root, day, plan)
        return true
    }

    /// Takes a task off the day's line and puts it back where it waits: an anytime task today,
    /// today's list if it was carried over, else the saved tasks.
    static func takeOff(_ root: inout [String: Any], id: String, from day: String, today: String) {
        var plan = blocks(root, day)
        guard let i = plan.firstIndex(where: { PlanMath.id($0) == id }), !PlanMath.isFixed(plan[i]) else { return }
        if day == today {
            plan[i].removeValue(forKey: "start")
        } else {
            var block = plan.remove(at: i)
            if block["carried"] as? Bool == true {
                block["start"] = block["carriedFrom"] as? Int
                block.removeValue(forKey: "carried")
                block.removeValue(forKey: "carriedFrom")
                setBlocks(&root, today, blocks(root, today) + [block])
            } else {
                save(block, forLaterIn: &root)
            }
        }
        setBlocks(&root, day, plan)
    }

    /// Adds a block to the saved tasks, keeping its id and what it counts toward.
    static func save(_ block: [String: Any], forLaterIn root: inout [String: Any]) {
        var stack = TaskStack.items(root)
        TaskStack.add(&stack, label: block["name"] as? String ?? "Task", pillar: block["pillar"] as? String ?? "todo",
                      source: source(of: block), minutes: PlanMath.length(block), id: PlanMath.id(block) ?? UUID().uuidString)
        root[TaskStack.key] = stack
    }

    private static func source(of block: [String: Any]) -> TaskStack.Source {
        if let session = block["session"] as? Int { return .workout(session: session) }
        if let goal = block["goalId"] as? String { return .goal(id: goal) }
        for (tag, kind) in [("area", "mind"), ("trait", "soul"), ("bodyType", "custom")] {
            if let value = block[tag] as? String { return .init(kind: kind, tag: tag, value: value) }
        }
        return .custom
    }

    // MARK: Changing one task

    /// What the Add and Edit card holds.
    struct Draft: Equatable {
        var name = ""
        var pillar = "todo"
        /// The Mind area, Soul trait or kind of Body task. Optional.
        var tag: String?
        /// Nil is anytime.
        var start: Int?
        var length = 30

        static let tagKeys = ["mind": "area", "soul": "trait", "body": "bodyType"]

        init() {}
        init(_ block: [String: Any]) {
            name = block["name"] as? String ?? ""
            pillar = block["pillar"] as? String ?? "todo"
            tag = Self.tagKeys[pillar].flatMap { block[$0] as? String }
            start = PlanMath.start(block)
            length = PlanMath.length(block)
        }

        var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

        /// The draft written onto a block. Calendar events keep their time.
        func applied(to block: [String: Any]) -> [String: Any] {
            var block = block
            block["id"] = PlanMath.id(block)
            block["name"] = trimmed
            if block["pillar"] as? String != pillar {
                // The old pillar's area, trait or workout no longer applies.
                for key in ["area", "trait", "bodyType", "session"] { block.removeValue(forKey: key) }
                block["pillar"] = pillar
            }
            if let key = Self.tagKeys[pillar] { block[key] = tag }
            if !PlanMath.isFixed(block) {
                block["start"] = start
                block["len"] = length
            }
            return block
        }

        func newBlock(id: String = UUID().uuidString) -> [String: Any] { applied(to: ["id": id, "done": false]) }
    }

    /// Writes a block onto a day, in place of the one with the same id.
    static func put(_ block: [String: Any], on day: String, in root: inout [String: Any]) {
        setBlocks(&root, day, blocks(root, day).filter { PlanMath.id($0) != PlanMath.id(block) } + [block])
    }

    static func remove(_ id: String, from day: String, in root: inout [String: Any]) {
        setBlocks(&root, day, blocks(root, day).filter { PlanMath.id($0) != id })
    }

    /// Moves today's task to tomorrow: at the same time if that's free, else the first free slot, else anytime.
    static func toTomorrow(_ block: [String: Any], today: String, tomorrow: String, in root: inout [String: Any]) {
        guard let id = PlanMath.id(block) else { return }
        let plan = blocks(root, tomorrow), length = PlanMath.length(block)
        var copy = block
        copy["done"] = false
        copy.removeValue(forKey: "doneAt")
        if let start = PlanMath.start(block), !PlanMath.fits(start, length, in: plan) {
            copy["start"] = freeSlot(in: plan, length: length, from: morning, limit: windDown(root))
        }
        remove(id, from: today, in: &root)
        put(copy, on: tomorrow, in: &root)
    }

    /// Tomorrow's soul quest: replaces the one it had. Nil clears it.
    static func setQuest(_ quest: (name: String, trait: String)?, on day: String, in root: inout [String: Any]) {
        var plan = blocks(root, day).filter { !isQuest($0) || isDone($0) }
        if let quest {
            plan.append(["id": UUID().uuidString, "name": quest.name, "pillar": "soul", "trait": quest.trait, "len": 15, "done": false])
        }
        setBlocks(&root, day, plan)
    }

    // MARK: Undo

    /// The tasks on some days and the saved tasks, as they were before a change.
    struct Snapshot {
        private let days: [String: [[String: Any]]]
        private let stack: Any?

        init(_ root: [String: Any], days: [String]) {
            self.days = Dictionary(uniqueKeysWithValues: Set(days).map { ($0, DayPlan.blocks(root, $0)) })
            stack = root[TaskStack.key]
        }

        func restore(_ root: inout [String: Any]) {
            for (day, blocks) in days { DayPlan.setBlocks(&root, day, blocks) }
            root[TaskStack.key] = stack
        }
    }
}
