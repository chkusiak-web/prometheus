import XCTest

/// OCR-style text in the layouts the label scan and screenshot import meet.
final class NutritionParserTests: XCTestCase {
    func testUSLabelOneLinePerNutrient() {
        let text = """
        Nutrition Facts
        8 servings per container
        Serving size 2/3 cup (55g)
        Amount per serving
        Calories 230
        % Daily Value*
        Total Fat 8g 10%
        Saturated Fat 1g 5%
        Trans Fat 0g
        Cholesterol 0mg 0%
        Sodium 160mg 7%
        Total Carbohydrate 37g 13%
        Dietary Fiber 4g 14%
        Total Sugars 12g
        Includes 10g Added Sugars 20%
        Protein 3g
        """
        let facts = NutritionParser.parse(text)
        XCTAssertEqual(facts.serving, "2/3 cup (55g)")
        XCTAssertEqual(facts.servingGrams, 55)
        XCTAssertEqual(facts.kcal, 230)
        XCTAssertEqual(facts.fat, 8)
        XCTAssertEqual(facts.carbs, 37)
        XCTAssertEqual(facts.protein, 3)
        XCTAssertEqual(facts.fiber, 4)
        XCTAssertEqual(facts.sugar, 12)
        XCTAssertEqual(facts.sodium, 160)
    }

    /// A web page screenshot: the calorie number sits above its label, the % column comes first.
    func testWebPageCaloriesAboveLabel() {
        let text = """
        Nutrition Facts
        Serving Size
        1 hot dog = 203g
        Amount Per Serving
        580
        Calories
        % Daily Value*
        53%
        Total Fat 34.5g
        Saturated Fat 6.5g
        Sodium 1620mg
        14%
        Total Carbohydrate 42g
        Dietary Fiber 1g
        Total Sugars 7g
        Includes 7g Added Sugars
        Protein 23g
        41 Net Carbs Per Serving
        """
        let facts = NutritionParser.parse(text)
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

    /// An app screen read as two columns: label on one line, value on the next.
    func testTwoColumnsReadAsSeparateLines() {
        let text = """
        Calories
        250
        Protein
        12 g
        Carbs
        30 g
        Fat
        9 g
        Fiber
        3 g
        Sugar
        5 g
        Sodium
        410 mg
        """
        let facts = NutritionParser.parse(text)
        XCTAssertEqual(facts.kcal, 250)
        XCTAssertEqual(facts.protein, 12)
        XCTAssertEqual(facts.carbs, 30)
        XCTAssertEqual(facts.fat, 9)
        XCTAssertEqual(facts.fiber, 3)
        XCTAssertEqual(facts.sugar, 5)
        XCTAssertEqual(facts.sodium, 410)
    }

    /// OCR boxes from two columns join into one line per row, left to right.
    func testBoxesOnTheSameRowJoin() {
        let boxes: [NutritionParser.TextBox] = [
            .init(text: "12g", x: 0.8, y: 0.20, width: 0.1, height: 0.04),
            .init(text: "Protein", x: 0.1, y: 0.21, width: 0.2, height: 0.04),
            .init(text: "Calories", x: 0.1, y: 0.10, width: 0.2, height: 0.05),
            .init(text: "250", x: 0.8, y: 0.10, width: 0.1, height: 0.05),
        ]
        XCTAssertEqual(NutritionParser.lines(from: boxes), ["Calories 250", "Protein 12g"])
        let facts = NutritionParser.parse(lines: NutritionParser.lines(from: boxes))
        XCTAssertEqual(facts.kcal, 250)
        XCTAssertEqual(facts.protein, 12)
    }

    /// European panel: energy in kJ and kcal, sodium given as salt is ignored, "Og" OCR slip.
    func testEnergyKilojoulesAndOcrSlips() {
        let text = """
        Nutrition per 100g
        Energy 1046kJ / 250kcal
        Fat 9.5g
        of which saturates 2g
        Carbohydrate 31g
        of which sugars Og
        Protein 8,5g
        """
        let facts = NutritionParser.parse(text)
        XCTAssertEqual(facts.kcal, 250)
        XCTAssertEqual(facts.fat, 9.5)
        XCTAssertEqual(facts.carbs, 31)
        XCTAssertEqual(facts.sugar, 0)
        XCTAssertEqual(facts.protein, 8.5)
    }

    func testNothingToReadFindsNothing() {
        XCTAssertFalse(NutritionParser.parse("Grocery list\nMilk\nEggs").hasNutrition)
    }

    func testDailyValueFootnoteIsNotCalories() {
        let text = """
        * The % Daily Value tells you how much a nutrient contributes to a daily diet. 2,000 calories a day is used for general nutrition advice.
        Calories 140
        """
        XCTAssertEqual(NutritionParser.parse(text).kcal, 140)
    }
}
