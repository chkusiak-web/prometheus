import Foundation

/// Timeline arithmetic for the day planner: 15-minute snapping, moves and resizes that push
/// later blocks down in a cascade, "stretch to the next event", and the 10 PM wind-down check.
///
/// Blocks are the app's stored dictionaries (`id`, `start` and `len` in minutes since midnight).
/// Calendar events and done blocks are pinned: they never move, and the cascade flows around them.
enum PlanMath {
    static let step = 15
    static let windDown = 22 * 60
    static let minLength = 15
    static let maxLength = 360
    /// Latest minute a block may end (4 AM the next morning, the app's day rollover).
    static let lastMinute = 1680

    // MARK: Reading blocks

    static func start(_ block: [String: Any]) -> Int? { block["start"] as? Int }
    static func length(_ block: [String: Any]) -> Int { min(maxLength, max(minLength, block["len"] as? Int ?? 30)) }
    static func end(_ block: [String: Any]) -> Int? { start(block).map { $0 + length(block) } }
    static func id(_ block: [String: Any]) -> String? { block["id"] as? String }

    /// Calendar events keep their time.
    static func isFixed(_ block: [String: Any]) -> Bool {
        block["event"] as? Bool == true || block["calendar"] != nil || block["calId"] != nil
    }

    /// Fixed events and done blocks: nothing pushes or drags them.
    static func isPinned(_ block: [String: Any]) -> Bool {
        isFixed(block) || block["done"] as? Bool == true
    }

    /// Timed blocks first, by start; untimed ones after, in their order.
    static func sorted(_ blocks: [[String: Any]]) -> [[String: Any]] {
        blocks.enumerated().sorted { a, b in
            let x = start(a.element) ?? Int.max, y = start(b.element) ?? Int.max
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element)
    }

    // MARK: Snapping

    /// Nearest 15-minute mark.
    static func snap(_ minutes: Double) -> Int {
        Int((minutes / Double(step)).rounded()) * step
    }

    static func snap(_ minutes: Int) -> Int { snap(Double(minutes)) }

    /// A dragged start: snapped, and kept inside `range` with room for `length`.
    static func dragStart(from start: Int, movedBy minutes: Double, length: Int, in range: ClosedRange<Int>) -> Int {
        let snapped = snap(Double(start) + minutes)
        return min(max(range.lowerBound, snapped), max(range.lowerBound, range.upperBound - length))
    }

    /// A dragged length: snapped, at least 15 minutes, at most 6 hours.
    static func dragLength(from length: Int, movedBy minutes: Double) -> Int {
        min(maxLength, max(minLength, snap(Double(length) + minutes)))
    }

    // MARK: Edits

    /// First start at or after `start` where `length` minutes clear every pinned block.
    static func clear(_ start: Int, length: Int, of blocks: [[String: Any]], skipping id: String? = nil) -> Int {
        var at = start
        var moved = true
        while moved {
            moved = false
            for block in blocks where isPinned(block) && Self.id(block) != id {
                guard let s = Self.start(block), let e = end(block) else { continue }
                if at < e && at + length > s { at = e; moved = true }
            }
        }
        return at
    }

    /// Pushes later movable blocks that now overlap `id`, each one down to the end of the one
    /// before it (and past any pinned block in the way), until one fits.
    static func cascade(_ blocks: inout [[String: Any]], from id: String) {
        guard let i = blocks.firstIndex(where: { Self.id($0) == id }), let s = start(blocks[i]) else { return }
        var at = s + length(blocks[i])
        let later = blocks.indices
            .filter { $0 != i && !isPinned(blocks[$0]) && (start(blocks[$0]).map { $0 >= s } ?? false) }
            .sorted { start(blocks[$0])! < start(blocks[$1])! }
        for j in later {
            guard let current = start(blocks[j]), current < at else { break }
            let len = length(blocks[j])
            let next = min(lastMinute - len, clear(at, length: len, of: blocks, skipping: Self.id(blocks[j])))
            blocks[j]["start"] = next
            at = next + len
        }
    }

    /// Moves `id` to start at `minute` (snapped). Calendar events don't move; a done block may be
    /// moved itself, though it still stays put when others cascade. Dropped inside another block, it goes after it;
    /// it skips past pinned blocks; later blocks it now overlaps cascade down.
    static func move(_ blocks: inout [[String: Any]], id: String, to minute: Int) {
        guard let i = blocks.firstIndex(where: { Self.id($0) == id }), !isFixed(blocks[i]) else { return }
        let len = length(blocks[i])
        var at = min(max(0, snap(minute)), lastMinute - len)
        for _ in 0..<4 {
            for (j, other) in blocks.enumerated() where j != i && !isPinned(other) {
                if let s = start(other), let e = end(other), s < at && at < e { at = e }
            }
            at = clear(at, length: len, of: blocks, skipping: id)
        }
        blocks[i]["start"] = min(at, lastMinute - len)
        cascade(&blocks, from: id)
        blocks = sorted(blocks)
    }

    /// Sets the length of `id` (any block but a calendar event; snapped, 15 min to 6 h, never into a pinned block) and cascades.
    static func resize(_ blocks: inout [[String: Any]], id: String, to minutes: Int) {
        guard let i = blocks.firstIndex(where: { Self.id($0) == id }), !isFixed(blocks[i]) else { return }
        var len = min(maxLength, max(minLength, snap(minutes)))
        if let s = start(blocks[i]) {
            let wall = blocks.filter { isPinned($0) && Self.id($0) != id }
                .compactMap(start).filter { $0 > s }.min()
            if let wall { len = min(len, max(minLength, wall - s)) }
            len = min(len, lastMinute - s)
        }
        blocks[i]["len"] = len
        cascade(&blocks, from: id)
        blocks = sorted(blocks)
    }

