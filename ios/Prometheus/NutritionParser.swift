import Foundation

/// Reads nutrition from text: OCR of a US Nutrition Facts panel, a screenshot of a web page or app,
/// or a page's HTML reduced to text. Works line by line and handles three layouts:
///   "Total Fat 8g 10%"            label and value on one line
///   "Protein" / "5g"              value on the next line (two columns read as separate lines)
///   "580" / "Calories"            big calorie number above its label (labels and many sites)
/// Foundation only, so it runs on device, offline, and in unit tests.
enum NutritionParser {
    /// A recognised piece of text and where it sat (any coordinate space where y grows downwards).
    struct TextBox {
        var text: String
        var x: Double, y: Double, width: Double, height: Double
    }

    /// Joins OCR boxes that sit on the same row into one line, left to right, so a two-column
    /// layout ("Protein" … "5g") reads as "Protein 5g".
    static func lines(from boxes: [TextBox]) -> [String] {
        var rows: [[TextBox]] = []
        for box in boxes.sorted(by: { $0.y < $1.y }) {
            let mid = box.y + box.height / 2
            if let index = rows.lastIndex(where: { row in
                guard let first = row.first else { return false }
                let top = first.y, bottom = first.y + first.height
                return mid > top && mid < bottom
            }) { rows[index].append(box) }
            else { rows.append([box]) }
        }
        return rows.map { $0.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }
    }

    static func parse(_ text: String) -> NutritionFacts { parse(lines: text.components(separatedBy: .newlines)) }

