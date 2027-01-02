import XCTest

/// Today's cards and the planner: order, overlaps, waiting tasks, bedtime and Undo.
final class DayPlanTests: XCTestCase {
    private let today = "2027-01-04", tomorrow = "2027-01-05"

    private func block(_ id: String, _ start: Int?, _ len: Int = 30, pillar: String = "todo", done: Bool = false, _ extra: [String: Any] = [:]) -> [String: Any] {
        var b: [String: Any] = ["id": id, "name": id, "pillar": pillar, "len": len, "done": done]
        if let start { b["start"] = start }
        return b.merging(extra) { $1 }
    }

    private func root(today a: [[String: Any]] = [], tomorrow b: [[String: Any]] = [], stack: [[String: Any]] = []) -> [String: Any] {
        ["days": [today: ["blocks": a, "rating": 4], tomorrow: ["blocks": b]], "stack": stack]
    }

    private func ids(_ blocks: [[String: Any]]) -> [String] { blocks.compactMap(PlanMath.id) }
    private func start(_ id: String, _ root: [String: Any], _ day: String) -> Int? {
        DayPlan.blocks(root, day).first { PlanMath.id($0) == id }.flatMap(PlanMath.start)
    }
    private func waiting(_ root: [String: Any], _ day: String, now: Int = 600) -> [String] {
        DayPlan.waiting(root, planning: day, today: today, now: now).map(\.id)
    }

    // MARK: Cards

    func testNextTaskIsOnTopAndPassedOnesGoLast() {
        let blocks = [block("late", 480), block("any", nil), block("now", 590, 60), block("done", 700, done: true), block("next", 900)]
        XCTAssertEqual(ids(DayPlan.order(blocks, now: 600)), ["now", "next", "any", "late"])
        XCTAssertEqual(ids(DayPlan.order(blocks, now: 1300)), ["any", "late", "now", "next"])
    }

    // MARK: Overlaps

    func testTasksThatShareATimeSitSideBySide() {
        let lanes = DayPlan.lanes([block("a", 600, 90), block("b", 630, 30), block("c", 660, 30), block("alone", 690, 30), block("any", nil)])
        XCTAssertEqual(lanes["a"], .init(index: 0, count: 2))
        XCTAssertEqual(lanes["b"], .init(index: 1, count: 2))
        XCTAssertEqual(lanes["c"], .init(index: 1, count: 2), "b is over, so c takes its lane")
        XCTAssertEqual(lanes["alone"], .init(index: 0, count: 1), "touching isn't sharing")
        XCTAssertNil(lanes["any"])
    }

    func testSharingNamesTheOtherOpenTasks() {
        let blocks = [block("a", 600, 60), block("b", 660, 30), block("done", 600, 60, done: true)]
        XCTAssertEqual(DayPlan.sharing(630, 30, in: blocks, except: nil), ["a"])
        XCTAssertEqual(DayPlan.sharing(630, 45, in: blocks, except: "a"), ["b"])
        XCTAssertEqual(DayPlan.sharing(690, 30, in: blocks, except: nil), [])
    }

    func testFreeSlotSkipsTasksAndStopsAtTheLimit() {
        let blocks = [block("a", 540, 60), block("b", 615, 60)]
        XCTAssertEqual(DayPlan.freeSlot(in: blocks, length: 15, from: 532, limit: 1320), 600)
        XCTAssertEqual(DayPlan.freeSlot(in: blocks, length: 30, from: 540, limit: 1320), 675)
        XCTAssertNil(DayPlan.freeSlot(in: blocks, length: 30, from: 540, limit: 690))
    }

    // MARK: Waiting tasks

