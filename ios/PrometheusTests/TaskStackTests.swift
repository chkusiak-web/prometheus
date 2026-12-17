import XCTest

/// The Task Stack: adding, duplicates, placing on a day, removing, and the backup round trip.
final class TaskStackTests: XCTestCase {
    private func block(_ id: String, _ start: Int, _ len: Int, fixed: Bool = false) -> [String: Any] {
        var b: [String: Any] = ["id": id, "name": id, "start": start, "len": len, "done": false]
        if fixed { b["event"] = true }
        return b
    }

    func testAddKeepsTheFieldsAndDefaultsToThirtyMinutes() {
        var stack: [[String: Any]] = []
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let result = TaskStack.add(&stack, label: "  Chinese  ", pillar: "mind", source: .mind(area: "Language"),
                                   minutes: nil, now: now, id: "t1")
        XCTAssertEqual(result, .added("t1"))
        XCTAssertEqual(stack.count, 1)
        XCTAssertEqual(TaskStack.label(stack[0]), "Chinese")
        XCTAssertEqual(stack[0]["pillar"] as? String, "mind")
        XCTAssertEqual(TaskStack.minutes(stack[0]), 30)
        XCTAssertEqual(TaskStack.Source(stack[0]["source"]), .mind(area: "Language"))
        XCTAssertEqual(stack[0]["createdAt"] as? String, ISO8601DateFormatter().string(from: now))
    }

