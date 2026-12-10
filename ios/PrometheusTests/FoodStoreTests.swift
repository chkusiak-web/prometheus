import XCTest

/// The on-device food store (SQLite FTS5) and the online result parsers.
final class FoodStoreTests: XCTestCase {
    private func staples() -> [CatalogFood] {
        [CatalogFood(name: "Banana, raw", kcal: 89, protein: 1.1, carbs: 22.8, fat: 0.3, label: "1 medium", grams: 118),
         CatalogFood(name: "Chicken breast, grilled without sauce, skin not eaten", kcal: 165, protein: 31, carbs: 0, fat: 3.6,
                     label: "1 breast", grams: 172),
         CatalogFood(name: "Chicken fat", kcal: 900, protein: 0, carbs: 0, fat: 100, label: "1 tbsp", grams: 13),
         CatalogFood(name: "Yogurt, Greek, nonfat milk, plain", kcal: 59, protein: 10, carbs: 3.6, fat: 0.4, label: "1 cup", grams: 245)]
    }

    private func openStore() async throws -> FoodDatabase {
        let store = FoodDatabase(url: nil)
        let rows = staples()
        try await store.open { rows }
        return store
    }

    func testPrefixSearchOverStaples() async throws {
        let store = try await openStore()
        let staples = try await store.count(source: "staple")
        XCTAssertEqual(staples, 4)
        let chicken = try await store.search(["chick"]).map(\.name)
        XCTAssertEqual(Set(chicken), ["Chicken breast, grilled without sauce, skin not eaten", "Chicken fat"])
        let yogurt = try await store.search(["greek", "yog"]).map(\.name)
        XCTAssertEqual(yogurt, ["Yogurt, Greek, nonfat milk, plain"])
        let none = try await store.search(["pizza"])
        XCTAssertTrue(none.isEmpty)
        // FTS syntax in a query is just text, never an error.
        let odd = try await store.search(["\"or", "near("])
        XCTAssertTrue(odd.isEmpty)
    }

    func testMigrationBringsInCustomAndLoggedFoods() async throws {
        let store = try await openStore()
        try await store.migrate(
            customFoods: [["id": "c1", "name": "Grandma lasagna", "serving": "1 square", "kcal": 480.0, "p": 28.0, "updated": 5.0]],
            logged: ["2026-12-01": [["id": "a", "name": "Turkey sandwich", "kcal": 560, "p": 30.0, "c": 50.0, "f": 20.0, "grams": 250.0],
                                    ["id": "b", "name": "Quick snack", "kcal": 200]]])   // no amount: can't be per 100 g
        let migrated = await store.migrated
        XCTAssertTrue(migrated)
        let lasagna = try await store.search(["lasagna"])
        XCTAssertEqual(lasagna.first?.custom, "c1")
        XCTAssertEqual(lasagna.first?.label, "1 square")
        let turkey = try await store.search(["turkey"])
        let sandwich = try XCTUnwrap(turkey.first)
        XCTAssertEqual(sandwich.kcal, 224, accuracy: 0.01)   // 560 kcal in 250 g
        XCTAssertEqual(sandwich.protein, 12, accuracy: 0.01)
        XCTAssertGreaterThan(sandwich.used, 0)
        let snack = try await store.search(["quick"])
        XCTAssertTrue(snack.isEmpty)
    }

    func testLoggedOnlineFoodIsCachedWithItsBarcode() async throws {
        let store = try await openStore()
        var bar = CatalogFood(name: "KIRKLAND · Protein bar", kcal: 380, protein: 35, carbs: 40, fat: 13, label: "1 bar", grams: 60)
        bar.origin = "off:0096619123456"
        bar.barcode = "0096619123456"
        try await store.remember(bar)
        let byName = try await store.search(["kirkland", "prot"])
        XCTAssertEqual(byName.first?.origin, "off:0096619123456")
        let byCode = try await store.food(barcode: "0096619123456")
        XCTAssertEqual(byCode?.name, "KIRKLAND · Protein bar")
        // Logging a staple marks it used without making a copy.
        let bananas = try await store.search(["banana"])
        var banana = try XCTUnwrap(bananas.first)
        XCTAssertEqual(banana.used, 0)
        try await store.remember(banana)
        let again = try await store.search(["banana"])
        banana = try XCTUnwrap(again.first)
        XCTAssertGreaterThan(banana.used, 0)
        let count = try await store.search(["banana"]).count
        XCTAssertEqual(count, 1)
    }

