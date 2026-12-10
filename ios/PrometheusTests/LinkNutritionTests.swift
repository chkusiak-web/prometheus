import XCTest

/// Create food → From a link: schema.org first, then the page as text.
final class LinkNutritionTests: XCTestCase {
    /// Saved once from myfooddiary.com (Costco Food Court Hot Dog w/ Bun). Its JSON-LD has no nutrition,
    /// so this exercises the plain-text path on a real page.
    func testMyFoodDiaryFixture() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "myfooddiary-hot-dog-bun", withExtension: "html",
                                                            subdirectory: "Fixtures"))
        let facts = LinkNutrition.parse(html: try String(contentsOf: url, encoding: .utf8))
        XCTAssertEqual(facts.name, "Costco Food Court Hot Dog w/ Bun")
        XCTAssertEqual(facts.serving, "1 hot dog")
        XCTAssertEqual(facts.servingGrams, 203)
        XCTAssertEqual(facts.kcal, 580)
        XCTAssertEqual(facts.fat, 34.5)
        XCTAssertEqual(facts.carbs, 42)
        XCTAssertEqual(facts.protein, 23)
        XCTAssertEqual(facts.fiber, 1)
        XCTAssertEqual(facts.sugar, 7)
        XCTAssertEqual(facts.sodium, 1620)
    }

    func testRecipeJSONLD() {
        let html = """
        <html><head><title>Best Banana Bread | Some Kitchen</title>
        <script type="application/ld+json">
        {"@context":"https://schema.org","@graph":[{"@type":"WebPage","name":"x"},
         {"@type":"Recipe","name":"Best Banana Bread","nutrition":{"@type":"NutritionInformation",
          "servingSize":"1 slice (60 g)","calories":"196 kcal","fatContent":"6.5 g","carbohydrateContent":"32 g",
          "proteinContent":"3 g","fiberContent":"1.2 g","sugarContent":"17 g","sodiumContent":"220 mg"}}]}
        </script></head><body>Calories 999</body></html>
        """
        let facts = LinkNutrition.parse(html: html)
        XCTAssertEqual(facts.name, "Best Banana Bread")
        XCTAssertEqual(facts.serving, "1 slice (60 g)")
        XCTAssertEqual(facts.servingGrams, 60)
        XCTAssertEqual(facts.kcal, 196)
        XCTAssertEqual(facts.fat, 6.5)
        XCTAssertEqual(facts.carbs, 32)
        XCTAssertEqual(facts.protein, 3)
        XCTAssertEqual(facts.fiber, 1.2)
        XCTAssertEqual(facts.sugar, 17)
        XCTAssertEqual(facts.sodium, 220)
    }

    func testJSONLDSodiumInGrams() {
        let html = """
        <script type="application/ld+json">[{"@type":"Product","name":"Oat Bar",
        "nutrition":{"@type":"NutritionInformation","calories":190,"proteinContent":"4g","sodiumContent":"0.15 g"}}]</script>
        """
        let facts = LinkNutrition.parse(html: html)
        XCTAssertEqual(facts.name, "Oat Bar")
        XCTAssertEqual(facts.kcal, 190)
        XCTAssertEqual(facts.protein, 4)
        XCTAssertEqual(facts.sodium, 150)
    }

    func testMicrodata() {
        let html = """
        <div itemscope itemtype="https://schema.org/NutritionInformation">
          <meta itemprop="calories" content="320 calories">
          <span itemprop="proteinContent">21 g</span> <span itemprop="fatContent">12 g</span>
          <span itemprop="carbohydrateContent">30 g</span> <span itemprop="servingSize">1 bowl</span>
        </div>
        """
        let facts = LinkNutrition.parse(html: html)
        XCTAssertEqual(facts.kcal, 320)
        XCTAssertEqual(facts.protein, 21)
        XCTAssertEqual(facts.fat, 12)
        XCTAssertEqual(facts.carbs, 30)
        XCTAssertEqual(facts.serving, "1 bowl")
    }

    func testPlainTextTablePage() {
        let html = """
        <html><head><title>Chicken Burrito Nutrition Facts – Taqueria</title><style>td{color:red}</style></head><body>
        <table><tr><td>Calories</td><td>720</td></tr><tr><td>Total Fat</td><td>24g</td></tr>
        <tr><td>Sodium</td><td>1,480mg</td></tr><tr><td>Total Carbohydrates</td><td>88g</td></tr>
        <tr><td>Protein</td><td>41g</td></tr></table><script>var calories = 1;</script></body></html>
        """
        let facts = LinkNutrition.parse(html: html)
        XCTAssertEqual(facts.name, "Chicken Burrito Nutrition Facts")
        XCTAssertEqual(facts.kcal, 720)
        XCTAssertEqual(facts.fat, 24)
        XCTAssertEqual(facts.sodium, 1480)
        XCTAssertEqual(facts.carbs, 88)
        XCTAssertEqual(facts.protein, 41)
    }

    /// A page drawn by JavaScript arrives empty: nothing found, so the app offers the screenshot path.
    func testJavaScriptShellHasNothing() {
        let html = #"<html><head><title>Food</title></head><body><div id="root"></div><script src="/app.js"></script></body></html>"#
        XCTAssertFalse(LinkNutrition.parse(html: html).hasNutrition)
    }

    func testTitleCleanup() {
        XCTAssertEqual(LinkNutrition.title("<title>Nutrition Facts for Costco Food Court Hot Dog w/ Bun • MyFoodDiary&#174;</title>"),
                       "Costco Food Court Hot Dog w/ Bun")
    }
}
