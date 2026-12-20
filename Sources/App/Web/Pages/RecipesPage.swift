import Elementary
import Foundation

/// The start page: title, search and sort chips (one GET form, live via htmx) above the recipe cards. Dice and
/// new recipe live in the header.
struct RecipesPage: HTML {
    let nav: NavContext
    let grid: RecipeGrid
    let sort: RecipeSort
    let texts: Texts

    private func sortName(_ sort: RecipeSort) -> String {
        switch sort {
        case .newest: texts.sortNewest
        case .title: texts.sortTitle
        case .rating: texts.sortRating
        }
    }

    var body: some HTML {
        PageLayout(title: texts.recipesTitle, nav: nav, texts: texts) {
            form(.class("list-head"), .method(.get), .action("/"), .role("search"),
                 .custom(name: "hx-get", value: "/"), .custom(name: "hx-target", value: "#recipe-grid"),
                 .custom(name: "hx-select", value: "#recipe-grid"), .custom(name: "hx-swap", value: "outerHTML"),
                 .custom(name: "hx-trigger", value: "input changed delay:300ms from:input[name=q], change from:input[name=sort], search"),
                 .custom(name: "hx-push-url", value: "true")) {
                h1 { texts.recipesTitle }
                label(.class("search")) {
                    Icon(name: .search, size: 18)
                    input(.type(.search), .name("q"), .value(grid.query ?? ""), .placeholder(texts.searchPlaceholder),
                          .custom(name: "aria-label", value: texts.searchLabel), .custom(name: "autocomplete", value: "off"))
                }
                fieldset(.class("chips"), .style("border: 0; padding: 0; margin: 0")) {
                    legend(.class("visually-hidden")) { texts.sortLabel }
                    for option in RecipeSort.allCases {
                        label(.class("chip")) {
                            input(.type(.radio), .name("sort"), .value(option.rawValue))
                                .attributes(.checked, when: option == sort)
                            span { sortName(option) }
                        }
                    }
                }
                noscript { button(.type(.submit)) { texts.searchLabel } }
            }
            grid
        }
    }
}
