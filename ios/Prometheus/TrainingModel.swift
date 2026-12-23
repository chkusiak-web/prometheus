import Foundation

// The workout data the runner saves, and the cardio rules on top of it. Pure Foundation, so the
// unit tests compile it as is. Every field added for cardio is optional: older workouts and
// backups decode unchanged, and encode back without the new keys.

struct ExerciseKind {
    var weighted: Bool
    var timed = false
    var distance = false
    /// Set for cardio: its sets are splits (minutes plus this activity's measures).
    var cardio: CardioKind? = nil
    var unit: String { cardio != nil ? "min" : timed ? "sec" : distance ? "m" : "reps" }
}

struct LiftPrescription {
    let name: String
    var count: Int
    var minimum: Int
    var maximum: Int
    var perSide: Bool
    var timed: Bool

    init(_ name: String, _ count: Int, _ minimum: Int, _ maximum: Int, perSide: Bool = false, timed: Bool = false) {
        self.name = name
        self.count = count
        self.minimum = minimum
        self.maximum = maximum
        self.perSide = perSide
        self.timed = timed
    }
}

enum TrainingDay {
    case lift(String, [LiftPrescription])
    case recovery(String, String)
    var name: String {
        switch self {
        case .lift(let name, _), .recovery(let name, _): name
        }
    }
}

/// One set, or for cardio one split: `r` is the split's minutes (an interval round's work seconds).
struct NativeSet: Codable, Equatable {
    var w: Double
    var r: Int
    var done = false
    /// Distance: miles (walk, run), meters (rower) or yards (swim).
    var d: Double? = nil
    /// Treadmill speed, mph.
    var s: Double? = nil
    /// Treadmill incline, percent.
    var i: Double? = nil
    /// Machine resistance level.
    var l: Int? = nil
}

struct NativeExercise: Codable {
    var name: String
    var sets: [NativeSet]
    var restSeconds: Int?
    var perSide: Bool?
    var targetRange: [Int]?
    /// True when the sets are cardio splits. Older "Jump rope" sets were seconds; this tells them apart.
    var cardio: Bool? = nil
}

struct NativeRun: Codable {
    var id: String
    var name: String
    var day: String
    var startedAt: Double
    var endedAt: Double?
    var ex: [NativeExercise]
    var cur: Int
    var bodySession: Int?
    var restUntil: Double?
    /// When the running split or interval set started (ms), while one is going.
    var clock: Double? = nil
    /// The Today block this workout was opened from; finishing it ticks that block.
    var blockId: String? = nil
}

// MARK: Cardio

enum CardioKind: String, CaseIterable {
    case treadmill, elliptical, bike, rower, stairs, jumpRope, walk, run, swim, intervals

    /// The steppers a split shows, in order.
    var fields: [CardioField] {
        switch self {
        case .treadmill: [.minutes, .speed, .incline]
        case .elliptical, .bike, .stairs: [.minutes, .level]
        case .rower: [.minutes, .meters]
        case .walk, .run: [.minutes, .miles]
        case .swim: [.minutes, .yards]
        case .jumpRope: [.minutes]
        case .intervals: [.work, .rest]
        }
    }

    /// A new split with nothing from last time to go on.
    var starter: (count: Int, set: NativeSet, rest: Int) {
        switch self {
        case .treadmill: (1, NativeSet(w: 0, r: 20, s: 3.0, i: 1), 0)
        case .elliptical, .bike, .stairs: (1, NativeSet(w: 0, r: 20, l: 5), 0)
        case .rower: (1, NativeSet(w: 0, r: 15, d: 2000), 0)
        case .walk: (1, NativeSet(w: 0, r: 30, d: 1.5), 0)
        case .run: (1, NativeSet(w: 0, r: 20, d: 2), 0)
        case .swim: (1, NativeSet(w: 0, r: 20, d: 500), 0)
        case .jumpRope: (1, NativeSet(w: 0, r: 10), 0)
        case .intervals: (10, NativeSet(w: 0, r: 30), 30)
        }
    }
}

enum CardioField {
    case minutes, speed, incline, level, miles, meters, yards, work, rest

    var unit: String {
        switch self {
        case .minutes: "min"
        case .speed: "mph"
        case .incline: "incline"
        case .level: "level"
        case .miles: "mi"
        case .meters: "m"
        case .yards: "yd"
        case .work: "sec on"
        case .rest: "sec off"
        }
    }

    var label: String {
        switch self {
        case .minutes: "Minutes"
        case .speed: "Speed"
        case .incline: "Incline"
        case .level: "Level"
        case .miles, .meters, .yards: "Distance"
        case .work: "Work"
        case .rest: "Rest"
        }
    }
}

enum Cardio {
    /// The value a stepper shows. `rest` lives on the exercise, so it is passed in.
    static func value(_ field: CardioField, of set: NativeSet, rest: Int) -> Double {
        switch field {
        case .minutes, .work: Double(set.r)
        case .speed: set.s ?? 0
        case .incline: set.i ?? 0
        case .level: Double(set.l ?? 1)
        case .miles, .meters, .yards: set.d ?? 0
        case .rest: Double(rest)
        }
    }

