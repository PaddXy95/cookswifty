@testable import App
import Foundation
import Testing

@Suite("MealieParser")
struct MealieParserTests {
    func object(_ name: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: try fixture(name, "json")) as? [String: Any])
    }

    @Test func camelCaseExport() throws {
        let object = try object("mealie-camel")
        #expect(MealieRecipeParser.isMealie(object))
        let recipe = try #require(MealieRecipeParser.recipe(from: object))
        #expect(recipe.input.title == "Käsespätzle")
        #expect(recipe.input.description == "Wie bei Oma.\n\nTipp: Mit Röstzwiebeln servieren.")
        #expect(recipe.input.servings == "4 Portionen")
        #expect(recipe.input.prepMinutes == 20)
        #expect(recipe.input.cookMinutes == 40)
        #expect(recipe.input.totalMinutes == 60)
        #expect(recipe.input.sourceURL == "https://test.example/spaetzle")
        #expect(recipe.input.ingredients == [
            RecipeItem(text: "Teig", isHeading: true), RecipeItem(text: "400 g Mehl", isHeading: false),
            RecipeItem(text: "4 Eier", isHeading: false), RecipeItem(text: "Käse", isHeading: true),
            RecipeItem(text: "200 g Bergkäse gerieben", isHeading: false),
        ])
        #expect(recipe.input.instructions == [
            RecipeItem(text: "Teig schlagen, bis er Blasen wirft.", isHeading: false),
            RecipeItem(text: "Fertigstellen", isHeading: true),
            RecipeItem(text: "Spätzle schaben und mit Käse schichten.", isHeading: false),
        ])
        #expect(recipe.stars == 4)
        #expect(recipe.comments.map(\.username) == ["Anna", "unbekannt"])
        #expect(recipe.comments[0].text == "Super lecker!")
        #expect(recipe.comments[0].createdAt != nil)
        #expect(recipe.createdAt != nil)
    }

    @Test func snakeCaseExportGivesTheSameRecipe() throws {
        let camel = try #require(MealieRecipeParser.recipe(from: try object("mealie-camel")))
        let snake = try #require(MealieRecipeParser.recipe(from: try object("mealie-snake")))
        #expect(snake == camel)
    }

    @Test func freeTextTimesWithoutSeconds() throws {
        var object = try object("mealie-camel")
        for key in ["totalTimeSeconds", "prepTimeSeconds", "performTimeSeconds", "performTime"] { object[key] = nil }
        object["cookTime"] = "35 Minuten"
        let recipe = try #require(MealieRecipeParser.recipe(from: object))
        #expect(recipe.input.prepMinutes == 20)
        #expect(recipe.input.cookMinutes == 35)
        #expect(recipe.input.totalMinutes == 60)
    }

    @Test func ratingRoundsToStars() throws {
        var object = try object("mealie-camel")
        object["rating"] = 4.5
        #expect(MealieRecipeParser.recipe(from: object)?.stars == 5)
        object["rating"] = 0
        #expect(MealieRecipeParser.recipe(from: object)?.stars == nil)
        object["rating"] = NSNull()
        #expect(MealieRecipeParser.recipe(from: object)?.stars == nil)
    }

    @Test func missingTitleIsNil() throws {
        var object = try object("mealie-camel")
        object["name"] = "  "
        #expect(MealieRecipeParser.recipe(from: object) == nil)
    }

    @Test func schemaObjectIsNotMealie() {
        #expect(!MealieRecipeParser.isMealie(["@type": "Recipe", "name": "x"]))
    }
}
