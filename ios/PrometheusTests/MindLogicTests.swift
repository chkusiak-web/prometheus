import XCTest

final class MindLogicTests: XCTestCase {
    func testOnlyFinishedTasksInTheAreaCount() {
        let blocks: [[String: Any]] = [["area": "Reading", "done": true], ["area": "Reading", "done": false],
                                       ["area": "Music", "done": true], ["done": true]]
        XCTAssertEqual(MindLogic.count("Reading", in: blocks), 1)
        XCTAssertEqual(MindLogic.count("Design", in: blocks), 0)
    }

    func testFillStopsAtTheRim() {
        XCTAssertEqual(MindLogic.fill(0, of: 4), 0)
        XCTAssertEqual(MindLogic.fill(1, of: 4), 0.5)
        XCTAssertEqual(MindLogic.fill(9, of: 4), 1)
        XCTAssertEqual(MindLogic.fill(0, of: 0), 0)
    }

    func testStressComesBeforeDrive() {
        XCTAssertEqual(MindLogic.help(stress: 5, drive: 1), "Stress")
        XCTAssertEqual(MindLogic.help(stress: 2, drive: 1), "Drive")
        XCTAssertEqual(MindLogic.help(stress: 3, drive: 5), "Stability")
        XCTAssertNil(MindLogic.help(stress: 3, drive: 3))
    }

    func testMostUsedWordsComeFirstAndTiesKeepTheirOrder() {
        XCTAssertEqual(MindLogic.mostUsed(["A", "B", "C", "D"], counts: ["C": 2, "D": 1]), ["C", "D", "A", "B"])
    }

    func testABlankPageIsEmpty() {
        XCTAssertEqual(MindLogic.page(" \n "), "")
        XCTAssertEqual(MindLogic.page(" Hi \n"), "Hi")
    }
}

final class SoulLogicTests: XCTestCase {
    private func quest(_ name: String, id: String? = nil) -> SoulLogic.Quest { .init(id: id, name: name, trait: "Order", minutes: 15) }

    func testReachIsMeasuredAgainstTheStrongestTrait() {
        XCTAssertEqual(SoulLogic.reach([2, 0, 1]), [1, 0, 0.5])
        XCTAssertEqual(SoulLogic.reach([0, 0]), [])
    }

    func testPlannedQuestsComeBeforeIdeasAndSkippingGoesAround() {
        let planned = [quest("Plan", id: "1")], ideas = [quest("A"), quest("B")]
        XCTAssertEqual((0...3).map { SoulLogic.pick(planned: planned, ideas: ideas, anyDone: false, skips: $0)?.name }, ["Plan", "A", "B", "Plan"])
    }

    func testTrainsYourWeakSpotsAndTheLeastLivedFirst() {
        let traits = ["Order", "Courage", "Learning", "Presence"]
        let order = { (weak: Set<String>, lived: [String: Int], trained: [String: Int], day: Int) in
            SoulLogic.training(traits, weak: weak, lived: lived, trained: trained, day: day)
        }
        // Order was never lived, but it isn't a weak spot.
        XCTAssertEqual(order(["Courage", "Presence"], ["Courage": 3, "Presence": 1], [:], 0), ["Presence", "Courage"])
        XCTAssertEqual(order(["Courage", "Presence"], ["Courage": 1, "Presence": 1], ["Courage": 1], 0), ["Presence", "Courage"])
        // Even ones take turns by day.
        XCTAssertEqual(order(["Courage", "Presence"], [:], [:], 0).first, "Courage")
        XCTAssertEqual(order(["Courage", "Presence"], [:], [:], 2).first, "Presence")
        // Nothing picked: the one least in your triangles.
        XCTAssertEqual(order([], ["Order": 2, "Courage": 1, "Presence": 4], [:], 0).first, "Learning")
        XCTAssertEqual(SoulLogic.deal([["a", "b", "c"], ["x"], ["p", "q"]]), ["a", "x", "p", "b", "q", "c"])
    }

    func testRestsOnceDoneUntilAskedForAnother() {
        XCTAssertNil(SoulLogic.pick(planned: [], ideas: [quest("A")], anyDone: true, skips: 0))
        XCTAssertEqual(SoulLogic.pick(planned: [], ideas: [quest("A")], anyDone: true, skips: 1)?.name, "A")
        XCTAssertEqual(SoulLogic.pick(planned: [quest("P", id: "1")], ideas: [], anyDone: true, skips: 0)?.name, "P")
        XCTAssertNil(SoulLogic.pick(planned: [], ideas: [], anyDone: false, skips: 2))
    }
}