    func testTheSameSourceIsNotAddedTwice() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Run 5K", pillar: "body", source: .goal(id: "g1"), minutes: 45)
        XCTAssertEqual(TaskStack.add(&stack, label: "Run 5K", pillar: "body", source: .goal(id: "g1"), minutes: 45), .duplicate)
        // Another task from the same area is a different task.
        TaskStack.add(&stack, label: "Read 20 pages", pillar: "mind", source: .mind(area: "Reading"), minutes: 30)
        TaskStack.add(&stack, label: "Write 500 words", pillar: "mind", source: .mind(area: "Reading"), minutes: 30)
        XCTAssertEqual(stack.count, 3)
        // Tasks you write yourself can repeat; an empty one is refused.
        TaskStack.add(&stack, label: "Call mum", pillar: "todo", source: .custom, minutes: 15)
        TaskStack.add(&stack, label: "Call mum", pillar: "todo", source: .custom, minutes: 15)
        XCTAssertEqual(TaskStack.add(&stack, label: "   ", pillar: "todo", source: .custom, minutes: 15), .duplicate)
        XCTAssertEqual(stack.count, 5)
    }

    func testPlaceGoesToTheNextFreeSlotAndLeavesTheStack() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Meditate", pillar: "mind", source: .mind(area: "Calm"), minutes: 30, id: "m")
        var day = [block("a", 600, 60), block("b", 660, 15)]
        XCTAssertTrue(TaskStack.place(&stack, id: "m", into: &day, from: 600))
        XCTAssertTrue(stack.isEmpty)
        let placed = day.first { $0["id"] as? String == "m" }
        XCTAssertEqual(placed?["start"] as? Int, 675, "after a (10–11) and b (11–11:15)")
        XCTAssertEqual(placed?["len"] as? Int, 30)
        XCTAssertEqual(placed?["area"] as? String, "Calm", "keeps its source tag, so it counts")
        XCTAssertEqual(placed?["done"] as? Bool, false)
        // Placing again does nothing: it's no longer on the stack.
        XCTAssertFalse(TaskStack.place(&stack, id: "m", into: &day, from: 600))
    }

    func testPlaceAtATimeSnapsAndCascadesButNeverMovesACalendarEvent() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Lift", pillar: "body", source: .workout(session: 3), minutes: 60, id: "w")
        var day = [block("a", 540, 30), block("cal", 600, 60, fixed: true)]
        XCTAssertTrue(TaskStack.place(&stack, id: "w", into: &day, at: 537))
        let starts = Dictionary(uniqueKeysWithValues: day.map { ($0["id"] as! String, $0["start"] as! Int) })
        XCTAssertEqual(starts["w"], 540, "snapped to 9:00")
        XCTAssertEqual(starts["cal"], 600, "the calendar event stays")
        XCTAssertEqual(starts["a"], 660, "a is pushed past the event")
    }

    func testNoRoomLeavesEverythingAsItWas() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Late", pillar: "todo", source: .custom, minutes: 60, id: "x")
        var day = [block("night", 1560, 120)]
        XCTAssertFalse(TaskStack.place(&stack, id: "x", into: &day, from: 1560))
        XCTAssertEqual(stack.count, 1)
        XCTAssertEqual(day.count, 1)
    }

    func testRemove() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "One", pillar: "todo", source: .custom, minutes: 15, id: "1")
        TaskStack.add(&stack, label: "Two", pillar: "todo", source: .custom, minutes: 15, id: "2")
        TaskStack.remove(&stack, id: "1")
        XCTAssertEqual(stack.compactMap(TaskStack.id), ["2"])
    }

    func testBackupRoundTripKeepsTheStack() throws {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Courage quest", pillar: "soul", source: .soul(trait: "Courage"), minutes: 15, id: "s")
        TaskStack.add(&stack, label: "Own task", pillar: "todo", source: .custom, minutes: 60, id: "c")
        let root: [String: Any] = ["v": 1, "days": [String: Any](), TaskStack.key: stack]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = BackupStorage(directory: directory)
        let snapshot = try BackupSnapshot(data: data)
        XCTAssertEqual(snapshot.counts.first { $0.label == "Stack tasks" }?.count, 2)
        try storage.save(snapshot)

        let loaded = try XCTUnwrap(storage.load())
        let back = try XCTUnwrap(JSONSerialization.jsonObject(with: loaded.data) as? [String: Any])
        let items = TaskStack.items(back)
        XCTAssertEqual(items.compactMap(TaskStack.id), ["s", "c"])
        XCTAssertEqual(TaskStack.Source(items[0]["source"]), .soul(trait: "Courage"))
        XCTAssertEqual(TaskStack.minutes(items[1]), 60)
    }

    func testABackupWithABrokenStackIsRefused() throws {
        let root: [String: Any] = ["v": 1, "days": [String: Any](), TaskStack.key: [["label": "no id"]]]
        let data = try JSONSerialization.data(withJSONObject: root)
        XCTAssertThrowsError(try BackupSnapshot(data: data))
    }

    // MARK: Plan today

    func testPlanTodayStartsAtTheNextQuarterHour() {
        XCTAssertEqual(PlanMath.planStart(now: 13 * 60 + 7), 13 * 60 + 15)
        XCTAssertEqual(PlanMath.planStart(now: 13 * 60 + 15), 13 * 60 + 15, "already on a quarter hour")
        XCTAssertEqual(PlanMath.planStart(now: 1440 + 50), 1440 + 60, "after midnight stays in the same app day")
    }

    func testPlacingIntoTodayUsesTheNextFreeSlotAfterNow() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Read", pillar: "mind", source: .mind(area: "Reading"), minutes: 30, id: "r")
        TaskStack.add(&stack, label: "Call", pillar: "todo", source: .custom, minutes: 15, id: "c")
        // A free morning before now, a calendar event right after now, and a done block.
        var today = [block("gym", 7 * 60, 60), block("cal", 13 * 60 + 15, 45, fixed: true)]
        today[0]["done"] = true
        let now = PlanMath.planStart(now: 13 * 60 + 2)   // 1:15 PM
        XCTAssertTrue(TaskStack.place(&stack, id: "r", into: &today, from: now))
        XCTAssertEqual(today.first { $0["id"] as? String == "r" }?["start"] as? Int, 14 * 60,
                       "not in the free morning: the first gap after now, once the event ends")
        XCTAssertEqual(today.first { $0["id"] as? String == "cal" }?["start"] as? Int, 13 * 60 + 15)
        XCTAssertEqual(stack.compactMap(TaskStack.id), ["c"], "the placed task left the stack")
        XCTAssertEqual(TaskStack.freeSlot(in: today, length: 15, from: now), 14 * 60 + 30)
        XCTAssertEqual(PlanMath.nextSlot(in: today, from: now), 14 * 60 + 30, "the marker moves to the next free quarter hour")
    }

    func testSavingAPlanTakesPlacedTasksOffTheStack() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "One", pillar: "todo", source: .custom, minutes: 15, id: "1")
        TaskStack.add(&stack, label: "Two", pillar: "body", source: .workout(session: 1), minutes: 45, id: "2")
        TaskStack.add(&stack, label: "Three", pillar: "mind", source: .mind(area: "Calm"), minutes: 30, id: "3")
        let plan = [block("x", 600, 30), TaskStack.block(from: stack[1], start: 660)]
        XCTAssertEqual(TaskStack.unplaced(stack, plan: plan).compactMap(TaskStack.id), ["1", "3"])
        XCTAssertEqual(TaskStack.unplaced(stack, plan: []).count, 3, "nothing placed, nothing leaves")
    }

    func testYourOwnTaskCountsTowardsItsSubcategory() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Easy jog", pillar: "body", source: .own(pillar: "body", sub: "Cardio"), minutes: 30, id: "j")
        TaskStack.add(&stack, label: "Call mum", pillar: "todo", source: .own(pillar: "todo", sub: nil), minutes: 15, id: "c")
        XCTAssertEqual(TaskStack.block(from: stack[0], start: 600)["bodyType"] as? String, "Cardio")
        XCTAssertEqual(TaskStack.Source(stack[1]["source"]), .custom)
        XCTAssertEqual(TaskStack.Source.own(pillar: "mind", sub: "Narrative").tag, "area")
        XCTAssertEqual(TaskStack.Source.own(pillar: "soul", sub: "Courage").tag, "trait")
    }
}
