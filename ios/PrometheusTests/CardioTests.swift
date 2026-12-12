import XCTest

/// Cardio in the workout runner: interval timing, steppers, last-time prefill, the Apple Health
/// activity, older workout JSON, and the backup round trip.
final class CardioTests: XCTestCase {
    private let kinds: [String: ExerciseKind] = [
        "Treadmill": .init(weighted: false, cardio: .treadmill),
        "Elliptical": .init(weighted: false, cardio: .elliptical),
        "Swim": .init(weighted: false, cardio: .swim),
        "Intervals": .init(weighted: false, cardio: .intervals),
        "Bench press": .init(weighted: true),
    ]

    private func exercise(_ name: String, _ sets: [NativeSet], rest: Int? = nil) -> NativeExercise {
        NativeExercise(name: name, sets: sets, restSeconds: rest, cardio: kinds[name]?.cardio != nil ? true : nil)
    }

    // MARK: Intervals

    func testIntervalsCountDownWorkThenRest() {
        // 30 s on, 30 s off, 10 rounds.
        let start = Cardio.interval(elapsed: 0, work: 30, rest: 30, rounds: 10)
        XCTAssertEqual(start, .init(done: 0, working: true, left: 30, finished: false, phase: 0))
        let late = Cardio.interval(elapsed: 29.2, work: 30, rest: 30, rounds: 10)
        XCTAssertTrue(late.working)
        XCTAssertEqual(late.left, 1)
        // The switch to rest finishes round 1 and changes the phase (the haptic).
        let rest = Cardio.interval(elapsed: 30, work: 30, rest: 30, rounds: 10)
        XCTAssertEqual(rest, .init(done: 1, working: false, left: 30, finished: false, phase: 1))
        let round3 = Cardio.interval(elapsed: 125, work: 30, rest: 30, rounds: 10)
        XCTAssertEqual(round3, .init(done: 2, working: true, left: 25, finished: false, phase: 4))
    }

    func testIntervalsFinishAfterTheLastWorkWithoutAFinalRest() {
        // 10 rounds: the last work ends at 9 × 60 + 30 = 570 s.
        XCTAssertFalse(Cardio.interval(elapsed: 569, work: 30, rest: 30, rounds: 10).finished)
        let end = Cardio.interval(elapsed: 570, work: 30, rest: 30, rounds: 10)
        XCTAssertTrue(end.finished)
        XCTAssertEqual(end.done, 10)
        XCTAssertEqual(Cardio.interval(elapsed: 9_999, work: 30, rest: 30, rounds: 10).done, 10)
    }

    func testIntervalsWithNoRestStillSwitchRounds() {
        let state = Cardio.interval(elapsed: 45, work: 20, rest: 0, rounds: 5)
        XCTAssertEqual(state.done, 2)
        XCTAssertTrue(state.working)
        XCTAssertEqual(state.left, 15)
    }

    // MARK: Splits

    func testSteppersMoveEachMeasureWithinItsRange() {
        var split = NativeSet(w: 0, r: 20, s: 3.0, i: 1)
        var rest = 0
        Cardio.step(.speed, &split, rest: &rest, by: 5)
        XCTAssertEqual(split.s, 3.5)
        Cardio.step(.incline, &split, rest: &rest, by: 14)
        XCTAssertEqual(split.i, 8)
        Cardio.step(.incline, &split, rest: &rest, by: -40)
        XCTAssertEqual(split.i, 0)
        Cardio.step(.minutes, &split, rest: &rest, by: -50)
        XCTAssertEqual(split.r, 1)
        Cardio.step(.rest, &split, rest: &rest, by: 3)
        XCTAssertEqual(rest, 15)
        XCTAssertEqual(Cardio.label(NativeSet(w: 0, r: 20, s: 3.5, i: 8), kind: .treadmill, rest: 0), "20 min · 3.5 mph · 8%")
        XCTAssertEqual(Cardio.label(NativeSet(w: 0, r: 15, l: 6), kind: .elliptical, rest: 0), "15 min · level 6")
        XCTAssertEqual(Cardio.label(NativeSet(w: 0, r: 30), kind: .intervals, rest: 30), "30 s on · 30 s off")
    }

    func testANewExerciseStartsFromLastTimesSplits() {
        var first = NativeSet(w: 0, r: 5, s: 3.0, i: 2); first.done = true
        var second = NativeSet(w: 0, r: 10, s: 3.5, i: 8); second.done = true
        let unfinished = NativeSet(w: 0, r: 10, s: 4.0, i: 10)
        let last = exercise("Treadmill", [first, second, unfinished])
        let start = Cardio.sets(.treadmill, last: last)
        XCTAssertEqual(start.sets.count, 2)
        XCTAssertEqual(start.sets.map(\.s), [3.0, 3.5])
        XCTAssertEqual(start.sets.map(\.i), [2, 8])
        XCTAssertFalse(start.sets.contains(where: \.done))
        // Old "Jump rope" sets were seconds, not cardio splits: they are not reused.
        var seconds = NativeSet(w: 0, r: 45); seconds.done = true
        let old = NativeExercise(name: "Jump rope", sets: [seconds], restSeconds: 60)
        XCTAssertEqual(Cardio.sets(.jumpRope, last: old).sets, [NativeSet(w: 0, r: 10)])
        // Intervals default to 10 rounds of 30 s on, 30 s off.
        let intervals = Cardio.sets(.intervals, last: nil)
        XCTAssertEqual(intervals.sets.count, 10)
        XCTAssertEqual(intervals.sets.first?.r, 30)
        XCTAssertEqual(intervals.rest, 30)
    }

