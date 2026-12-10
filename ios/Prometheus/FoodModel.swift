import Foundation

/// A food per 100 g (or 100 mL), as the catalog stores it. Custom foods carry their own id in `custom`.
struct CatalogFood: Decodable, Identifiable {
    let name: String
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let label: String
    let grams: Double
    let milliliters: Double?
    var custom: String? = nil
    /// Where the food came from, as the local store keys it: "staple:…", "cached:…", "fdc:123", "off:0123…".
    var origin: String = ""
    var barcode: String? = nil
    /// When it was last logged (seconds since 1970), 0 if never.
    var used: Double = 0
    /// A custom food saved without a weight can only be portioned in servings.
    var servingsOnly = false

    var id: String { custom ?? (origin.isEmpty ? "\(name)|\(label)|\(kcal)" : origin) }
    var serving: Double { milliliters ?? (grams > 0 ? grams : 100) }

    init(name: String, kcal: Double, protein: Double, carbs: Double, fat: Double, label: String, grams: Double,
         milliliters: Double? = nil, custom: String? = nil) {
        self.name = name; self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
        self.label = label; self.grams = grams; self.milliliters = milliliters; self.custom = custom
    }

    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        name = try row.decode(String.self)
        kcal = try row.decode(Double.self)
        protein = try row.decode(Double.self)
        carbs = try row.decode(Double.self)
        fat = try row.decode(Double.self)
        label = try row.decode(String.self)
        grams = try row.decode(Double.self)
        milliliters = row.isAtEnd ? nil : try row.decodeIfPresent(Double.self)
    }

    /// Calories for one serving, as shown on a search result.
    var servingKcal: Int { Int((kcal * serving / 100).rounded()) }
    var summary: String {
        let size = label.isEmpty || label.caseInsensitiveCompare("none") == .orderedSame ? "\(serving.formatted(.number.precision(.fractionLength(0...1)))) \(milliliters == nil ? "g" : "mL")" : label
        return "\(servingKcal) kcal · \(size)"
    }

    var units: [(String, Double)] {
        var result: [(String, Double)] = [("Servings", serving)]
        if servingsOnly { return result }
        if let cups = label.range(of: #"^\d+(\.\d+)?(?= cups?\b)"#, options: [.regularExpression, .caseInsensitive]),
           let amount = Double(label[cups]), amount > 0 {
            result.append(("Cups", serving / amount))
        }
        result.append(milliliters != nil ? ("mL", 1) : ("Grams", 1))
        return result
    }
}

extension CatalogFood {
    /// A custom food in catalog form (per 100 g of its serving), so search, portions and logging treat it like any other.
    init?(custom food: [String: Any]) {
        guard let id = food["id"] as? String, let name = food["name"] as? String,
              let kcal = food["kcal"] as? Double else { return nil }
        let base = (food["grams"] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 100
        let per100 = 100 / base
        let serving = (food["serving"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "1 serving"
        self.init(name: name, kcal: kcal * per100, protein: (food["p"] as? Double ?? 0) * per100,
                  carbs: (food["c"] as? Double ?? 0) * per100, fat: (food["f"] as? Double ?? 0) * per100,
                  label: serving, grams: base, custom: id)
        servingsOnly = (food["grams"] as? Double ?? 0) <= 0
    }
}

/// Search words and barcodes.
enum Catalog {
    static func terms(_ value: String) -> [String] {
        value.lowercased().replacingOccurrences(of: #"\boat[-\s]*milk\b"#, with: "oat milk", options: .regularExpression)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    static func matches(_ name: String, _ query: [String]) -> Bool {
        let words = terms(name)
        return query.allSatisfy { token in words.contains { $0.hasPrefix(token) } }
    }

    static func barcode(_ text: String) -> String? {
        guard [8, 12, 13, 14].contains(text.count), text.allSatisfy({ "0123456789".contains($0) })
        else { return nil }
        let value = String(text.drop(while: { $0 == "0" }))
        return value.isEmpty ? nil : value
    }
}

