import Foundation
import Security

/// Online food lookups that fill in what the on-device store doesn't have:
/// USDA FoodData Central (Foundation, SR Legacy, Survey, Branded) and Open Food Facts.
/// Both run in parallel; a failure in one never hides the other, and nothing here blocks typing.
enum OnlineFoods {
    struct Result {
        var foods: [CatalogFood] = []
        var offline = false
        /// FoodData Central refused for too many requests (DEMO_KEY is shared and tightly limited).
        var rateLimited = false
    }

    enum Failure: Error { case rateLimited, notFound }

    static let userAgent = "Prometheus-iOS/1.0"

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept": "application/json"]
        return URLSession(configuration: configuration)
    }()

    // MARK: Search

    static func search(_ query: String, apiKey: String? = FoodAPIKey.current) async -> Result {
        async let usda = attempt { try await fdcSearch(query, apiKey: apiKey) }
        async let openFood = attempt { try await offSearch(query) }
        let (fdc, off) = await (usda, openFood)
        var result = Result()
        result.rateLimited = (fdc.error as? Failure) == .rateLimited
        result.offline = isOffline(fdc.error) && isOffline(off.error)
        // Alternate the two sources so neither buries the other.
        let a = fdc.foods, b = off.foods
        for index in 0..<max(a.count, b.count) {
            if index < a.count { result.foods.append(a[index]) }
            if index < b.count { result.foods.append(b[index]) }
        }
        return result
    }

    /// Barcode lookup: Open Food Facts first, then FoodData Central's branded foods by GTIN.
    static func barcode(_ code: String, apiKey: String? = FoodAPIKey.current) async throws -> CatalogFood? {
        var lastError: Error?
        do { if let food = try await offProduct(code) { return food } } catch { lastError = error }
        do { if let food = try await fdcBarcode(code, apiKey: apiKey) { return food } } catch { lastError = error }
        if let lastError, isOffline(lastError) { throw lastError }
        return nil
    }

    static func isOffline(_ error: Error?) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost,
                .cannotConnectToHost, .timedOut, .internationalRoamingOff].contains(error.code)
    }

    private static func attempt(_ work: () async throws -> [CatalogFood]) async -> (foods: [CatalogFood], error: Error?) {
        do { return (try await work(), nil) } catch { return ([], error) }
    }

    // MARK: FoodData Central

    private static func fdcURL(_ query: String, apiKey: String?, types: String, size: Int) -> URL? {
        var components = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")
        components?.queryItems = [
            URLQueryItem(name: "api_key", value: (apiKey?.isEmpty == false ? apiKey : nil) ?? "DEMO_KEY"),
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "pageSize", value: String(size)),
            URLQueryItem(name: "dataType", value: types),
        ]
        return components?.url
    }

    static func fdcSearch(_ query: String, apiKey: String?) async throws -> [CatalogFood] {
        guard let url = fdcURL(query, apiKey: apiKey, types: "Foundation,SR Legacy,Survey (FNDDS),Branded", size: 25)
        else { return [] }
        return parseFDC(try await get(url))
    }

    private static func fdcBarcode(_ code: String, apiKey: String?) async throws -> CatalogFood? {
        guard let url = fdcURL(code, apiKey: apiKey, types: "Branded", size: 5) else { return nil }
        let digits = code.drop { $0 == "0" }
        return parseFDC(try await get(url)).first { ($0.barcode ?? "").drop { $0 == "0" } == digits }
    }

    /// FoodData Central search results: nutrients are per 100 g (or 100 mL) for every data type.
    static func parseFDC(_ data: Data) -> [CatalogFood] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let foods = json["foods"] as? [[String: Any]] else { return [] }
        return foods.compactMap { item in
            guard let id = item["fdcId"] as? Int, let description = item["description"] as? String,
                  let nutrients = item["foodNutrients"] as? [[String: Any]] else { return nil }
            var values: [Int: Double] = [:]
            for nutrient in nutrients {
                guard let key = nutrient["nutrientId"] as? Int else { continue }
                let value = (nutrient["value"] as? Double) ?? (nutrient["value"] as? Int).map(Double.init)
                if let value, (nutrient["unitName"] as? String)?.uppercased() != "KJ" { values[key] = value }
            }
            guard let kcal = values[1008] ?? values[2047] ?? values[2048] else { return nil }
            let brand = ((item["brandName"] as? String) ?? (item["brandOwner"] as? String) ?? "")
                .trimmingCharacters(in: .whitespaces)
            let unit = (item["servingSizeUnit"] as? String ?? "").lowercased()
            let size = (item["servingSize"] as? Double) ?? (item["servingSize"] as? Int).map(Double.init)
            let household = (item["householdServingFullText"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            let liquid = unit == "ml" || unit == "mlt"
            let weight = size.flatMap { $0 > 0 && (unit == "g" || unit == "grm" || liquid) ? $0 : nil }
            var food = CatalogFood(name: brand.isEmpty ? tidy(description) : "\(brand.uppercased()) · \(tidy(description))",
                                   kcal: kcal, protein: values[1003] ?? 0, carbs: values[1005] ?? 0, fat: values[1004] ?? 0,
                                   label: household.isEmpty ? (weight == nil ? "100 g" : "1 serving") : household,
                                   grams: liquid ? 100 : (weight ?? 100), milliliters: liquid ? weight : nil)
            food.origin = "fdc:\(id)"
            food.barcode = (item["gtinUpc"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return food
        }
    }

    // MARK: Open Food Facts

    private static let offFields = "code,product_name,product_name_en,brands,nutriments,serving_size,serving_quantity"

    static func offSearch(_ query: String) async throws -> [CatalogFood] {
        var components = URLComponents(string: "https://search.openfoodfacts.org/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "page_size", value: "20"),
                                  URLQueryItem(name: "langs", value: "en"), URLQueryItem(name: "fields", value: offFields)]
        guard let url = components?.url else { return [] }
        return parseOFFSearch(try await get(url))
    }

    private static func offProduct(_ code: String) async throws -> CatalogFood? {
        guard let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=\(offFields)")
        else { return nil }
        return parseOFFProduct(try await get(url, allowNotFound: true))
    }

    static func parseOFFSearch(_ data: Data) -> [CatalogFood] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let items = (json["hits"] as? [[String: Any]]) ?? (json["products"] as? [[String: Any]]) ?? []
        return items.compactMap(offFood)
    }

    static func parseOFFProduct(_ data: Data) -> CatalogFood? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["status"] as? Int) == 1, let product = json["product"] as? [String: Any] else { return nil }
        return offFood(product)
    }

    private static func offFood(_ item: [String: Any]) -> CatalogFood? {
        let name = ((item["product_name_en"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? item["product_name"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let code = item["code"] as? String, let nutriments = item["nutriments"] as? [String: Any]
        else { return nil }
        func number(_ key: String) -> Double? {
            (nutriments[key] as? Double) ?? (nutriments[key] as? Int).map(Double.init) ?? (nutriments[key] as? String).flatMap(Double.init)
        }
        guard let kcal = number("energy-kcal_100g") ?? number("energy_100g").map({ $0 / 4.184 }) else { return nil }
        let brands: String
        if let list = item["brands"] as? [String] {   // search API: ["xx:Chobani"]
            brands = list.first.map { $0.replacingOccurrences(of: #"^[a-z]{2}:"#, with: "", options: .regularExpression) } ?? ""
        } else {
            brands = (item["brands"] as? String)?.split(separator: ",").first.map(String.init) ?? ""
        }
        let serving = (item["serving_size"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let quantity = (item["serving_quantity"] as? Double) ?? (item["serving_quantity"] as? Int).map(Double.init)
            ?? (item["serving_quantity"] as? String).flatMap(Double.init)
        let liquid = serving.range(of: #"\d\s*ml\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let size = quantity.flatMap { $0 > 0 && $0 < 5000 ? $0 : nil }
        let brand = brands.trimmingCharacters(in: .whitespaces)
        var food = CatalogFood(name: brand.isEmpty ? name : "\(brand.uppercased()) · \(name)",
                               kcal: kcal, protein: number("proteins_100g") ?? 0, carbs: number("carbohydrates_100g") ?? 0,
                               fat: number("fat_100g") ?? 0, label: serving.isEmpty ? "100 g" : serving,
                               grams: liquid ? 100 : (size ?? 100), milliliters: liquid ? size : nil)
        food.origin = "off:\(code)"
        food.barcode = code
        return food
    }

    // MARK: Shared

    private static func get(_ url: URL, allowNotFound: Bool = false) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw Failure.rateLimited }
        if status == 403, String(data: data, encoding: .utf8)?.contains("OVER_RATE_LIMIT") == true { throw Failure.rateLimited }
        if allowNotFound, status == 404 { return data }
        guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
        return data
    }

    /// "CHICKEN BREAST, GRILLED" reads as "Chicken breast, grilled".
    static func tidy(_ text: String) -> String {
        let letters = text.filter(\.isLetter)
        guard !letters.isEmpty, letters == letters.uppercased() else { return text }
        let lower = text.lowercased()
        return lower.prefix(1).uppercased() + lower.dropFirst()
    }

    /// Online results that the store already has (same barcode or same name) are dropped.
    static func dedupe(_ online: [CatalogFood], against local: [CatalogFood]) -> [CatalogFood] {
        func key(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }
        var names = Set(local.map { key($0.name) }), codes = Set(local.compactMap { $0.barcode?.drop { $0 == "0" } }.map(String.init))
        var origins = Set(local.map(\.origin))
        return online.filter { food in
            let code = food.barcode.map { String($0.drop { $0 == "0" }) }
            guard !origins.contains(food.origin), !names.contains(key(food.name)), code.map({ !codes.contains($0) }) ?? true
            else { return false }
            origins.insert(food.origin); names.insert(key(food.name)); if let code { codes.insert(code) }
            return true
        }
    }
}

/// The USDA FoodData Central API key, kept in the Keychain on this device only: never in UserDefaults,
/// the log, backups or exports. Without one the shared DEMO_KEY is used, which runs out quickly.
enum FoodAPIKey {
    private static let service = "Prometheus.FoodDataCentral"
    private static let account = "api-key"

    static var current: String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return remove() }
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func remove() -> Bool {
        let status = SecItemDelete(base as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
}
