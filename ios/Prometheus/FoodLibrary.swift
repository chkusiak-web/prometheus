import Foundation

/// The app's side of the food store: bundled staples, the one-time move of the old log in,
/// custom foods kept in step, and search ranking.
enum FoodLibrary {
    /// Opens the store if needed, moves the log in once, then mirrors the custom foods.
    @MainActor
    static func prepare(_ log: NativeLog) async {
        let custom = log.customFoods, logged = log.food
        do {
            try await FoodDatabase.shared.open(staples: staples)
            if await FoodDatabase.shared.migrated { try await FoodDatabase.shared.replaceCustom(custom) }
            else { try await FoodDatabase.shared.migrate(customFoods: custom, logged: logged) }
        } catch {
            #if DEBUG
            print("Food store:", error)
            #endif
        }
    }

    /// On-device matches: foods you've logged lead (most recent first), the rest in FoodRank order.
    static func search(_ terms: [String]) async -> [CatalogFood] {
        guard (try? await FoodDatabase.shared.open(staples: staples)) != nil,
              let found = try? await FoodDatabase.shared.search(terms) else { return [] }
        let used = found.filter { $0.used > 0 }.sorted { $0.used > $1.used }
        let rest = FoodRank.sorted(found.filter { $0.used == 0 }, terms: terms, name: \.name, kcal: \.kcal)
        return used + rest
    }

    /// FoodStaples.json: ~1,500 everyday foods picked from USDA survey and SR Legacy data (scripts/build_food_staples.py).
    static func staples() -> [CatalogFood] {
        guard let url = Bundle.main.url(forResource: "FoodStaples", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([CatalogFood].self, from: data) else { return [] }
        return rows
    }
}
