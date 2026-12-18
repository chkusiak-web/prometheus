import XCTest

/// Planner timeline math: 15-minute snap, cascades, pinned events, stretch and wind-down.
final class PlanMathTests: XCTestCase {
    private func block(_ id: String, _ start: Int?, _ len: Int, fixed: Bool = false, done: Bool = false) -> [String: Any] {
        var b: [String: Any] = ["id": id, "name": id, "len": len, "done": done]
        if let start { b["start"] = start }
        if fixed { b["event"] = true }
        return b
    }

    private func starts(_ blocks: [[String: Any]]) -> [String: Int] {
        var out: [String: Int] = [:]
        for b in blocks { if let id = b["id"] as? String, let s = b["start"] as? Int { out[id] = s } }
        return out
    }

    func testSnapRoundsToNearestQuarterHour() {
        XCTAssertEqual(PlanMath.snap(7 * 60 + 7), 7 * 60)
        XCTAssertEqual(PlanMath.snap(7 * 60 + 8), 7 * 60 + 15)
        XCTAssertEqual(PlanMath.snap(-6.0), 0)
        XCTAssertEqual(PlanMath.dragStart(from: 480, movedBy: 22, length: 30, in: 420...1380), 495)
        XCTAssertEqual(PlanMath.dragStart(from: 480, movedBy: -200, length: 30, in: 420...1380), 420)
        XCTAssertEqual(PlanMath.dragStart(from: 1320, movedBy: 300, length: 60, in: 420...1380), 1320)
        XCTAssertEqual(PlanMath.dragLength(from: 30, movedBy: -40), 15)
        XCTAssertEqual(PlanMath.dragLength(from: 30, movedBy: 20), 45)
        XCTAssertEqual(PlanMath.dragLength(from: 300, movedBy: 600), 360)
    }

    func testMovePushesLaterBlocksInACascade() {
        var plan = [block("a", 420, 60), block("b", 540, 30), block("c", 570, 30), block("d", 720, 30)]
        PlanMath.move(&plan, id: "a", to: 510)   // 8:30–9:30 now covers b and c
        XCTAssertEqual(starts(plan), ["a": 510, "b": 570, "c": 600, "d": 720])
    }

    func testMoveIntoTheMiddleOfABlockLandsAfterIt() {
        var plan = [block("a", 420, 30), block("b", 540, 60)]
        PlanMath.move(&plan, id: "a", to: 560)
        XCTAssertEqual(starts(plan), ["a": 600, "b": 540])
    }

    func testFixedEventsNeverMoveAndTheCascadeJumpsThem() {
        var plan = [block("a", 480, 30), block("b", 510, 30), block("cal", 540, 60, fixed: true), block("c", 600, 30)]
        PlanMath.resize(&plan, id: "a", to: 60)  // a now ends 9:00, b must go, but 9–10 is the calendar
        XCTAssertEqual(starts(plan), ["a": 480, "b": 600, "cal": 540, "c": 630])
        PlanMath.move(&plan, id: "cal", to: 420)
        XCTAssertEqual(starts(plan)["cal"], 540, "a calendar event keeps its time")
        PlanMath.move(&plan, id: "c", to: 555)
        XCTAssertEqual(starts(plan)["c"], 600, "dropped on the event, it goes after it")
    }

    func testDoneBlocksStayPut() {
        var plan = [block("a", 480, 30), block("done", 510, 30, done: true), block("b", 540, 30)]
        PlanMath.resize(&plan, id: "a", to: 45)
        XCTAssertEqual(plan.first { $0["id"] as? String == "a" }?["len"] as? Int, 30, "can't extend into a done block")
        XCTAssertEqual(starts(plan), ["a": 480, "done": 510, "b": 540])
    }

    func testADoneBlockCanBeDraggedItself() {
        var plan = [block("done", 480, 30, done: true), block("b", 540, 30)]
        PlanMath.move(&plan, id: "done", to: 540)
        XCTAssertEqual(starts(plan), ["done": 540, "b": 570], "it moves, and pushes b along")
        PlanMath.resize(&plan, id: "done", to: 45)
        XCTAssertEqual(starts(plan), ["done": 540, "b": 585])
    }

    func testResizeSnapsAndKeepsAQuarterHourMinimum() {
        var plan = [block("a", 480, 30), block("b", 510, 30)]
        PlanMath.resize(&plan, id: "a", to: 5)
        XCTAssertEqual(plan[0]["len"] as? Int, 15)
        PlanMath.resize(&plan, id: "a", to: 52)
        XCTAssertEqual(plan[0]["len"] as? Int, 45)
        XCTAssertEqual(starts(plan)["b"], 525)
    }

    func testStretchToNextEvent() {
        var plan = [block("a", 480, 30), block("b", 600, 30)]
        XCTAssertTrue(PlanMath.stretchToNext(&plan, id: "a"))
        XCTAssertEqual(plan[0]["len"] as? Int, 120)
        XCTAssertFalse(PlanMath.stretchToNext(&plan, id: "a"), "already touching the next block")
        XCTAssertFalse(PlanMath.stretchToNext(&plan, id: "b"), "nothing after it to reach")
        var long = [block("a", 480, 30), block("b", 1200, 30)]
        XCTAssertTrue(PlanMath.stretchToNext(&long, id: "a"))
        XCTAssertEqual(long[0]["len"] as? Int, 360, "capped at 6 h")
    }

