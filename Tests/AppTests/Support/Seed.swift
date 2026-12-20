@testable import App
import Fluent
import Foundation
import VaporTesting

/// Creates a recipe directly in the database.
@discardableResult
func seedRecipe(_ app: Application, title: String, ingredients: [String] = [], by user: User,
                createdAt: Date = .now, imageFile: String? = nil) async throws -> Recipe {
    let input = RecipeInput(title: title, ingredients: ingredients.map { RecipeItem(text: $0, isHeading: false) })
    let recipe = try await RecipeService(db: app.db, texts: .de).create(input, by: user, imageFile: imageFile)
    recipe.createdAt = createdAt
    try await recipe.save(on: app.db)
    return recipe
}
