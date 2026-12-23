import Foundation

enum NativeTraining {
    static let muscles: [String: [String]] = [
        "Bench press": ["Chest", "Triceps", "Shoulders"],
        "Incline bench press": ["Chest", "Shoulders", "Triceps"],
        "Decline bench press": ["Chest", "Triceps"],
        "Dumbbell bench press": ["Chest", "Triceps", "Shoulders"],
        "Incline DB press": ["Chest", "Shoulders", "Triceps"],
        "Dumbbell fly": ["Chest", "Shoulders"],
        "Cable fly": ["Chest", "Shoulders"],
        "Pec deck": ["Chest"],
        "Chest press machine": ["Chest", "Triceps"],
        "Push-up": ["Chest", "Triceps", "Shoulders", "Abs"],
        "Dips": ["Chest", "Triceps", "Shoulders"],
        "Overhead press": ["Shoulders", "Triceps", "Traps"],
        "Seated DB press": ["Shoulders", "Triceps"],
        "Arnold press": ["Shoulders", "Triceps"],
        "Machine shoulder press": ["Shoulders", "Triceps"],
        "Landmine press": ["Shoulders", "Serratus", "Chest"],
        "Lateral raise": ["Shoulders"],
        "Cable lateral raise": ["Shoulders"],
        "Front raise": ["Shoulders"],
        "Rear delt fly": ["Shoulders", "Upper back"],
        "Face pull": ["Shoulders", "Upper back", "Traps"],
        "Upright row": ["Shoulders", "Traps"],
        "Pike push-up": ["Shoulders", "Triceps"],
        "Close-grip bench": ["Triceps", "Chest"],
        "Rope pushdown": ["Triceps"],
        "Skull crusher": ["Triceps"],
        "Overhead triceps extension": ["Triceps"],
        "Triceps kickback": ["Triceps"],
        "Bench dip": ["Triceps", "Chest"],
        "Diamond push-up": ["Triceps", "Chest"],
        "Barbell curl": ["Biceps", "Forearms"],
        "Dumbbell curl": ["Biceps", "Forearms"],
        "Hammer curl": ["Biceps", "Forearms"],
        "Incline DB curl": ["Biceps"],
        "Preacher curl": ["Biceps"],
        "Cable curl": ["Biceps"],
        "Concentration curl": ["Biceps"],
        "Chin-up": ["Biceps", "Lats"],
        "Pull-up": ["Lats", "Biceps", "Upper back"],
        "Lat pulldown": ["Lats", "Biceps"],
        "Barbell row": ["Lats", "Upper back", "Lower back", "Biceps"],
        "Pendlay row": ["Lats", "Upper back", "Lower back"],
        "Single-arm row": ["Lats", "Upper back", "Biceps"],
        "T-bar row": ["Lats", "Upper back"],
        "Straight-arm pulldown": ["Lats"],
        "Seated cable row": ["Upper back", "Lats", "Biceps"],
        "Chest-supported row": ["Upper back", "Lats"],
        "Inverted row": ["Upper back", "Lats", "Biceps"],
        "Reverse fly machine": ["Upper back", "Shoulders"],
        "Band pull-apart": ["Upper back", "Shoulders"],
        "Barbell shrug": ["Traps", "Forearms"],
        "Dumbbell shrug": ["Traps", "Forearms"],
        "Farmer carry": ["Traps", "Forearms", "Abs"],
        "Deadlift": ["Lower back", "Hamstrings", "Glutes", "Traps", "Forearms"],
        "Back extension": ["Lower back", "Glutes", "Hamstrings"],
        "Good morning": ["Lower back", "Hamstrings"],
        "Bird dog": ["Lower back", "Abs"],
        "Superman": ["Lower back", "Glutes"],
        "Back squat": ["Quads", "Glutes", "Adductors"],
        "Front squat": ["Quads", "Abs", "Glutes"],
        "Goblet squat": ["Quads", "Glutes"],
        "Hack squat": ["Quads", "Glutes"],
        "Leg press": ["Quads", "Glutes"],
        "Leg extension": ["Quads"],
        "Bulgarian split squat": ["Quads", "Glutes"],
        "Walking lunge": ["Quads", "Glutes", "Hamstrings"],
        "Step-up": ["Quads", "Glutes"],
        "Air squat": ["Quads", "Glutes"],
        "Box jump": ["Quads", "Calves", "Glutes"],
        "Wall sit": ["Quads"],
        "Romanian deadlift": ["Hamstrings", "Glutes", "Lower back"],
        "Single-leg RDL": ["Hamstrings", "Glutes"],
        "Lying leg curl": ["Hamstrings"],
        "Seated leg curl": ["Hamstrings"],
        "Nordic curl": ["Hamstrings"],
        "Kettlebell swing": ["Hamstrings", "Glutes", "Lower back"],
        "Hip thrust": ["Glutes", "Hamstrings"],
        "Sumo deadlift": ["Glutes", "Adductors", "Hamstrings", "Quads"],
        "Glute bridge": ["Glutes", "Hamstrings"],
        "Cable kickback": ["Glutes"],
        "Hip abduction machine": ["Glutes"],
        "Adductor machine": ["Adductors"],
        "Sumo squat": ["Adductors", "Glutes", "Quads"],
        "Lateral lunge": ["Adductors", "Glutes", "Quads"],
        "Copenhagen plank": ["Adductors", "Obliques"],
        "Standing calf raise": ["Calves"],
        "Seated calf raise": ["Calves"],
        "Single-leg calf raise": ["Calves"],
        "Jump rope": ["Calves", "Shins"],
        "Treadmill": ["Quads", "Calves", "Glutes"],
        "Elliptical": ["Quads", "Glutes", "Calves"],
        "Bike": ["Quads", "Calves"],
        "Rower": ["Upper back", "Lats", "Quads"],
        "Stair climber": ["Glutes", "Quads", "Calves"],
        "Walk": ["Calves", "Quads"],
        "Run": ["Quads", "Calves", "Hamstrings"],
        "Swim": ["Lats", "Shoulders", "Upper back"],
        "Intervals": ["Quads", "Abs"],
        "Tibialis raise": ["Shins"],
        "Toe walk": ["Shins", "Calves"],
        "Plank": ["Abs", "Obliques", "Shoulders"],
        "Hanging leg raise": ["Abs", "Hip flexors"],
        "Ab wheel": ["Abs", "Lats"],
        "Cable crunch": ["Abs"],
        "Dead bug": ["Abs"],
        "Hollow hold": ["Abs"],
        "Crunch": ["Abs"],
        "Mountain climber": ["Abs", "Hip flexors", "Shoulders"],
        "Pallof press": ["Obliques", "Abs"],
        "Side plank": ["Obliques", "Abs"],
        "Woodchop": ["Obliques", "Abs"],
        "Russian twist": ["Obliques", "Abs"],
        "Hanging knee raise": ["Hip flexors", "Abs"],
        "Lying leg raise": ["Hip flexors", "Abs"],
        "Scap push-up": ["Serratus", "Chest"],
        "Cable serratus punch": ["Serratus"],
        "Wrist curl": ["Forearms"],
        "Reverse curl": ["Forearms", "Biceps"],
        "Dead hang": ["Forearms", "Lats"],
        "Dumbbell floor press": ["Chest", "Triceps", "Shoulders"],
        "Dumbbell Romanian deadlift": ["Hamstrings", "Glutes"],
        "Standing dumbbell press": ["Shoulders", "Triceps"],
    ]

