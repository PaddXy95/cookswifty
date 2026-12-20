import Elementary
import Foundation

/// A recipe: image, facts, ingredients, numbered steps, the action bar (with keep-screen-on) and the ratings.
struct RecipePage: HTML {
    let nav: NavContext
    let recipe: Recipe
    let ratings: RatingsBlock
    let canDelete: Bool
    let hasOthers: Bool
    let texts: Texts

    private var id: String { recipe.id?.uuidString ?? "" }

    /// Item groups split at headings: (heading, items).
    private func sections(_ items: [RecipeItem]) -> [(String?, [String])] {
        var result: [(String?, [String])] = []
        for item in items {
            if item.isHeading {
                result.append((item.text, []))
            } else if result.isEmpty {
                result.append((nil, [item.text]))
            } else {
                result[result.count - 1].1.append(item.text)
            }
        }
        return result
    }

    var body: some HTML {
        PageLayout(title: recipe.title, nav: nav, texts: texts) {
            article(.class("recipe")) {
                if let image = recipe.imageFile {
                    img(.class("recipe-image"), .src("/images/\(image)"), .alt(""))
                }
                h1 { recipe.title }
                facts
                if let description = recipe.descriptionText {
                    p(.class("recipe-description")) { description }
                }
                div(.class("recipe-columns")) {
                    section(.class("ingredients")) {
                        h2 { texts.ingredients }
                        for (heading, items) in sections(recipe.ingredients) {
                            if let heading { h3 { heading } }
                            if !items.isEmpty {
                                ul { for item in items { li { item } } }
                            }
                        }
                    }
                    section(.class("steps")) {
                        h2 { texts.steps }
                        for part in numbered {
                            if let heading = part.heading { h3 { heading } }
                            if !part.items.isEmpty {
                                ol(.custom(name: "start", value: String(part.start))) { for item in part.items { li { item } } }
                            }
                        }
                    }
                }
                actionBar
            }
            ratings
            if canDelete {
                form(.class("danger-zone"), .method(.post), .action("/recipes/\(id)/delete"),
                     .custom(name: "hx-post", value: "/recipes/\(id)/delete"),
                     .custom(name: "hx-confirm", value: texts.confirmDelete(recipe.title))) {
                    button(.type(.submit), .class("danger")) { texts.delete }
                }
            }
            script(.src(AssetVersion.path("/js/wakelock.js")), .custom(name: "defer", value: "")) {}
        }
    }

    /// Step sections with the number their first step continues from.
    private var numbered: [(heading: String?, items: [String], start: Int)] {
        var next = 1
        return sections(recipe.instructions).map { heading, items in
            defer { next += items.count }
            return (heading, items, next)
        }
    }

    @HTMLBuilder private var facts: some HTML {
        let entries: [(String, String)] = [
            recipe.servings.map { (texts.servings, $0) },
            recipe.prepMinutes.map { (texts.prepTime, texts.minutes($0)) },
            recipe.cookMinutes.map { (texts.cookTime, texts.minutes($0)) },
            recipe.totalMinutes.map { (texts.totalTime, texts.minutes($0)) },
        ].compactMap { $0 }
        if !entries.isEmpty || recipe.sourceURL != nil {
            div(.class("recipe-meta")) {
                for (label, value) in entries {
                    span { "\(label): \(value)" }
                }
                if let source = recipe.sourceURL {
                    span {
                        "\(texts.source): "
                        a(.href(source), .target(.blank), .rel("noopener noreferrer")) { URL(string: source)?.host ?? source }
                    }
                }
            }
        }
    }

    @HTMLBuilder private var actionBar: some HTML {
        div(.class("recipe-bar")) {
            label(.id("wake-lock"), .class("checkbox"), .hidden) {
                input(.type(.checkbox))
                texts.keepScreenOn
            }
            a(.class("button"), .href("/recipes/\(id)/edit")) { texts.edit }
            if hasOthers {
                a(.class("button"), .href("/random?not=\(id)"), .custom(name: "aria-label", value: texts.anotherOne)) {
                    "🎲"
                    span(.class("wide-label")) { texts.anotherOne }
                }
            }
        }
    }
}
