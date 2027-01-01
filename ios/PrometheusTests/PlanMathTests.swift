import XCTest

/// Quarter-hour steps, and what an unfinished task keeps when it is carried over.
final class PlanMathTests: XCTestCase {
    private func block(_ id: String, _ start: Int?, _ len: Int, fixed: Bool = false, done: Bool = false) -> [String: Any] {
        var b: [String: Any] = ["id": id, "name": id, "len": len, "done": done]
        if let start { b["start"] = start }
        if fixed { b["event"] = true }
        return b
    }

    func testSnapRoundsToNearestQuarterHour() {
        XCTAssertEqual(PlanMath.snap(7 * 60 + 7), 7 * 60)
        XCTAssertEqual(PlanMath.snap(7 * 60 + 8), 7 * 60 + 15)
        XCTAssertEqual(PlanMath.snap(-6.0), 0)
        XCTAssertEqual(PlanMath.dragLength(from: 30, movedBy: -40), 15)
        XCTAssertEqual(PlanMath.dragLength(from: 30, movedBy: 20), 45)
        XCTAssertEqual(PlanMath.dragLength(from: 300, movedBy: 600), 360)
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
}