    static let totalDays = 365

    static func dates(in root: [String: Any], today: String) -> [String] {
        var dates = root["bodyWeek"] as? [String] ?? []
        guard let first = dates.min() else { return (0..<totalDays).map { BodyDate.add(today, days: $0) } }
        var used = Set(dates)
        var offset = 7
        while dates.count < totalDays {
            let date = BodyDate.add(first, days: offset)
            if used.insert(date).inserted { dates.append(date) }
            offset += 1
        }
        return dates
    }

    static func session(_ index: Int) -> TrainingDay? {
        guard (0..<totalDays).contains(index) else { return nil }
        if index == totalDays - 1 { return .recovery("Year review", "Take an easy walk and review the year.") }
        let weekIndex = index / 7
        let base = week[index % 7]
        guard case .lift(let name, let lifts) = base else { return base }
        let phase: (main: [Int], accessory: [Int], extra: Int) = switch weekIndex {
        case 4..<16: ([6, 10], [10, 15], 1)
        case 16..<28: ([5, 8], [8, 12], 1)
        case 28..<40: ([8, 12], [12, 16], 1)
        default: ([6, 10], [10, 15], 0)
        }
        let lighter = weekIndex % 4 == 3
        return .lift(lighter ? "\(name) · lighter" : name, lifts.enumerated().map { position, lift in
            var next = lift
            let main = position < 2 && lift.count >= 3
            if weekIndex >= 4 && !lift.timed {
                let targets = main ? phase.main : phase.accessory
                next.minimum = targets[0]
                next.maximum = targets[1]
            }
            let count = lift.count + (main ? phase.extra : 0)
            next.count = lighter ? max(1, Int(Double(count) * 0.6)) : count
            return next
        })
    }

