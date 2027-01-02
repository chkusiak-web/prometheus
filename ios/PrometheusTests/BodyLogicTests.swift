import XCTest

final class BodyLogicTests: XCTestCase {
    func testSleepDialTurnsTheShortWayRound() {
        XCTAssertEqual(BodyLogic.sleepLength(bed: 1380, wake: 420), 480)
        // 11 pm dragged to the dial's 12 is midnight, not noon.
        XCTAssertEqual(BodyLogic.dragged(1380, to: 0, other: 420, isBed: true), 0)
        XCTAssertEqual(BodyLogic.dragged(420, to: 367, other: 1380, isBed: false), 360)
        // A night can't be longer than 11.5 hours or shorter than one.
        XCTAssertNil(BodyLogic.dragged(660, to: 719, other: 1380, isBed: false))
        XCTAssertNil(BodyLogic.dragged(15, to: 690, other: 1380, isBed: false))
    }

    func testNumberPad() {
        XCTAssertEqual(BodyLogic.typed("2", into: "209.9", fresh: true), "2")
        XCTAssertEqual(BodyLogic.typed("5", into: "209.9", fresh: false), "209.9")
        XCTAssertEqual(BodyLogic.typed(".", into: "", fresh: false), "0.")
        XCTAssertEqual(BodyLogic.typed(".", into: "20.", fresh: false), "20.")
        XCTAssertEqual(BodyLogic.typed("4", into: "0", fresh: false), "4")
        XCTAssertEqual(BodyLogic.typed("⌫", into: "209", fresh: false), "20")
        XCTAssertEqual(BodyLogic.typed("⌫", into: "209", fresh: true), "")
        XCTAssertEqual(BodyLogic.typed("1", into: "12345", fresh: false), "12345")
    }

    func testYearGoals() {
        let root: [String: Any] = ["yearGoals": ["body": [
            "weights": ["2030-01-31": 190.0, "2030-02-28": 182.0, "2030-03-10": 180.0, "2030-03-31": 179.0],
            "from": ["2030-01-01": ["steps": 6000.0, "lifts": 2.0], "2030-02-01": ["steps": 8000.0]]
        ]]]
        var goals = YearGoals(root)!
        XCTAssertNil(YearGoals([:]))
        XCTAssertNil(YearGoals(root, pillar: "mind"))
        XCTAssertEqual(goals.months, ["2030-01", "2030-02", "2030-03"])
        // A target holds until a later one changes it, and stops with the year.
        XCTAssertNil(goals.value(.steps, on: "2029-12-31"))
        XCTAssertEqual(goals.value(.steps, on: "2030-01-31"), 6000)
        XCTAssertEqual(goals.value(.steps, on: "2030-03-05"), 8000)
        XCTAssertEqual(goals.value(.lifts, on: "2030-03-31"), 2)
        XCTAssertNil(goals.value(.lifts, on: "2030-04-01"))
        // Two checkpoints in one month take turns.
        XCTAssertEqual(goals.checkpoint(on: "2030-03-10")?.pounds, 180)
        XCTAssertEqual(goals.checkpoint(on: "2030-03-11")?.pounds, 179)
        XCTAssertNil(goals.checkpoint(on: "2030-04-01"))
        XCTAssertEqual(goals.pace(on: "2030-01-10")!, 2, accuracy: 0.001)
        XCTAssertEqual(goals.pace(on: "2030-02-10")!, 2, accuracy: 0.001)
        // January's change leaves February alone.
        goals.set(.steps, 7000, from: "2030-01-15")
        XCTAssertEqual(goals.value(.steps, on: "2030-01-14"), 6000)
        XCTAssertEqual(goals.value(.steps, on: "2030-01-20"), 7000)
        XCTAssertEqual(goals.value(.steps, on: "2030-02-01"), 8000)
        XCTAssertEqual(YearGoals(["yearGoals": ["body": goals.saved]])?.value(.steps, on: "2030-01-20"), 7000)
        goals.set(.steps, 6000, from: "2030-01-15")
        XCTAssertNil(goals.from["2030-01-15"])
        XCTAssertEqual(YearGoals.day(in: "2030-01", today: "2030-01-15"), "2030-01-15")
        XCTAssertEqual(YearGoals.day(in: "2030-02", today: "2030-01-15"), "2030-02-01")
        XCTAssertEqual(YearGoals.short("2030-09-01"), "Sep 1")
    }

