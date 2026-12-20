@testable import App
import Testing

@Suite("RecipeText")
struct RecipeTextTests {
    @Test func ingredientLinesAndHeadings() {
        #expect(RecipeText.ingredients(from: "# Teig\n200 g Mehl\n\n1 Ei\n") == [
            RecipeItem(text: "Teig", isHeading: true),
            RecipeItem(text: "200 g Mehl", isHeading: false),
            RecipeItem(text: "1 Ei", isHeading: false),
        ])
    }

    @Test func instructionBlocksAndHeadings() {
        #expect(RecipeText.instructions(from: "Ofen vorheizen.\n\n# Füllung\nÄpfel schälen\nund schneiden.") == [
            RecipeItem(text: "Ofen vorheizen.", isHeading: false),
            RecipeItem(text: "Füllung", isHeading: true),
            RecipeItem(text: "Äpfel schälen\nund schneiden.", isHeading: false),
        ])
    }

    @Test func multipleHashesAndSpacesAreTrimmed() {
        #expect(RecipeText.ingredients(from: "##   Soße  ") == [RecipeItem(text: "Soße", isHeading: true)])
    }

    @Test func windowsLineEndings() {
        #expect(RecipeText.instructions(from: "A\r\n\r\nB\r\nC") == [
            RecipeItem(text: "A", isHeading: false), RecipeItem(text: "B\nC", isHeading: false),
        ])
    }

    @Test func roundTrip() {
        let ingredients = "# Teig\n200 g Mehl\n1 Ei"
        #expect(RecipeText.text(ingredients: RecipeText.ingredients(from: ingredients)) == ingredients)
        let steps = "Ofen vorheizen.\n\n# Füllung\n\nÄpfel schälen\nund schneiden."
        #expect(RecipeText.text(instructions: RecipeText.instructions(from: steps)) == steps)
    }
}