    static func parse(lines raw: [String]) -> NutritionFacts {
        let lines = raw.map(clean).filter { !$0.isEmpty }
        var facts = NutritionFacts()
        facts.kcal = calories(lines)
        facts.fat = value(lines, label: #"\b(total\s+fat|fat|lipids?)\b"#,
                          skip: #"saturated|trans|poly|mono|from\s+fat|fat[- ]free|low[- ]fat"#)
        facts.carbs = value(lines, label: #"\b(total\s+carb\w*|carbohydrates?|carbs?)\b"#, skip: #"net\s+carb"#)
        facts.protein = value(lines, label: #"\bprotein\b"#)
        facts.fiber = value(lines, label: #"\b(dietary\s+)?fib(er|re)\b"#)
        facts.sugar = value(lines, label: #"\b(total\s+)?sugars?\b"#, skip: #"added|alcohol|includes"#)
        facts.sodium = value(lines, label: #"\bsodium\b"#, unit: .milligrams)
        let (serving, grams) = serving(lines)
        facts.serving = serving
        facts.servingGrams = grams
        return facts
    }

    // MARK: Pieces

    private enum Unit { case grams, milligrams }

    /// Common OCR slips on labels: "Og" for "0g", "O mg", curly quotes.
    private static func clean(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: #"(?<=\s|^)[Oo](?=\s?m?g\b)"#, with: "0", options: .regularExpression)
        text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        return text
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A number with an optional unit that is not a percentage. Returns the value and its unit.
    private static func amounts(in text: Substring) -> [(Double, String)] {
        let pattern = #"(<\s*)?(\d{1,3}(?:,\d{3})+|\d+(?:[.,]\d+)?)\s*(mg|mcg|µg|g|gr|kcal|cal|kj)?(?![\d%])(\s*%)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let string = String(text)
        return regex.matches(in: string, range: NSRange(string.startIndex..., in: string)).compactMap { match in
            if match.range(at: 4).location != NSNotFound { return nil }   // a % Daily Value
            guard let numberRange = Range(match.range(at: 2), in: string) else { return nil }
            var number = String(string[numberRange])
            number = number.range(of: #"^\d{1,3}(,\d{3})+$"#, options: .regularExpression) != nil
                ? number.replacingOccurrences(of: ",", with: "") : number.replacingOccurrences(of: ",", with: ".")
            guard let value = Double(number) else { return nil }
            let unit = Range(match.range(at: 3), in: string).map { string[$0].lowercased() } ?? ""
            return (value, unit)
        }
    }

    private static func firstAmount(_ text: Substring, unit: Unit) -> Double? {
        for (value, found) in amounts(in: text) {
            switch found {
            case "mcg", "µg", "kj", "kcal", "cal": continue
            case "mg": return unit == .milligrams ? value : value / 1000
            case "g", "gr": return unit == .milligrams ? value * 1000 : value
            default: return value
            }
        }
        return nil
    }

    /// A line that is only an amount ("12g", "230", "1,620 mg").
    private static func bare(_ line: String) -> Bool {
        matches(line, #"^<?\s*\d[\d.,]*\s*(mg|g|kcal|cal)?$"#)
    }

    private static func value(_ lines: [String], label: String, skip: String? = nil, unit: Unit = .grams) -> Double? {
        for (index, line) in lines.enumerated() {
            guard let range = line.range(of: label, options: [.regularExpression, .caseInsensitive]) else { continue }
            if let skip, matches(line, skip) { continue }
            if let found = firstAmount(line[range.upperBound...], unit: unit) { return found }
            // Two columns read as two lines: the value follows on the next line.
            if index + 1 < lines.count, bare(lines[index + 1]), let found = firstAmount(lines[index + 1][...], unit: unit) {
                return found
            }
        }
        return nil
    }

    private static func calories(_ lines: [String]) -> Double? {
        let skip = #"from\s+fat|a\s+day|daily|per\s+gram|2,?000\s+cal|diet"#
        for (index, line) in lines.enumerated() {
            guard matches(line, #"\b(calories|energy|kcal)\b"#), !matches(line, skip) else { continue }
            // "Energy 1046 kJ / 250 kcal": take the kcal figure.
            for (value, unit) in amounts(in: line[...]) where unit == "kcal" || unit == "cal" { return value }
            if let range = line.range(of: #"\b(calories|energy)\b"#, options: [.regularExpression, .caseInsensitive]),
               let found = amounts(in: line[range.upperBound...]).first(where: { $0.1.isEmpty })?.0 { return found }
            if let range = line.range(of: #"\b(calories|energy)\b"#, options: [.regularExpression, .caseInsensitive]),
               let found = amounts(in: line[..<range.lowerBound]).last(where: { $0.1.isEmpty })?.0 { return found }
            if index + 1 < lines.count, bare(lines[index + 1]), let found = amounts(in: lines[index + 1][...]).first?.0 { return found }
            if index > 0, bare(lines[index - 1]), let found = amounts(in: lines[index - 1][...]).first?.0 { return found }
        }
        return nil
    }

    /// "Serving size 2/3 cup (55g)", "Serving Size" + next line, or "1 hot dog = 203g".
    private static func serving(_ lines: [String]) -> (String, Double?) {
        for (index, line) in lines.enumerated() {
            if let range = line.range(of: #"serving\s+size:?"#, options: [.regularExpression, .caseInsensitive]) {
                var rest = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if rest.isEmpty || !matches(rest, #"\d"#), index + 1 < lines.count { rest = lines[index + 1] }
                if let equals = equalsServing(rest) { return equals }
                if matches(rest, #"\d"#) { return (rest, NutritionFacts.grams(in: rest)) }
            }
        }
        for line in lines { if let equals = equalsServing(line) { return equals } }
        return ("", nil)
    }

    /// "1 hot dog = 203g" (also when a page repeats the unit first: "hot dog 1 hot dog = 203g").
    private static func equalsServing(_ line: String) -> (String, Double?)? {
        let counted = #"^(?:.*?\s)?(\d+(?:[./]\d+)?\s*[^=\d]*?\S)\s*=\s*(\d+(?:\.\d+)?)\s*(g|ml)\b"#
        let plain = #"^(.*?\S)\s*=\s*(\d+(?:\.\d+)?)\s*(g|ml)\b"#
        let range = NSRange(line.startIndex..., in: line)
        guard let match = [counted, plain].lazy.compactMap({
                  try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }).compactMap({
                  $0.firstMatch(in: line, range: range) }).first,
              let name = Range(match.range(at: 1), in: line), let grams = Range(match.range(at: 2), in: line)
        else { return nil }
        return (String(line[name]), Double(line[grams]))
    }
}