    static var now: Double { Date().timeIntervalSince1970 * 1000 }

    /// Double progression from the last time you did this lift (as on the web): every set at the top
    /// of the range gives +5 lb and back to the bottom of the range; otherwise the same weight and +1 rep.
    static func progression(_ lift: LiftPrescription, prior: [NativeRun]) -> (w: Double, r: Int) {
        guard let last = prior.reversed().lazy.flatMap(\.ex).first(where: {
            $0.name == lift.name && $0.sets.contains { $0.done && $0.r > 0 }
        }) else { return (startingWeight(lift.name), lift.minimum) }
        let done = last.sets.filter { $0.done && $0.r > 0 }
        let weight = done.last?.w ?? startingWeight(lift.name)
        let fewest = done.map(\.r).min() ?? lift.minimum
        let weighted = (library[lift.name]?.weighted ?? true) && !lift.timed && weight > 0
        if !weighted { return (weight, fewest + 1) }
        if done.allSatisfy({ $0.r >= lift.maximum }) { return (weight + 5, lift.minimum) }
        return (weight, min(lift.maximum, max(lift.minimum, fewest + 1)))
    }

    static func exercise(_ lift: LiftPrescription, prior: [NativeRun]) -> NativeExercise {
        if let cardio = library[lift.name]?.cardio {
            let last = prior.reversed().lazy.flatMap(\.ex).first { $0.name == lift.name && $0.cardio == true }
            let start = Cardio.sets(cardio, last: last)
            return NativeExercise(name: lift.name, sets: start.sets, restSeconds: start.rest, cardio: true)
        }
        let start = progression(lift, prior: prior)
        return NativeExercise(name: lift.name, sets: Array(repeating: NativeSet(w: start.w, r: start.r), count: lift.count),
                              restSeconds: lift.count >= 3 ? 90 : 60, perSide: lift.perSide,
                              targetRange: [lift.minimum, lift.maximum])
    }

    /// First-session guess so a new lift never opens at 0 lb.
    static func startingWeight(_ name: String) -> Double {
        guard library[name]?.weighted ?? true else { return 0 }
        let lower = name.lowercased()
        if lower.contains("barbell") || lower.contains("bench press") || lower.contains("back squat") || lower.contains("deadlift") && !lower.contains("dumbbell") { return 45 }
        if lower.contains("cable") || lower.contains("machine") || lower.contains("pulldown") || lower.contains("row") { return 40 }
        return 20
    }

    static func encode(_ run: NativeRun) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(run))
    }
}

extension WorkoutBlocks {
    /// Every training-week session, workout template and cardio activity, by `baseName`.
    static let names: Set<String> = {
        var all = Set((0..<NativeTraining.totalDays).compactMap { NativeTraining.session($0).map { baseName($0.name) } })
        all.formUnion(NativeTraining.templates.map { baseName($0.0) })
        all.formUnion(NativeTraining.cardio.map(baseName))
        return all
    }()

    static func needsLogging(_ block: [String: Any], finished: [NativeRun]) -> Bool {
        needsLogging(block, finished: finished, names: names)
    }

    static func blockToTick(_ blocks: [[String: Any]], run: NativeRun) -> Int? {
        blockToTick(blocks, run: run, names: names)
    }

    /// What to open for a block: its session, else a template or cardio activity of the same name.
    static func intent(for block: [String: Any]) -> WorkoutIntent {
        let key = baseName(block["name"] as? String ?? "")
        let cardio = NativeTraining.cardio.first { baseName($0) == key }
            ?? (block["bodyType"] as? String == "Cardio" && key.contains("run") ? "Run" : nil)
        return WorkoutIntent(blockId: PlanMath.id(block) ?? "", session: block["session"] as? Int,
                             template: NativeTraining.templates.firstIndex { baseName($0.0) == key }, cardio: cardio)
    }
}
