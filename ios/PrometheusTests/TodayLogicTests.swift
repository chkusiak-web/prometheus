import XCTest

/// The rules behind Today: workouts tick only once sets are logged,
/// and Close the day keeps its progress.
final class TodayLogicTests: XCTestCase {
    private let names: Set<String> = ["lower b", "upper a", "run", "walk"]

    private func run(_ name: String, session: Int? = nil, blockId: String? = nil, ended: Bool = true) -> NativeRun {
        NativeRun(id: UUID().uuidString, name: name, day: "2026-12-23", startedAt: 0, endedAt: ended ? 1 : nil,
                  ex: [], cur: 0, bodySession: session, blockId: blockId)
    }

    // MARK: 1 · Workouts

    func testWorkoutBlocksAreFoundBySessionTypeOrName() {
        XCTAssertTrue(WorkoutBlocks.isWorkout(["pillar": "body", "name": "Anything", "session": 4], names: names))
        XCTAssertTrue(WorkoutBlocks.isWorkout(["pillar": "body", "name": "Gym", "bodyType": "Strength"], names: names))
        XCTAssertTrue(WorkoutBlocks.isWorkout(["pillar": "body", "name": "Lower B · lighter"], names: names))
        XCTAssertTrue(WorkoutBlocks.isWorkout(["pillar": "body", "name": "run"], names: names))
        // Recovery, other Body tasks and other pillars tick as before.
        XCTAssertFalse(WorkoutBlocks.isWorkout(["pillar": "body", "name": "Stretch", "bodyType": "Recovery"], names: names))
        XCTAssertFalse(WorkoutBlocks.isWorkout(["pillar": "body", "name": "Meal prep"], names: names))
        XCTAssertFalse(WorkoutBlocks.isWorkout(["pillar": "mind", "name": "Run", "session": 4], names: names))
    }

    func testAWorkoutNeedsLoggingUntilAFinishedWorkoutIsLinkedToIt() {
        let block: [String: Any] = ["id": "b1", "pillar": "body", "name": "Upper A", "done": false]
        XCTAssertTrue(WorkoutBlocks.needsLogging(block, finished: [], names: names))
        // An unfinished or unrelated workout doesn't count.
        XCTAssertTrue(WorkoutBlocks.needsLogging(block, finished: [run("Upper A", blockId: "b1", ended: false)], names: names))
        XCTAssertTrue(WorkoutBlocks.needsLogging(block, finished: [run("Upper A", blockId: "b2")], names: names))
        // Logged: a later untick and retick is a plain toggle.
        XCTAssertFalse(WorkoutBlocks.needsLogging(block, finished: [run("Upper A", blockId: "b1")], names: names))
        var done = block
        done["done"] = true
        XCTAssertFalse(WorkoutBlocks.needsLogging(done, finished: [], names: names))
    }

    func testFinishingTicksTheBlockItWasOpenedFrom() {
        let blocks: [[String: Any]] = [
            ["id": "a", "pillar": "body", "name": "Upper A", "done": false],
            ["id": "b", "pillar": "body", "name": "Upper A", "done": false],
        ]
        XCTAssertEqual(WorkoutBlocks.blockToTick(blocks, run: run("Upper A", blockId: "b"), names: names), 1)
    }

    func testFinishingFromBodyTicksThePlannedBlockBySessionThenName() {
        let blocks: [[String: Any]] = [
            ["id": "x", "pillar": "body", "name": "Upper A", "done": true],
            ["id": "y", "pillar": "mind", "name": "Upper A", "done": false],
            ["id": "z", "pillar": "body", "name": "Lower B", "session": 9, "done": false],
            ["id": "w", "pillar": "body", "name": "Upper A · lighter", "done": false],
        ]
        XCTAssertEqual(WorkoutBlocks.blockToTick(blocks, run: run("Something", session: 9), names: names), 2)
        XCTAssertEqual(WorkoutBlocks.blockToTick(blocks, run: run("Upper A"), names: names), 3)
        // Nothing planned: the workout adds its own done block.
        XCTAssertNil(WorkoutBlocks.blockToTick(blocks, run: run("Swim"), names: names))
    }

    func testOlderSavedWorkoutsStillDecode() throws {
        let json = #"{"id":"r","name":"Upper A","day":"2026-12-01","startedAt":0,"endedAt":1,"ex":[],"cur":0}"#
        let decoded = try JSONDecoder().decode(NativeRun.self, from: Data(json.utf8))
        XCTAssertNil(decoded.blockId)
    }

    // MARK: 2 · Close the day

    func testEachStepIsKeptAndReopensWhereYouStopped() {
        var day: [String: Any] = ["blocks": [[String: Any]]()]
        XCTAssertEqual(CloseDayProgress.resumeStep(day), 1)
        CloseDayProgress.save(&day, rating: 4, reflection: "  Good day ", traits: [:], step: 2)
        XCTAssertEqual(day["rating"] as? Int, 4)
        XCTAssertEqual(day["reflection"] as? String, "Good day")
        XCTAssertNil(day["triangle"])
        XCTAssertNil(day["closedAt"])
        XCTAssertEqual(CloseDayProgress.resumeStep(day), 2)
        CloseDayProgress.save(&day, rating: 4, reflection: "Good day", traits: ["Courage": 1, "Focus": 3, "Calm": 2], step: 3)
        XCTAssertEqual(day["triangle"] as? [String], ["Calm", "Courage", "Focus"])
        XCTAssertEqual(Triangle.read(day), ["Courage": 1, "Focus": 3, "Calm": 2])
        XCTAssertEqual(CloseDayProgress.resumeStep(day), 3)
    }

    func testNoRatingIsSavedUntilOneIsPicked() {
        var day: [String: Any] = [:]
        CloseDayProgress.save(&day, rating: nil, reflection: "", traits: [:], step: 1)
        XCTAssertNil(day["rating"])
    }

    func testFinishingClosesTheDayAndForgetsTheStep() {
        var day: [String: Any] = ["closeStep": 3]
        CloseDayProgress.finish(&day, rating: 2, reflection: "", traits: [:], now: 1234)
        XCTAssertEqual(day["closedAt"] as? Double, 1234)
        XCTAssertNil(day["closeStep"])
        XCTAssertEqual(CloseDayProgress.resumeStep(day), 1)
        // Saving after the close doesn't bring the step back.
        CloseDayProgress.save(&day, rating: 2, reflection: "", traits: [:], step: 2)
        XCTAssertNil(day["closeStep"])
    }
}
