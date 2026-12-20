import Elementary
import Foundation

/// The cards of the recipe list (`#recipe-grid`, swapped by the search).
struct RecipeGrid: HTML {
    let recipes: [RecipeSummary]
    let query: String?
    /// Whether the whole collection is empty (not just the search).
    let collectionIsEmpty: Bool
    let texts: Texts

    var body: some HTML {
        div(.id("recipe-grid")) {
            if collectionIsEmpty {
                div(.class("empty")) {
                    p { texts.emptyCollection }
                    p { a(.class("button primary"), .href("/recipes/new")) { texts.emptyCollectionAction } }
                }
            } else if recipes.isEmpty {
                p(.class("empty")) { texts.noResults(query ?? "") }
            } else {
                div(.class("recipe-grid")) {
                    for recipe in recipes {
                        a(.class("card"), .href("/recipes/\(recipe.id.uuidString)")) {
                            if let image = recipe.imageFile {
                                img(.class("card-image"), .src("/images/\(image)"), .alt(""), .custom(name: "loading", value: "lazy"))
                            } else {
                                div(.class("card-placeholder"), .custom(name: "aria-hidden", value: "true")) { "🍲" }
                            }
                            div(.class("card-body")) {
                                div(.class("card-title")) { recipe.title }
                                Stars(average: recipe.averageStars, count: recipe.ratingCount, texts: texts)
                            }
                        }
                    }
                }
            }
        }
    }
}
