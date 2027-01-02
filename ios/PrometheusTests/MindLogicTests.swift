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

    func testStarIsRoundWhenBalancedAndBiggerWithBests() {
        // Four days fit all twelve traits once.
        for (level, size) in [(1.0, 1 / 3.0), (2, 2 / 3.0), (3, 1)] {
            for reach in SoulLogic.reach(Array(repeating: level, count: 12), days: 4) { XCTAssertEqual(reach, size, accuracy: 0.001) }
        }
        // The same three every day stick out, and stop at the rim.
        XCTAssertEqual(SoulLogic.reach([12, 12, 12] + Array(repeating: 0, count: 9), days: 4), [1, 1, 1] + Array(repeating: 0, count: 9))
        // One day doesn't fill the sky, and nothing logged draws nothing.
        XCTAssertEqual(SoulLogic.reach([3, 1, 2] + Array(repeating: 0, count: 9), days: 1)[1], 1 / 3.0, accuracy: 0.001)
        XCTAssertEqual(SoulLogic.reach(Array(repeating: 0, count: 12), days: 0), [])
    }

    func testTrianglesRateThreeTraitsGoodBetterBest() {
        var traits = ["Order", "Courage", "Order", "Mastery", "Order"].reduce([:]) { Triangle.tap($1, in: $0) }
        XCTAssertEqual(traits, ["Order": 3, "Courage": 1, "Mastery": 1])
        traits = Triangle.tap("Presence", in: traits)
        XCTAssertNil(traits["Presence"])
        traits = Triangle.tap("Order", in: traits)
        XCTAssertNil(traits["Order"])
        // Older triangles without ratings were good.
        XCTAssertEqual(Triangle.read(["triangle": ["Order"]]), ["Order": 1])
        XCTAssertEqual(Triangle.read(nil), [:])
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
