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
