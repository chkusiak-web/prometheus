import Foundation

/// Body's rules, kept apart from how it looks: the sleep dial, the weight line, and where a
/// workout stands.
enum BodyLogic {
    /// Used when the year has no goals of its own.
    static let stepGoal = 10_000.0
    static let waterGoal = 8
    static let sleepGoal = 8 * 60

    // MARK: Sleep

    static let sleepRange = 60...690

    static func sleepLength(bed: Int, wake: Int) -> Int { (wake - bed + 1440) % 1440 }

    /// "8 hr 15 min" asleep, or nil when the night isn't logged.
    static func sleepMinutes(_ night: [String: Int]?) -> Int? {
        guard let bed = night?["bed"], let wake = night?["wake"] else { return nil }
        return sleepLength(bed: bed, wake: wake)
    }

    /// The signed way round a 12-hour dial from a time to a point on it, at most six hours.
    static func turn(from minutes: Int, to dial: Double) -> Double {
        let apart = (dial - Double(minutes)).truncatingRemainder(dividingBy: 720)
        return apart > 360 ? apart - 720 : apart <= -360 ? apart + 720 : apart
    }

    /// An end of the night dragged to a point on the dial: a quarter hour, and a night of 1 to 11.5 hours.
    /// Nil when it can't go there.
    static func dragged(_ minutes: Int, to dial: Double, other: Int, isBed: Bool) -> Int? {
        let next = (Int(((Double(minutes) + turn(from: minutes, to: dial)) / 15).rounded()) * 15 + 1440) % 1440
        let length = isBed ? sleepLength(bed: next, wake: other) : sleepLength(bed: other, wake: next)
        return sleepRange.contains(length) ? next : nil
    }

    // MARK: Weight

    static let weightRange = 50.0...700.0

    /// A number pad key pressed. The first key replaces a value that was filled in for you.
    static func typed(_ key: String, into text: String, fresh: Bool, digits: Int = 5, decimals: Int = 1) -> String {
        var next = fresh ? "" : text
        switch key {
        case "⌫": return String(next.dropLast())
        case ".":
            guard decimals > 0, !next.contains(".") else { return next }
            return (next.isEmpty ? "0" : next) + "."
        default:
            if let point = next.firstIndex(of: ".") {
                guard next.distance(from: point, to: next.endIndex) <= decimals else { return next }
            } else if next.count >= digits { return next }
            next = next == "0" ? key : next + key
            return next
        }
    }

    /// Average weight for each of the last weeks, oldest first, skipping weeks without a weigh-in.
    /// `days` runs from the oldest day to today; `week` counts from the start.
    static func weeks(_ weights: [String: Double], days: [String]) -> [(week: Int, pounds: Double)] {
        stride(from: 0, to: days.count, by: 7).compactMap { start in
            let found = days[start ..< min(start + 7, days.count)].compactMap { weights[$0] }
            return found.isEmpty ? nil : (start / 7, found.reduce(0, +) / Double(found.count))
        }
    }

    // MARK: Workouts

    /// Where to go after a set: this exercise while it has sets left, then the next one that does.
    static func nextOpen(_ exercises: [NativeExercise], from current: Int) -> Int? {
        let order = Array(exercises.indices.dropFirst(current)) + Array(exercises.indices.prefix(current))
        return order.first { exercises[$0].sets.contains { !$0.done } }
    }

    /// How brightly each muscle glows, 0 to 1. The exercise you're on leads and fills up set by set;
    /// what you've done so far stays faintly lit. Once it's over, everything shows what it got.
    static func heat(_ exercises: [NativeExercise], current: Int?, muscles: (String) -> [String]) -> [String: Double] {
        var out: [String: Double] = [:]
        for (index, exercise) in exercises.enumerated() where !exercise.sets.isEmpty {
            let done = Double(exercise.sets.filter(\.done).count), total = Double(exercise.sets.count)
            for (place, muscle) in muscles(exercise.name).enumerated() {
                let share = place == 0 ? 1 : 0.45
                let heat = current == nil ? share * done / total
                    : index == current ? share * (0.4 + 0.6 * min(total, done + 1) / total)
                    : share * done / total * 0.4
                out[muscle] = max(out[muscle] ?? 0, heat)
            }
        }
        return out
    }
}

extension TrainingDay {
    /// About how long the session takes.
    var minutes: Int {
        guard case .lift(let name, _) = self else { return 30 }
        return name.localizedCaseInsensitiveContains("accessories") ? 45 : 60
    }
}

/// What you type in the food log: "2 eggs", "200g chicken", "1 cup of rice", or just "450".
struct FoodLine: Equatable {
    enum Unit: Equatable { case servings, cups, grams }

    /// Nil when no amount was typed.
    var amount: Double?
    var unit = Unit.servings
    var name = ""

    /// Only a number: calories with no food.
    var isCalories: Bool { amount != nil && name.isEmpty }

    init(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(\d+(?:[.,]\d+)?|[.,]\d+)\s*(?:(cups?|grams?|g|servings?)\b)?\s*(?:of\s+)?(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let number = Range(match.range(at: 1), in: text),
              // A barcode is a number too, and "7up" is a name.
              let value = Double(text[number].replacingOccurrences(of: ",", with: ".")), value > 0
        else { name = text; return }
        let rest = Range(match.range(at: 3), in: text).map { String(text[$0]).trimmingCharacters(in: .whitespaces) } ?? ""
        let word = Range(match.range(at: 2), in: text).map { text[$0].lowercased() }
        if word == nil, let next = rest.first, next.isLetter, number.upperBound < text.endIndex, text[number.upperBound].isLetter {
            name = text
            return
        }
        amount = value
        name = rest
        if let word { unit = word.hasPrefix("c") ? .cups : word.hasPrefix("g") ? .grams : .servings }
    }

    /// The rest of `food` after what's been typed of it: "chick" with "Chicken breast" leaves "en breast".
    static func completion(of typed: String, with food: String) -> String? {
        let typed = typed.lowercased(), food = food.lowercased()
        for count in stride(from: min(food.count, typed.count), to: 0, by: -1) {
            let start = typed.index(typed.endIndex, offsetBy: -count)
            guard typed[start...] == food.prefix(count), start == typed.startIndex || typed[typed.index(before: start)] == " " else { continue }
            return String(food.dropFirst(count))
        }
        return nil
    }
}
