import Foundation

/// Nutrition for one serving, as typed into Create food or read from a label, a page or a screenshot.
/// Foundation only, so the parsers that fill it can be unit tested on their own.
struct NutritionFacts: Equatable {
    var name: String = ""
    /// What one serving is, as the label words it ("1 cup (228g)").
    var serving: String = ""
    /// Grams (or millilitres) in one serving, when known.
    var servingGrams: Double? = nil
    var kcal: Double? = nil
    var protein: Double? = nil
    var carbs: Double? = nil
    var fat: Double? = nil
    var fiber: Double? = nil
    var sugar: Double? = nil
    /// Milligrams.
    var sodium: Double? = nil

    /// True when at least calories or a macro was found.
    var hasNutrition: Bool { [kcal, protein, carbs, fat].contains { $0 != nil } }

    /// Reads the grams out of a serving description: "1 cup (228g)" → 228, "30 g" → 30, "8 fl oz (240 mL)" → 240.
    static func grams(in serving: String) -> Double? {
        let pattern = #"(\d+(?:[.,]\d+)?)\s*(g|gr|grams?|ml|mL)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(serving.startIndex..., in: serving)
        // Prefer the last match: "1 cup (228g)" style puts the weight at the end.
        guard let match = regex.matches(in: serving, range: range).last,
              let number = Range(match.range(at: 1), in: serving) else { return nil }
        return Double(serving[number].replacingOccurrences(of: ",", with: "."))
    }
}
