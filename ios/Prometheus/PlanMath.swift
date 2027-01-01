import Foundation

/// Reading and measuring the blocks of a day: quarter-hour steps, lengths, and what can be carried over.
///
/// Blocks are the app's stored dictionaries (`id`, `start` and `len` in minutes since midnight).
/// Calendar events are fixed: they keep their time.
enum PlanMath {
    static let step = 15
    static let minLength = 15
    static let maxLength = 360
    /// Latest minute a block may end (4 AM the next morning, the app's day rollover).
    static let lastMinute = 1680

    // MARK: Reading blocks

    static func start(_ block: [String: Any]) -> Int? { block["start"] as? Int }
    static func length(_ block: [String: Any]) -> Int { min(maxLength, max(minLength, block["len"] as? Int ?? 30)) }
    static func end(_ block: [String: Any]) -> Int? { start(block).map { $0 + length(block) } }
    /// A calendar event saved without an id still gets a steady one, so the planner can draw it.
    static func id(_ block: [String: Any]) -> String? {
        if let id = block["id"] as? String { return id }
        guard isFixed(block), let start = start(block) else { return nil }
        return "event-\(start)-\(block["name"] as? String ?? "")"
    }

    /// Calendar events keep their time.
    static func isFixed(_ block: [String: Any]) -> Bool {
        block["event"] as? Bool == true || block["calendar"] != nil || block["calId"] != nil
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

    /// A dragged length: snapped, at least 15 minutes, at most 6 hours.
    static func dragLength(from length: Int, movedBy minutes: Double) -> Int {
        min(maxLength, max(minLength, snap(Double(length) + minutes)))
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

    /// The block an unfinished task becomes on tomorrow's plan: same id, tagged so the plan can say
    /// where it came from, not done.
    static func carried(_ block: [String: Any], start: Int) -> [String: Any] {
        var copy = block
        copy["done"] = false
        copy.removeValue(forKey: "doneAt")
        copy["carried"] = true
        copy["start"] = start
        return copy
    }

    /// Whether `length` minutes from `start` overlap no timed block.
    static func fits(_ start: Int, _ length: Int, in blocks: [[String: Any]]) -> Bool {
        !blocks.contains { other in self.start(other).map { ($0 ..< $0 + self.length(other)).overlaps(start ..< start + length) } ?? false }
    }

    /// Where planning the rest of today starts: now, rounded up to the next quarter hour.
    /// `now` is app minutes (past 1440 after midnight).
    static func planStart(now: Int) -> Int {
        (max(0, now) + step - 1) / step * step
    }
}