    func testCustomFoodsMirrorTheLog() async throws {
        let store = try await openStore()
        try await store.replaceCustom([["id": "c1", "name": "Overnight oats", "kcal": 350.0, "grams": 250.0]])
        let oats = try await store.search(["overnight"])
        XCTAssertEqual(oats.first?.kcal ?? 0, 140, accuracy: 0.01)
        try await store.replaceCustom([])
        let gone = try await store.search(["overnight"])
        XCTAssertTrue(gone.isEmpty)
    }

    // MARK: Online parsers (saved responses)

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testFoodDataCentralSearch() throws {
        let foods = OnlineFoods.parseFDC(try fixture("fdc-search-greek-yogurt"))
        XCTAssertEqual(foods.count, 3)
        let chobani = try XCTUnwrap(foods.first { $0.name.hasPrefix("CHOBANI") })
        XCTAssertEqual(chobani.name, "CHOBANI · Greek yogurt")
        XCTAssertEqual(chobani.kcal, 80)
        XCTAssertEqual(chobani.protein, 8.67, accuracy: 0.001)
        XCTAssertEqual(chobani.grams, 150)
        XCTAssertEqual(chobani.label, "1 CONTAINER")
        XCTAssertEqual(chobani.servingKcal, 120)
        XCTAssertEqual(chobani.barcode, "894700010038")
        XCTAssertTrue(chobani.origin.hasPrefix("fdc:"))
    }

    func testOpenFoodFactsSearchAndProduct() throws {
        let foods = OnlineFoods.parseOFFSearch(try fixture("off-search-greek-yogurt"))
        XCTAssertEqual(foods.first?.name, "CHOBANI · Greek Yogurt")
        XCTAssertEqual(foods.first?.grams, 160)
        XCTAssertEqual(foods.first?.label, "1 serving (160 g)")
        let nutella = try XCTUnwrap(OnlineFoods.parseOFFProduct(try fixture("off-product-3017620422003")))
        XCTAssertEqual(nutella.kcal, 539)
        XCTAssertEqual(nutella.origin, "off:3017620422003")
        XCTAssertNil(OnlineFoods.parseOFFProduct(Data(#"{"status":0,"status_verbose":"product not found"}"#.utf8)))
    }

    func testOnlineResultsDropWhatIsAlreadyLocal() {
        var local = CatalogFood(name: "Greek yogurt", kcal: 59, protein: 10, carbs: 4, fat: 0, label: "1 cup", grams: 245)
        local.barcode = "894700010038"
        var same = CatalogFood(name: "CHOBANI · Greek yogurt", kcal: 80, protein: 9, carbs: 11, fat: 0, label: "", grams: 150)
        same.barcode = "0894700010038"; same.origin = "fdc:1"
        var other = CatalogFood(name: "Greek Yogurt!", kcal: 80, protein: 9, carbs: 11, fat: 0, label: "", grams: 150)
        other.origin = "off:2"
        var fresh = CatalogFood(name: "FAGE · Total 0%", kcal: 54, protein: 10, carbs: 3, fat: 0, label: "", grams: 170)
        fresh.origin = "off:3"
        XCTAssertEqual(OnlineFoods.dedupe([same, other, fresh, fresh], against: [local]).map(\.origin), ["off:3"])
    }

    func testAllCapsNamesAreTidied() {
        XCTAssertEqual(OnlineFoods.tidy("CHICKEN BREAST, GRILLED"), "Chicken breast, grilled")
        XCTAssertEqual(OnlineFoods.tidy("Greek Yogurt"), "Greek Yogurt")
    }
}
