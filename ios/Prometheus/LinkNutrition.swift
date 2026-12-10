import Foundation

/// Reads nutrition out of a web page's HTML: schema.org NutritionInformation in JSON-LD or microdata
/// first, then the page reduced to text and run through NutritionParser. Foundation only (unit tested).
enum LinkNutrition {
    static func parse(html: String) -> NutritionFacts {
        var facts = structured(html) ?? NutritionParser.parse(text(fromHTML: html))
        if facts.name.isEmpty { facts.name = title(html) }
        return facts
    }

    // MARK: schema.org

    private static func structured(_ html: String) -> NutritionFacts? {
        for block in captures(html, #"<script[^>]*application/ld\+json[^>]*>(.*?)</script>"#) {
            guard let data = decodeEntities(block).data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { continue }
            if let facts = nutrition(in: json) { return facts }
        }
        return microdata(html)
    }

    /// Walks JSON-LD (objects, arrays, @graph) for a "nutrition" object and the name beside it.
    private static func nutrition(in json: Any) -> NutritionFacts? {
        if let list = json as? [Any] {
            for item in list { if let facts = nutrition(in: item) { return facts } }
            return nil
        }
        guard let object = json as? [String: Any] else { return nil }
        let type = (object["@type"] as? String) ?? ((object["@type"] as? [String])?.first ?? "")
        var info: [String: Any]?
        if type == "NutritionInformation" { info = object }
        else if let nested = object["nutrition"] as? [String: Any] { info = nested }
        if let info {
            var facts = NutritionFacts()
            facts.kcal = number(info["calories"])
            facts.fat = number(info["fatContent"])
            facts.carbs = number(info["carbohydrateContent"])
            facts.protein = number(info["proteinContent"])
            facts.fiber = number(info["fiberContent"])
            facts.sugar = number(info["sugarContent"])
            facts.sodium = milligrams(info["sodiumContent"])
            let serving = (info["servingSize"] as? String) ?? ""
            facts.serving = serving.trimmingCharacters(in: .whitespaces)
            facts.servingGrams = NutritionFacts.grams(in: serving)
            if let name = object["name"] as? String, type != "NutritionInformation" { facts.name = decodeEntities(name) }
            if facts.hasNutrition { return facts }
        }
        for key in ["@graph", "mainEntity", "itemListElement"] {
            if let nested = object[key], let facts = nutrition(in: nested) { return facts }
        }
        return nil
    }

    /// <… itemprop="calories" content="250 calories"> or <span itemprop="proteinContent">5 g</span>
    private static func microdata(_ html: String) -> NutritionFacts? {
        func prop(_ name: String) -> String? {
            let content = captures(html, #"itemprop=["']\#(name)["'][^>]*content=["']([^"']+)["']"#).first
                ?? captures(html, #"content=["']([^"']+)["'][^>]*itemprop=["']\#(name)["']"#).first
            if let content { return content }
            return captures(html, #"itemprop=["']\#(name)["'][^>]*>([^<]+)<"#).first
        }
        var facts = NutritionFacts()
        facts.kcal = number(prop("calories"))
        facts.fat = number(prop("fatContent"))
        facts.carbs = number(prop("carbohydrateContent"))
        facts.protein = number(prop("proteinContent"))
        facts.fiber = number(prop("fiberContent"))
        facts.sugar = number(prop("sugarContent"))
        facts.sodium = milligrams(prop("sodiumContent"))
        if let serving = prop("servingSize") { facts.serving = serving; facts.servingGrams = NutritionFacts.grams(in: serving) }
        return facts.hasNutrition ? facts : nil
    }

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        guard let string = value as? String,
              let range = string.range(of: #"\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
        return Double(string[range])
    }

    private static func milligrams(_ value: Any?) -> Double? {
        guard let amount = number(value) else { return nil }
        if let string = value as? String,
           string.range(of: #"\d\s*g\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return amount * 1000 }
        return amount
    }

    // MARK: Plain text

    /// Drops scripts, styles and tags; block-level tags become line breaks so rows stay rows.
    static func text(fromHTML html: String) -> String {
        var text = html.replacingOccurrences(of: #"(?is)<(script|style|noscript|svg|head)\b.*?</\1>"#, with: " ",
                                             options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)<(br|/?(div|p|li|tr|h\d|table|section|ul|ol|dt|dd))\b[^>]*>"#,
                                         with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        text = decodeEntities(text)
        return text.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    static func title(_ html: String) -> String {
        let raw = captures(html, #"<meta[^>]*property=["']og:title["'][^>]*content=["']([^"']+)["']"#).first
            ?? captures(html, #"<title[^>]*>(.*?)</title>"#).first ?? ""
        var title = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        // "Nutrition Facts for X • Site" → "X"
        title = title.replacingOccurrences(of: #"(?i)^(nutrition\s+(facts|information)|calories)\s+(for|in)\s+"#,
                                           with: "", options: .regularExpression)
        if let cut = title.range(of: #"\s+[|•–—-]\s+[^|•–—-]+$"#, options: .regularExpression) { title = String(title[..<cut.lowerBound]) }
        return title
    }

    private static func captures(_ text: String, _ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    static func decodeEntities(_ text: String) -> String {
        var result = text
        for (entity, value) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'",
                                "&apos;": "'", "&reg;": "®", "&copy;": "©", "&bull;": "•", "&ndash;": "–", "&mdash;": "—"] {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        guard let regex = try? NSRegularExpression(pattern: #"&#(x?)([0-9a-fA-F]+);"#) else { return result }
        for match in regex.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed() {
            guard let whole = Range(match.range, in: result), let digits = Range(match.range(at: 2), in: result) else { continue }
            let hex = match.range(at: 1).length > 0
            if let code = UInt32(result[digits], radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                result.replaceSubrange(whole, with: String(Character(scalar)))
            }
        }
        return result
    }
}

/// Fetches a page (http/https only, no web view, no cookies) and reads it with LinkNutrition.
enum LinkImporter {
    enum Failure: Error { case badLink, unreadable }

    static func load(_ input: String) async throws -> NutritionFacts {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host != nil else { throw Failure.badLink }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Prometheus-iOS/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        let (data, response) = try await URLSession(configuration: configuration).data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count < 5_000_000,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { throw Failure.unreadable }
        let facts = await Task.detached { LinkNutrition.parse(html: html) }.value
        guard facts.hasNutrition else { throw Failure.unreadable }   // blocked, or drawn by JavaScript
        return facts
    }
}