    func testOverflowPastWindDown() {
        var plan = [block("a", 1200, 60), block("b", 1260, 60), block("cal", 1290, 60, fixed: true), block("u", nil, 30)]
        XCTAssertEqual(PlanMath.overflow(plan), [])
        PlanMath.resize(&plan, id: "a", to: 90)
        XCTAssertEqual(starts(plan)["b"], 1350)
        XCTAssertEqual(PlanMath.overflow(plan), ["b"], "calendar events past 10 PM aren't yours to move")
    }

    func testNextSlotIsTheNextFreeQuarterHour() {
        let plan = [block("a", 420, 60), block("b", 495, 30)]
        XCTAssertEqual(PlanMath.nextSlot(in: plan), 480)
        XCTAssertEqual(PlanMath.nextSlot(in: plan, skipped: [480]), 525, "left open: on to the next gap")
        XCTAssertNil(PlanMath.nextSlot(in: [], from: PlanMath.windDown), "nothing after wind-down")
    }

    // MARK: Carry unfinished

    func testCarryTakesOnlyWhatIsAlreadyOverOrUntimed() {
        let today = [block("read", 600, 30), block("walk", 780, 30), block("call", 1200, 30),
                     block("done", 480, 30, done: true), block("cal", 540, 60, fixed: true), block("untimed", nil, 15)]
        // Planning tomorrow at noon: the 10 AM read is over; the 1 PM walk and 8 PM call are still to come.
        XCTAssertEqual(Set(PlanMath.carryable(today, now: 720).compactMap(PlanMath.id)), ["read", "untimed"])
        // Closing the day at 9 PM: the call is over too.
        XCTAssertEqual(Set(PlanMath.carryable(today, now: 1260).compactMap(PlanMath.id)), ["read", "walk", "call", "untimed"])
    }

    func testACarriedTaskKeepsItsIdAndIsTagged() {
        var old = block("read", 600, 30)
        old["area"] = "Reading"
        let carried = PlanMath.carried(old, start: 540)
        XCTAssertEqual(PlanMath.id(carried), "read")
        XCTAssertEqual(PlanMath.start(carried), 540)
        XCTAssertEqual(carried["carried"] as? Bool, true)
        XCTAssertEqual(carried["area"] as? String, "Reading")
    }

    func testCarriedTasksTapInWithoutOverlaps() {
        var plan = [block("work", 420, 180), block("run", 630, 45)]
        for task in [block("read", 600, 30), block("gym", 1080, 60), block("untimed", nil, 15)] {
            let at = TaskStack.freeSlot(in: plan, length: PlanMath.length(task), from: 420)!
            plan.append(PlanMath.carried(task, start: at))
        }
        XCTAssertEqual(starts(plan), ["work": 420, "run": 630, "read": 600, "gym": 675, "untimed": 735])
        let timed = plan.compactMap { b in PlanMath.start(b).map { ($0, $0 + PlanMath.length(b)) } }.sorted { $0.0 < $1.0 }
        for (a, b) in zip(timed, timed.dropFirst()) { XCTAssertLessThanOrEqual(a.1, b.0, "no overlaps") }
    }

    func testLockingInMovesCarriedTasksOffToday() {
        let today = [block("read", 600, 30), block("gym", 1080, 60), block("done", 480, 30, done: true)]
        let left = PlanMath.leavingCarried(today, plan: [PlanMath.carried(today[0], start: 420)])
        XCTAssertEqual(left.compactMap(PlanMath.id), ["gym", "done"], "only what landed on tomorrow leaves today")
    }

    // MARK: Move

    func testMovePicksAreFreeTimesThatFit() {
        let day = [block("a", 780, 60), block("b", 1080, 30)]
        XCTAssertEqual(PlanMath.picks(in: day, length: 30, today: true, from: 705, same: 540),
                       [.init(name: "Next free", start: 705), .init(name: "After lunch", start: 840), .init(name: "Evening", start: 1110)])
        XCTAssertEqual(PlanMath.picks(in: day, length: 30, today: false, from: 420, same: 540),
                       [.init(name: "First free", start: 420), .init(name: "Same time", start: 540), .init(name: "Evening", start: 1110)])
        XCTAssertEqual(PlanMath.picks(in: day, length: 30, today: true, from: 900, same: 540).map(\.name), ["Next free", "Evening"],
                       "after lunch is over")
        XCTAssertEqual(PlanMath.picks(in: day, length: 30, today: false, from: 420, same: 795).map(\.name), ["First free", "Evening"],
                       "its own time is taken")
        XCTAssertEqual(PlanMath.picks(in: [], length: 30, today: true, from: 1320, same: nil), [], "past wind-down")
    }
}
