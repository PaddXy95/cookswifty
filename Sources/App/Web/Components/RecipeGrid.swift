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
                        RecipeCard(recipe: recipe, texts: texts)
                    }
                }
            }
        }
    }
}

/// One card: image (or placeholder) with the average as badge, title, time and servings.
struct RecipeCard: HTML {
    let recipe: RecipeSummary
    let texts: Texts

    var body: some HTML {
        a(.class("card"), .href("/recipes/\(recipe.id.uuidString)")) {
            div(.class("card-media")) {
                if let image = recipe.imageFile {
                    img(.class("card-image"), .src("/images/\(image)"), .alt(""), .custom(name: "loading", value: "lazy"),
                        .custom(name: "decoding", value: "async"))
                } else {
                    div(.class("card-placeholder")) { Icon(name: .bowl, size: 40) }
                }
                if let stars = recipe.myStars {
                    span(.class("badge"), .custom(name: "aria-label", value: texts.myStars(stars))) { "★ \(stars)" }
                }
            }
            div(.class("card-body")) {
                span(.class("card-title")) { recipe.title }
                if recipe.minutes != nil || recipe.servings != nil {
                    span(.class("card-meta")) {
                        if let minutes = recipe.minutes {
                            span {
                                Icon(name: .clock, size: 14)
                                texts.minutes(minutes)
                            }
                        }
                        if let servings = recipe.servings {
                            span {
                                Icon(name: .users, size: 14)
                                // A bare number gets its unit, so the people icon reads as servings.
                                span { servings.allSatisfy(\.isNumber) ? texts.servingsCount(servings) : servings }
                            }
                        }
                    }
                }
            }
        }
    }
}