    func testGoalStepsAndHabits() {
        let root: [String: Any] = [
            "yearGoals": ["mind": ["title": "Finish the book",
                                   "steps": [["id": "b", "name": "Draft", "by": "2030-02-10"], ["id": "a", "name": "Outline", "by": "2030-01-10"],
                                             ["id": "c", "name": "Notes", "by": "2030-01-05"], ["name": "No id", "by": "2030-01-01"]],
                                   "habits": [["id": "h", "name": "Read", "times": 3], ["id": "m", "name": "Meet", "every": 14, "from": "2030-01-08"]]]],
            "days": ["2030-01-04": ["blocks": [["id": "1", "goalId": "c", "done": true], ["id": "2", "goalId": "a", "done": false]]],
                     "2030-01-09": ["blocks": [["id": "3", "goalId": "m", "done": true]]]]
        ]
        let plan = GoalPlan(root, pillar: "mind")!, done = GoalPlan.done(root)
        XCTAssertNil(GoalPlan(root, pillar: "soul"))
        XCTAssertEqual(done, ["c": ["2030-01-04"], "m": ["2030-01-09"]])
        XCTAssertEqual(plan.open(done).map(\.id), ["a", "b"])
        XCTAssertEqual(plan.left(in: "2030-01", done: done), 1)
        // A late step still counts next month.
        XCTAssertEqual(plan.left(in: "2030-02", done: done), 2)
        let add = { (day: String, days: Int) in "2030-01-" + String(format: "%02d", Int(day.suffix(2))! + days) }
        let shown = { (day: String) in plan.habits(on: day, done: done, add: add).map(\.id) }
        XCTAssertEqual(shown("2030-01-07"), ["h"])
        XCTAssertEqual(shown("2030-01-09"), ["h", "m"])
        XCTAssertEqual(shown("2030-01-22"), ["h"])
        XCTAssertEqual(shown("2030-01-23"), ["h", "m"])
    }

    func testWeeklyWeights() {
        let days = (1...21).map { "d\($0)" }
        let weeks = BodyLogic.weeks(["d1": 210, "d3": 212, "d21": 205], days: days)
        XCTAssertEqual(weeks.map(\.week), [0, 2])
        XCTAssertEqual(weeks.map(\.pounds), [211, 205])
    }

    private func exercise(_ name: String, _ done: [Bool]) -> NativeExercise {
        NativeExercise(name: name, sets: done.map { NativeSet(w: 10, r: 8, done: $0) })
    }

    func testNextOpenExercise() {
        let all = [exercise("A", [false]), exercise("B", [true, true]), exercise("C", [true, false])]
        XCTAssertEqual(BodyLogic.nextOpen(all, from: 2), 2)
        XCTAssertEqual(BodyLogic.nextOpen(all, from: 1), 2)
        XCTAssertEqual(BodyLogic.nextOpen([all[0], all[1]], from: 1), 0)
        XCTAssertNil(BodyLogic.nextOpen([all[1]], from: 0))
    }

    func testHeat() {
        let map = ["A": ["Chest", "Triceps"], "B": ["Lats"]]
        let run = [exercise("A", [true, true]), exercise("B", [false, false])]
        let now = BodyLogic.heat(run, current: 1) { map[$0] ?? [] }
        XCTAssertEqual(now["Chest"]!, 0.4, accuracy: 0.001)
        XCTAssertEqual(now["Lats"]!, 0.7, accuracy: 0.001)
        let over = BodyLogic.heat(run, current: nil) { map[$0] ?? [] }
        XCTAssertEqual(over["Chest"]!, 1, accuracy: 0.001)
        XCTAssertEqual(over["Triceps"]!, 0.45, accuracy: 0.001)
        XCTAssertEqual(over["Lats"]!, 0, accuracy: 0.001)
    }

    func testFoodLine() {
        XCTAssertEqual(FoodLine("2 eggs").amount, 2)
        XCTAssertEqual(FoodLine("2 eggs").name, "eggs")
        let grams = FoodLine("200g chicken")
        XCTAssertEqual(grams.unit, .grams)
        XCTAssertEqual(grams.amount, 200)
        XCTAssertEqual(grams.name, "chicken")
        let cup = FoodLine("1.5 cups of rice")
        XCTAssertEqual(cup.unit, .cups)
        XCTAssertEqual(cup.name, "rice")
        XCTAssertTrue(FoodLine("450").isCalories)
        XCTAssertEqual(FoodLine("7up").name, "7up")
        XCTAssertNil(FoodLine("7up").amount)
        XCTAssertEqual(FoodLine("2 granola bars").name, "granola bars")
        XCTAssertNil(FoodLine("pad thai").amount)
    }

    func testCompletion() {
        XCTAssertEqual(FoodLine.completion(of: "200g chick", with: "Chicken breast"), "en breast")
        XCTAssertEqual(FoodLine.completion(of: "pad", with: "Pad thai"), " thai")
        XCTAssertNil(FoodLine.completion(of: "breast", with: "Chicken"))
    }
}
