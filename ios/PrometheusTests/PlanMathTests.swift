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

    func testNextSlotSkipsBusyAndLeftOpenTimes() {
        let plan = [block("a", 420, 60), block("b", 510, 30)]
        XCTAssertEqual(PlanMath.nextSlot(in: plan), 480)
        XCTAssertEqual(PlanMath.nextSlot(in: plan, skipped: [480]), 540)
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

    func testCarriedTasksGoIntoFreeTimeTomorrowWithoutOverlaps() {
        let carried = [block("read", 600, 30), block("gym", 1080, 60), block("untimed", nil, 15)]
        let tomorrow = [block("run", 1080, 45), block("work", 420, 180)]
        let plan = PlanMath.carry(carried, into: tomorrow)
        XCTAssertEqual(plan.count, 5)
        let at = starts(plan)
        XCTAssertEqual(at["read"], 600, "its slot is free tomorrow, so it keeps it")
        XCTAssertEqual(at["gym"], 630, "6 PM is taken by the run: the first free hour after work and the read")
        XCTAssertEqual(at["untimed"], 690, "an untimed task takes the next free time")
        let timed = plan.compactMap { b in PlanMath.start(b).map { ($0, $0 + PlanMath.length(b)) } }.sorted { $0.0 < $1.0 }
        for (a, b) in zip(timed, timed.dropFirst()) { XCTAssertLessThanOrEqual(a.1, b.0, "no overlaps") }
        XCTAssertEqual(PlanMath.carry(carried, into: plan).count, 5, "carrying twice adds nothing")
    }

    func testLockingInMovesCarriedTasksOffToday() {
        let today = [block("read", 600, 30), block("gym", 1080, 60), block("done", 480, 30, done: true)]
        // The plan kept "read" but "gym" was deleted from it before locking in.
        let plan = PlanMath.carry([today[0]], into: [])
        let left = PlanMath.leavingCarried(today, plan: plan)
        XCTAssertEqual(left.compactMap(PlanMath.id), ["gym", "done"], "only what landed on tomorrow leaves today")
    }

    // MARK: Hero + goals tray

    func testEveryGoalIsOfferedWithItsOwnPillarAndLength() {
        let goals: [[String: Any]] = [["id": "g1", "name": "10,000 steps", "pillar": "body", "len": 60],
                                      ["id": "g2", "name": "Write 500 words", "pillar": "mind", "len": 45]]
        let offers = PlanMath.offers(hero: "Finish a book this week", goals: goals, planned: [])
        XCTAssertEqual(offers.map(\.name), ["Finish a book this week", "10,000 steps", "Write 500 words"])
        XCTAssertEqual(offers[1], PlanMath.Offer(name: "10,000 steps", pillar: "body", length: 60, goalID: "g1"))
        XCTAssertEqual(offers[2].length, 45)
        XCTAssertEqual(offers[2].pillar, "mind")
        // A goal that is also the Hero quest is offered once, first, with the goal's length.
        let same = PlanMath.offers(hero: "10,000 steps", goals: goals, planned: [])
        XCTAssertEqual(same.map(\.name), ["10,000 steps", "Write 500 words"])
        XCTAssertTrue(same[0].hero)
        XCTAssertEqual(same[0].length, 60)
        // Already planned: not offered again.
        XCTAssertEqual(PlanMath.offers(hero: nil, goals: goals, planned: [["name": "10,000 steps"]]).map(\.name), ["Write 500 words"])
    }
}