    func testASavedTaskIsPlacedAndPutBack() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Read", pillar: "mind", source: .mind(area: "Reading"), minutes: 45, id: "s")
        var data = root(tomorrow: [block("gym", 1080, 60, pillar: "body")], stack: stack)
        XCTAssertEqual(waiting(data, tomorrow), ["s"])
        XCTAssertTrue(DayPlan.place(&data, id: "s", on: tomorrow, today: today, at: 1080))
        XCTAssertEqual(start("s", data, tomorrow), 1080)
        XCTAssertEqual(start("gym", data, tomorrow), 1080, "nothing gets pushed")
        XCTAssertTrue(TaskStack.items(data).isEmpty)
        DayPlan.takeOff(&data, id: "s", from: tomorrow, today: today)
        XCTAssertEqual(waiting(data, tomorrow), ["s"])
        let back = TaskStack.items(data)[0]
        XCTAssertEqual(TaskStack.minutes(back), 45)
        XCTAssertEqual(TaskStack.Source(back["source"]), .mind(area: "Reading"))
        XCTAssertFalse(DayPlan.place(&data, id: "gone", on: tomorrow, today: today, at: 600))
    }

    func testTodaysLeftoversGoToTomorrowAndBack() {
        var data = root(today: [block("missed", 480), block("later", 900), block("any", nil), block("done", 500, done: true)])
        XCTAssertEqual(Set(waiting(data, tomorrow)), ["missed", "any"])
        XCTAssertEqual(Set(waiting(data, tomorrow, now: 22 * 60)), ["missed", "any", "later"], "closing the day offers everything")
        DayPlan.place(&data, id: "missed", on: tomorrow, today: today, at: 600)
        XCTAssertEqual(Set(ids(DayPlan.blocks(data, today))), ["later", "any", "done"])
        XCTAssertEqual(start("missed", data, tomorrow), 600)
        DayPlan.takeOff(&data, id: "missed", from: tomorrow, today: today)
        XCTAssertEqual(start("missed", data, today), 480, "back at its old time")
        XCTAssertNil(DayPlan.blocks(data, today).first { PlanMath.id($0) == "missed" }?["carried"])
        XCTAssertEqual((data["days"] as? [String: [String: Any]])?[today]?["rating"] as? Int, 4, "the rest of the day is untouched")
    }

    func testOnTodayATakenOffTaskBecomesAnytime() {
        var data = root(today: [block("a", 900), block("past", 480)])
        XCTAssertEqual(waiting(data, today), ["past"])
        DayPlan.takeOff(&data, id: "a", from: today, today: today)
        XCTAssertNil(start("a", data, today))
        XCTAssertEqual(Set(waiting(data, today)), ["a", "past"])
        DayPlan.place(&data, id: "a", on: today, today: today, at: 1000)
        XCTAssertEqual(start("a", data, today), 1000)
        XCTAssertEqual(DayPlan.blocks(data, today).count, 2)
    }

    func testCalendarEventsStayPut() {
        var data = root(tomorrow: [block("cal", 600, 60, ["event": true])])
        DayPlan.takeOff(&data, id: "cal", from: tomorrow, today: today)
        XCTAssertEqual(start("cal", data, tomorrow), 600)
        var draft = DayPlan.Draft(DayPlan.blocks(data, tomorrow)[0])
        draft.start = 900
        XCTAssertEqual(PlanMath.start(draft.applied(to: DayPlan.blocks(data, tomorrow)[0])), 600)
    }

    func testACalendarEventWithoutAnIdCanBeRenamedOnce() {
        let event: [String: Any] = ["name": "Dentist", "event": true, "start": 600, "len": 60]
        var data = root(tomorrow: [event, block("a", 700), block("any", nil)])
        XCTAssertEqual(DayPlan.planned(DayPlan.blocks(data, tomorrow)).count, 1, "events and anytime tasks aren't planned time")
        var draft = DayPlan.Draft(event)
        draft.name = "Dr. Lee"
        DayPlan.put(draft.applied(to: event), on: tomorrow, in: &data)
        XCTAssertEqual(DayPlan.blocks(data, tomorrow).filter(PlanMath.isFixed).compactMap { $0["name"] as? String }, ["Dr. Lee"])
    }

    // MARK: Adding and editing

    func testADraftKeepsWhatATaskCountsToward() {
        let old = block("a", 600, 30, pillar: "mind", ["area": "Reading", "goalId": "g"])
        var draft = DayPlan.Draft(old)
        draft.name = "  Read more "
        draft.length = 60
        var new = draft.applied(to: old)
        XCTAssertEqual(new["name"] as? String, "Read more")
        XCTAssertEqual(new["area"] as? String, "Reading")
        XCTAssertEqual(PlanMath.length(new), 60)
        draft.pillar = "soul"; draft.tag = nil; draft.start = nil
        new = draft.applied(to: old)
        XCTAssertNil(new["area"])
        XCTAssertNil(new["start"])
        XCTAssertEqual(new["goalId"] as? String, "g")
    }

    func testDoItTomorrowKeepsTheTimeWhenItsFree() {
        var data = root(today: [block("a", 600), block("b", 700)], tomorrow: [block("busy", 690, 60)])
        DayPlan.toTomorrow(block("a", 600), today: today, tomorrow: tomorrow, in: &data)
        XCTAssertEqual(start("a", data, tomorrow), 600)
        DayPlan.toTomorrow(block("b", 700), today: today, tomorrow: tomorrow, in: &data)
        XCTAssertEqual(start("b", data, tomorrow), 540, "taken, so the first free slot from 9")
        XCTAssertEqual(DayPlan.blocks(data, today).count, 0)
    }

    func testAQuestIsReplacedAndNeverOnTheLine() {
        var data = root(tomorrow: [block("timed", 600, 30, pillar: "soul", ["trait": "Courage"])])
        DayPlan.setQuest(("Call someone", "Connection"), on: tomorrow, in: &data)
        DayPlan.setQuest(("Say it", "Courage"), on: tomorrow, in: &data)
        XCTAssertEqual(DayPlan.blocks(data, tomorrow).filter(DayPlan.isQuest).compactMap { $0["name"] as? String }, ["Say it"])
        XCTAssertEqual(waiting(data, tomorrow), [])
        DayPlan.setQuest(nil, on: tomorrow, in: &data)
        XCTAssertEqual(ids(DayPlan.blocks(data, tomorrow)), ["timed"])
    }

    func testUndoPutsDaysAndSavedTasksBack() {
        var stack: [[String: Any]] = []
        TaskStack.add(&stack, label: "Bike", pillar: "todo", source: .custom, minutes: 60, id: "s")
        var data = root(today: [block("a", 600)], stack: stack)
        let before = DayPlan.Snapshot(data, days: [today, tomorrow])
        DayPlan.place(&data, id: "s", on: today, today: today, at: 700)
        DayPlan.remove("a", from: today, in: &data)
        data["weights"] = [today: 180.0]
        before.restore(&data)
        XCTAssertEqual(ids(DayPlan.blocks(data, today)), ["a"])
        XCTAssertEqual(TaskStack.items(data).count, 1)
        XCTAssertNotNil(data["weights"], "only tasks are undone")
    }

    // MARK: Bedtime

    func testBedtimeSetsWhenTheDayWindsDown() {
        XCTAssertEqual(DayPlan.windDown([:]), 22 * 60)
        XCTAssertEqual(DayPlan.windDown(["bedtime": 21 * 60 + 30]), 20 * 60 + 30)
        XCTAssertEqual(DayPlan.windDown(["bedtime": 30]), 1440 - 30, "half past midnight")
    }
}