    static func text(_ field: CardioField, of set: NativeSet, rest: Int) -> String {
        let number = value(field, of: set, rest: rest)
        switch field {
        case .speed, .miles: return number.formatted(.number.precision(.fractionLength(1)))
        case .incline: return number.formatted(.number.precision(.fractionLength(0...1)))
        default: return Int(number).formatted()
        }
    }

    /// One stepper tap. Returns the new rest when the field is `rest`.
    static func step(_ field: CardioField, _ set: inout NativeSet, rest: inout Int, by delta: Int) {
        let d = Double(delta)
        switch field {
        case .minutes: set.r = min(300, max(1, set.r + delta))
        case .work: set.r = min(600, max(5, set.r + delta * 5))
        case .rest: rest = min(600, max(0, rest + delta * 5))
        case .speed: set.s = round(min(15, max(0.5, (set.s ?? 3) + d * 0.1)) * 10) / 10
        case .incline: set.i = min(15, max(0, (set.i ?? 0) + d * 0.5))
        case .level: set.l = min(30, max(1, (set.l ?? 5) + delta))
        case .miles: set.d = round(min(100, max(0, (set.d ?? 0) + d * 0.1)) * 10) / 10
        case .meters: set.d = min(50_000, max(0, (set.d ?? 0) + d * 100))
        case .yards: set.d = min(10_000, max(0, (set.d ?? 0) + d * 25))
        }
    }

    /// "20 min · 3.5 mph · 8%", "10 min · level 6", "30 s on · 30 s off".
    static func label(_ set: NativeSet, kind: CardioKind, rest: Int) -> String {
        if kind == .intervals { return "\(set.r) s on · \(rest) s off" }
        var parts = ["\(set.r) min"]
        for field in kind.fields where field != .minutes {
            let text = text(field, of: set, rest: rest)
            switch field {
            case .incline: parts.append("\(text)%")
            case .level: parts.append("level \(text)")
            default: parts.append("\(text) \(field.unit)")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// The splits for a new cardio exercise: your last session's splits when there is one, else the starter.
    static func sets(_ kind: CardioKind, last: NativeExercise?) -> (sets: [NativeSet], rest: Int) {
        if let last, last.cardio == true {
            let done = last.sets.filter { $0.done && $0.r > 0 }
            if !done.isEmpty {
                return (done.map { var split = $0; split.done = false; return split }, last.restSeconds ?? kind.starter.rest)
            }
        }
        let starter = kind.starter
        return (Array(repeating: starter.set, count: starter.count), starter.rest)
    }

    /// Minutes of cardio done in one exercise.
    static func minutes(_ exercise: NativeExercise, kind: CardioKind) -> Double {
        let done = exercise.sets.filter(\.done)
        if kind == .intervals { return Double(done.reduce(0) { $0 + $1.r }) / 60 }
        return Double(done.reduce(0) { $0 + $1.r })
    }

    // MARK: Intervals

    struct IntervalState: Equatable {
        /// Rounds finished (each counts once its work part ends).
        var done: Int
        var working: Bool
        /// Whole seconds left in this part.
        var left: Int
        var finished: Bool
        /// Changes at every switch between work and rest: drives the haptic.
        var phase: Int
    }

    /// Where an interval set stands `elapsed` seconds after it started.
    static func interval(elapsed: Double, work: Int, rest: Int, rounds: Int) -> IntervalState {
        let work = max(1, work), rest = max(0, rest), rounds = max(1, rounds)
        let cycle = Double(work + rest)
        let elapsed = max(0, elapsed)
        if elapsed >= Double(rounds - 1) * cycle + Double(work) {
            return IntervalState(done: rounds, working: false, left: 0, finished: true, phase: rounds * 2)
        }
        let round = Int(elapsed / cycle)
        let within = elapsed - Double(round) * cycle
        let working = within < Double(work)
        let left = Int((working ? Double(work) - within : cycle - within).rounded(.up))
        return IntervalState(done: round + (working ? 0 : 1), working: working, left: max(1, left),
                             finished: false, phase: round * 2 + (working ? 0 : 1))
    }

    // MARK: Apple Health

    /// The Health activity a finished session is saved as: the main cardio activity when the
    /// session is all cardio, else strength. A treadmill at 4.5 mph or faster is a run.
    static func healthActivity(_ exercises: [NativeExercise], kind: (String) -> ExerciseKind?) -> String {
        var minutes: [CardioKind: Double] = [:]
        var fast = false
        for exercise in exercises where exercise.sets.contains(where: \.done) {
            guard let cardio = kind(exercise.name)?.cardio else { return "strength" }
            minutes[cardio, default: 0] += max(0.01, Cardio.minutes(exercise, kind: cardio))
            if cardio == .treadmill, exercise.sets.contains(where: { $0.done && ($0.s ?? 0) >= 4.5 }) { fast = true }
        }
        guard let main = minutes.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key.rawValue > $1.key.rawValue) })?.key
        else { return "strength" }
        switch main {
        case .treadmill: return fast ? "running" : "walking"
        case .elliptical: return "elliptical"
        case .bike: return "cycling"
        case .rower: return "rowing"
        case .stairs: return "stairClimbing"
        case .jumpRope: return "jumpRope"
        case .walk: return "walking"
        case .run: return "running"
        case .swim: return "swimming"
        case .intervals: return "intervals"
        }
    }
}