    // MARK: Apple Health

    func testHealthActivityMatchesAnAllCardioSession() {
        var slow = NativeSet(w: 0, r: 20, s: 3.5, i: 8); slow.done = true
        var fast = NativeSet(w: 0, r: 5, s: 6.0, i: 1); fast.done = true
        var lift = NativeSet(w: 135, r: 8); lift.done = true
        var level = NativeSet(w: 0, r: 15, l: 6); level.done = true
        let kind: (String) -> ExerciseKind? = { self.kinds[$0] }
        XCTAssertEqual(Cardio.healthActivity([exercise("Treadmill", [slow])], kind: kind), "walking")
        XCTAssertEqual(Cardio.healthActivity([exercise("Treadmill", [slow, fast])], kind: kind), "running")
        XCTAssertEqual(Cardio.healthActivity([exercise("Elliptical", [level])], kind: kind), "elliptical")
        var lap = NativeSet(w: 0, r: 20, d: 500); lap.done = true
        XCTAssertEqual(Cardio.healthActivity([exercise("Swim", [lap])], kind: kind), "swimming")
        var round = NativeSet(w: 0, r: 30); round.done = true
        XCTAssertEqual(Cardio.healthActivity([exercise("Intervals", Array(repeating: round, count: 10), rest: 30)], kind: kind), "intervals")
        // Mixed with a lift: strength. The most minutes win between two cardio activities.
        XCTAssertEqual(Cardio.healthActivity([exercise("Bench press", [lift]), exercise("Elliptical", [level])], kind: kind), "strength")
        XCTAssertEqual(Cardio.healthActivity([exercise("Elliptical", [level]), exercise("Treadmill", [slow])], kind: kind), "walking")
        // Exercises with nothing done do not count either way.
        XCTAssertEqual(Cardio.healthActivity([exercise("Bench press", [NativeSet(w: 135, r: 8)]), exercise("Elliptical", [level])], kind: kind), "elliptical")
        XCTAssertEqual(Cardio.healthActivity([], kind: kind), "strength")
    }

    // MARK: Saved data

    func testOldWorkoutJSONStillDecodesAndKeepsItsShape() throws {
        let old = """
        {"id":"w1","name":"Push day","day":"2026-12-01","startedAt":1800000000000,"endedAt":1800003600000,
         "ex":[{"name":"Bench press","sets":[{"w":135,"r":8,"done":true}],"restSeconds":90,"perSide":false,"targetRange":[8,12]}],
         "cur":0,"bodySession":3}
        """
        let run = try JSONDecoder().decode(NativeRun.self, from: Data(old.utf8))
        XCTAssertEqual(run.ex[0].sets[0], NativeSet(w: 135, r: 8, done: true))
        XCTAssertNil(run.ex[0].cardio)
        XCTAssertNil(run.clock)
        // Encoding it again adds none of the new keys.
        let again = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String: Any])
        XCTAssertNil(again["clock"])
        let exercise = try XCTUnwrap((again["ex"] as? [[String: Any]])?.first)
        XCTAssertNil(exercise["cardio"])
        XCTAssertEqual(Set(try XCTUnwrap((exercise["sets"] as? [[String: Any]])?.first).keys), ["w", "r", "done"])
    }

    func testBackupRoundTripKeepsCardioSplits() throws {
        var split = NativeSet(w: 0, r: 20, s: 3.5, i: 8); split.done = true
        var level = NativeSet(w: 0, r: 15, l: 6); level.done = true
        let run = NativeRun(id: "c1", name: "Push day", day: "2026-12-12", startedAt: 1_800_000_000_000, endedAt: 1_800_003_600_000,
                            ex: [exercise("Treadmill", [split]), exercise("Elliptical", [level])], cur: 1)
        let record = try JSONSerialization.jsonObject(with: JSONEncoder().encode(run))
        let root: [String: Any] = ["v": 1, "days": [String: Any](), "workouts": [record]]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = BackupStorage(directory: directory)
        try storage.save(try BackupSnapshot(data: data))

        let loaded = try XCTUnwrap(storage.load())
        let back = try XCTUnwrap(JSONSerialization.jsonObject(with: loaded.data) as? [String: Any])
        let saved = try XCTUnwrap((back["workouts"] as? [[String: Any]])?.first)
        let decoded = try JSONDecoder().decode(NativeRun.self, from: JSONSerialization.data(withJSONObject: saved))
        XCTAssertEqual(decoded.ex[0].sets, [split])
        XCTAssertEqual(decoded.ex[1].sets, [level])
        XCTAssertEqual(decoded.ex.map(\.cardio), [true, true])
    }
}
