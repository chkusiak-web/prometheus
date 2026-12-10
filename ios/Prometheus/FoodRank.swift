import Foundation

/// Orders food search results so whole foods lead: "chicken" starts with chicken breast or meat,
/// not chicken fat, skin or a restaurant platter. Lower scores sort first.
enum FoodRank {
    /// Parts, fats and by-products that match a word but are rarely what someone means.
    static let sidelined: Set<String> = ["fat", "fats", "oil", "oils", "lard", "tallow", "grease", "drippings", "skin",
        "feet", "foot", "gizzard", "gizzards", "giblets", "liver", "livers", "heart", "hearts", "neck", "back", "spread",
        "bologna", "broth", "bouillon", "stock", "gravy", "flavor", "flavored", "seasoning", "extract", "substitute"]
    /// Words that mark a plain, everyday form of a food.
    static let everyday: Set<String> = ["breast", "meat", "cooked", "roasted", "grilled", "baked", "boiled", "raw",
        "fresh", "whole", "plain", "boneless", "skinless", "lean"]

    static func score(name: String, kcalPer100: Double, terms: [String]) -> Double {
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var score = Double(name.count) / 12
        if let first = words.first, terms.contains(where: { first.hasPrefix($0) }) { score -= 30 }
        else if words.prefix(2).contains(where: { word in terms.contains { word.hasPrefix($0) } }) { score -= 10 }
        let asked = Set(terms)
        if words.contains(where: { sidelined.contains($0) && !asked.contains($0) }) { score += 40 }
        score -= Double(min(4, words.filter(everyday.contains).count)) * 4
        if words.contains("breast") { score -= 6 }   // the cut most people mean by a bare meat name
        // Restaurant and brand names ("APPLEBEE'S, …") are written in capitals.
        if let first = name.split(separator: ",").first, first.count > 3, first == first.uppercased(),
           first.contains(where: \.isLetter) { score += 25 }
        if kcalPer100 >= 600 { score += 30 }
        return score
    }

    static func sorted<T>(_ items: [T], terms: [String], name: (T) -> String, kcal: (T) -> Double) -> [T] {
        items.map { ($0, score(name: name($0), kcalPer100: kcal($0), terms: terms)) }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }
}
