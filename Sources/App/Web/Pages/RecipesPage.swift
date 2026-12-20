import Elementary
import Foundation

/// The start page: search, sort, random and new-recipe buttons above the recipe cards.
struct RecipesPage: HTML {
    let nav: NavContext
    let grid: RecipeGrid
    let sort: RecipeSort
    let texts: Texts

    private var query: String { grid.query ?? "" }

    private func label(_ sort: RecipeSort) -> String {
        switch sort {
        case .newest: texts.sortNewest
        case .title: texts.sortTitle
        case .rating: texts.sortRating
        }
    }

    var body: some HTML {
        PageLayout(title: texts.recipesTitle, nav: nav, texts: texts) {
            h1(.class("visually-hidden")) { texts.recipesTitle }
            form(.class("toolbar"), .method(.get), .action("/"), .role("search"),
                 .custom(name: "hx-get", value: "/"), .custom(name: "hx-target", value: "#recipe-grid"),
                 .custom(name: "hx-select", value: "#recipe-grid"), .custom(name: "hx-swap", value: "outerHTML"),
                 .custom(name: "hx-trigger", value: "input changed delay:300ms from:input[name=q], change from:select, search"),
                 .custom(name: "hx-push-url", value: "true")) {
                input(.type(.search), .name("q"), .value(query), .placeholder(texts.searchPlaceholder),
                      .custom(name: "aria-label", value: texts.searchLabel), .custom(name: "autocomplete", value: "off"))
                select(.name("sort"), .custom(name: "aria-label", value: texts.sortLabel)) {
                    for option in RecipeSort.allCases {
                        Elementary.option(.value(option.rawValue)) { label(option) }
                            .attributes(.selected, when: option == sort)
                    }
                }
                if !grid.collectionIsEmpty {
                    a(.class("button"), .href(randomLink)) { "🎲 \(texts.random)" }
                }
                a(.class("button primary"), .href("/recipes/new")) { "+ \(texts.navNewRecipe)" }
            }
            grid
        }
    }

    private var randomLink: String {
        guard !query.isEmpty else { return "/random" }
        return "/random?q=" + (query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(.init(charactersIn: "&+=#"))) ?? "")
    }
}
