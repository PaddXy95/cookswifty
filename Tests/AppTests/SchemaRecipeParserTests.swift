@testable import App
import Foundation
import Testing

func fixture(_ name: String, _ ext: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures/import"))
    return try Data(contentsOf: url)
}

@Suite("SchemaRecipeParser")
struct SchemaRecipeParserTests {
    let page = URL(string: "https://test.example/dal")!

    func html(_ name: String) throws -> String { String(decoding: try fixture(name, "html"), as: UTF8.self) }

    @Test func graphWithRecipeNode() throws {
        let recipes = SchemaRecipeParser.recipes(inHTML: try html("schema-graph"), pageURL: page)
        let recipe = try #require(recipes.first)
        #expect(recipes.count == 1)
        #expect(recipe.input.title == "Linsen-Dal mit Spinat")
        #expect(recipe.input.description == "Würzig & schnell.")
        #expect(recipe.input.ingredients.count == 6)
        #expect(recipe.input.ingredients[0] == RecipeItem(text: "250 g rote Linsen", isHeading: false))
        #expect(recipe.input.instructions.map(\.text) == ["Zwiebel und Knoblauch fein hacken und anschwitzen.",
                                                          "Linsen, Kokosmilch und Curry dazugeben, 20 Minuten köcheln.",
                                                          "Spinat unterheben und abschmecken."])
        #expect(recipe.input.prepMinutes == 15)
        #expect(recipe.input.cookMinutes == 40)
        #expect(recipe.input.totalMinutes == 55)
        #expect(recipe.input.servings == "4 Portionen")
        #expect(recipe.input.sourceURL == "https://test.example/dal")
        #expect(recipe.imageURLs == [URL(string: "https://test.example/bilder/dal.jpg")!])
        #expect(recipe.stars == nil)
        #expect(recipe.notes.isEmpty)
    }

    @Test func typeAsArrayAndSectionsBecomeHeadings() throws {
        let recipe = try #require(SchemaRecipeParser.recipes(inHTML: try html("schema-sections"), pageURL: page).first)
        #expect(recipe.input.title == "Apfelkuchen")
        #expect(recipe.input.sourceURL == "https://test.example/apfelkuchen")
        #expect(recipe.input.instructions == [
            RecipeItem(text: "Teig", isHeading: true), RecipeItem(text: "Mehl und Butter verkneten.", isHeading: false),
            RecipeItem(text: "Belag", isHeading: true), RecipeItem(text: "Äpfel schälen.", isHeading: false),
            RecipeItem(text: "Backen.", isHeading: false),
        ])
        #expect(recipe.input.ingredients.map(\.text) == ["200 g Mehl", "100 g Butter", "1 kg Äpfel"])
        #expect(recipe.input.servings == "12")
        #expect(recipe.imageURLs.first == URL(string: "https://test.example/a-large.jpg"))
    }

    @Test func unreadableTimeIsNoted() throws {
        let recipe = try #require(SchemaRecipeParser.recipes(inHTML: try html("schema-sections"), pageURL: page).first)
        #expect(recipe.input.totalMinutes == nil)
        #expect(recipe.notes.contains(.timeUnreadable))
    }

    @Test func noRecipeGivesEmpty() {
        #expect(SchemaRecipeParser.recipes(inHTML: "<html><head><script type=\"application/ld+json\">{\"@type\":\"WebPage\"}</script></head></html>", pageURL: page).isEmpty)
        #expect(SchemaRecipeParser.recipes(inHTML: "<html>nothing</html>", pageURL: page).isEmpty)
    }

    @Test func jsonFileArrayWithIndexedInstructions() throws {
        let recipes = SchemaRecipeParser.recipes(inJSON: try fixture("schema-array", "json"), pageURL: nil)
        #expect(recipes.map(\.input.title) == ["Pfannkuchen", "Gurkensalat"])
        #expect(recipes[0].input.instructions.map(\.text) == ["Alles verrühren.", "In der Pfanne ausbacken."])
        #expect(recipes[0].imageURLs == [URL(string: "https://test.example/p.jpg")!])
        #expect(recipes[0].input.sourceURL == nil)
        #expect(recipes[1].input.instructions.map(\.text) == ["Gurke hobeln.", "Salzen."])
    }

    @Test func singleQuotedScriptTypeAndCase() {
        let html = "<script type='application/ld+json'>{\"@type\":\"recipe\",\"name\":\"Tee\",\"recipeInstructions\":\"Aufgießen.\"}</script>"
        #expect(SchemaRecipeParser.recipes(inHTML: html, pageURL: page).first?.input.title == "Tee")
    }

    @Test func unclosedScriptBlocksStayLinear() {
        let page = String(repeating: "<script type=\"application/ld+json\">{", count: 60_000)
        let elapsed = ContinuousClock().measure { _ = SchemaRecipeParser.recipes(inHTML: page, pageURL: self.page) }
        #expect(elapsed < .seconds(2), "took \(elapsed)")
        let noClose = String(repeating: "<script", count: 200_000)
        let elapsed2 = ContinuousClock().measure { _ = SchemaRecipeParser.recipes(inHTML: noClose, pageURL: self.page) }
        #expect(elapsed2 < .seconds(2), "took \(elapsed2)")
    }
}