    /// Stretches `id` to reach the next timed block. Returns false when nothing follows it
    /// or it already touches the next one.
    @discardableResult
    static func stretchToNext(_ blocks: inout [[String: Any]], id: String) -> Bool {
        guard let i = blocks.firstIndex(where: { Self.id($0) == id }), !isPinned(blocks[i]),
              let s = start(blocks[i]) else { return false }
        guard let next = blocks.enumerated().filter({ $0.offset != i }).compactMap({ start($0.element) })
            .filter({ $0 > s }).min() else { return false }
        let target = min(maxLength, next - s)
        guard target > length(blocks[i]) else { return false }
        blocks[i]["len"] = target
        return true
    }

    /// Movable timed blocks that run past the 10 PM wind-down.
    static func overflow(_ blocks: [[String: Any]]) -> [String] {
        blocks.filter { !isPinned($0) && (end($0) ?? 0) > windDown }.compactMap(id)
    }

    // MARK: Carrying unfinished tasks to tomorrow

    /// Today's blocks that "Carry unfinished" moves: not done, not calendar events, and either untimed
    /// or already over by `now` (app minutes). Something still to come later today stays on today.
    static func carryable(_ blocks: [[String: Any]], now: Int) -> [[String: Any]] {
        blocks.filter { block in
            guard block["done"] as? Bool != true, !isFixed(block) else { return false }
            return end(block).map { $0 <= now } ?? true
        }
    }

    /// Adds carried blocks to a plan, keeping their ids. A block keeps its time when that slot is free;
    /// otherwise it goes into the first free time from `from` that fits it, never overlapping another
    /// block; untimed (for the tray) only when the day has no room. Blocks already there are skipped.
    static func carry(_ carried: [[String: Any]], into plan: [[String: Any]], from: Int = 7 * 60) -> [[String: Any]] {
        var out = plan
        for block in carried {
            guard let blockID = id(block), !out.contains(where: { id($0) == blockID }) else { continue }
            var copy = block
            copy["done"] = false
            copy.removeValue(forKey: "doneAt")
            let len = length(copy)
            let wanted = start(copy).map { max($0, from) }
            if let wanted, wanted + len <= windDown, fits(wanted, len, in: out) {
                copy["start"] = wanted
            } else if let slot = freeTime(in: out, length: len, from: from) {
                copy["start"] = slot
            } else {
                copy.removeValue(forKey: "start")
            }
            out.append(copy)
        }
        return sorted(out)
    }

    /// Whether `length` minutes from `start` overlap no timed block.
    static func fits(_ start: Int, _ length: Int, in blocks: [[String: Any]]) -> Bool {
        !blocks.contains { other in self.start(other).map { ($0 ..< $0 + self.length(other)).overlaps(start ..< start + length) } ?? false }
    }

    /// First quarter hour at or after `from` where `length` minutes fit before wind-down. Nil when full.
    static func freeTime(in blocks: [[String: Any]], length: Int, from: Int) -> Int? {
        let first = (max(0, from) + step - 1) / step * step
        guard first + length <= windDown else { return nil }
        return stride(from: first, through: windDown - length, by: step).first { fits($0, length, in: blocks) }
    }

    /// Today's blocks once the plan is locked in: the ones carried into it are gone.
    static func leavingCarried(_ today: [[String: Any]], plan: [[String: Any]]) -> [[String: Any]] {
        let planned = Set(plan.compactMap(id))
        return today.filter { block in
            guard let blockID = id(block), planned.contains(blockID) else { return true }
            return block["done"] as? Bool == true
        }
    }

    // MARK: Hero + goals tray

    struct Offer: Equatable {
        let name: String
        let pillar: String
        let length: Int
        var hero = false
        var goalID: String? = nil
    }

    /// What the Hero + goals tray offers: the week's Hero quest, then every long-term goal with its own
    /// pillar and length. A goal with the quest's name is offered once, as the goal. Anything already
    /// in the plan (by name) is left out.
    static func offers(hero: String?, goals: [[String: Any]], planned: [[String: Any]]) -> [Offer] {
        var out: [Offer] = []
        for goal in goals {
            guard let name = (goal["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  !out.contains(where: { $0.name == name }) else { continue }
            out.append(Offer(name: name, pillar: goal["pillar"] as? String ?? "todo",
                             length: min(maxLength, max(minLength, goal["len"] as? Int ?? 30)),
                             hero: name == hero, goalID: goal["id"] as? String))
        }
        if let hero, !hero.isEmpty, !out.contains(where: { $0.name == hero }) {
            out.insert(Offer(name: hero, pillar: "todo", length: 30, hero: true), at: 0)
        } else if let index = out.firstIndex(where: { $0.hero }), index > 0 {
            out.insert(out.remove(at: index), at: 0)
        }
        let used = Set(planned.compactMap { $0["name"] as? String })
        return out.filter { !used.contains($0.name) }
    }

    /// Where planning the rest of today starts: now, rounded up to the next quarter hour.
    /// `now` is app minutes (past 1440 after midnight).
    static func planStart(now: Int) -> Int {
        (max(0, now) + step - 1) / step * step
    }

    /// Next free 30-minute slot from 7 AM, skipping `skipped` starts; where a tapped pill lands.
    static func nextSlot(in blocks: [[String: Any]], from first: Int = 7 * 60, skipped: Set<Int> = []) -> Int? {
        let busy = blocks.compactMap { b in start(b).map { $0 ..< $0 + length(b) } }
        return stride(from: first, through: windDown - 30, by: 30).first { s in
            !skipped.contains(s) && !busy.contains { $0.overlaps(s ..< s + 30) }
        }
    }
}
