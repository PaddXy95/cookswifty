import Elementary
import Foundation

/// A recipe: image banner with the content sheet over its edge, title with the actions (keep screen on, edit; fixed to the bottom on phones), tiles for servings and time, your own stars, then ingredients and steps (tabs on phones,
/// side by side on wide screens), the comments and delete.
struct RecipePage: HTML {
    let nav: NavContext
    let recipe: Recipe
    let myRating: MyRatingBlock
    let comments: CommentsBlock
    /// Set right after saving the form („Rezept gespeichert.“).
    let justSaved: Bool
    let canDelete: Bool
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

    /// Step sections with the number their first step continues from.
    private var numbered: [(heading: String?, items: [String], start: Int)] {
        var next = 1
        return sections(recipe.instructions).map { heading, items in
            defer { next += items.count }
            return (heading, items, next)
        }
    }

    private var stepCount: Int { recipe.instructions.filter { !$0.isHeading }.count }

    var body: some HTML {
        PageLayout(title: recipe.title, nav: nav, texts: texts) {
            if justSaved {
                // Floats over the page and fades out, so the image stays at the top.
                p(.class("toast"), .custom(name: "role", value: "status")) { "✓ \(texts.recipeSaved)" }
            }
            if let image = recipe.imageFile {
                a(.class("recipe-hero"), .href("/images/\(image)"), .data("lightbox", value: ""),
                  .custom(name: "aria-label", value: texts.openImage)) {
                    img(.class("recipe-image"), .src("/images/\(image)"), .alt(""), .custom(name: "decoding", value: "async"))
                }
            }
            article(.class("recipe-sheet recipe")) {
                div(.class("recipe-title")) {
                    h1 { recipe.title }
                    actionBar
                }
                if let description = recipe.descriptionText {
                    p(.class("recipe-description")) { description }
                }
                tiles
                input(.type(.radio), .name("recipe-tab"), .id("tab-ingredients"), .class("tab-radio"), .checked)
                input(.type(.radio), .name("recipe-tab"), .id("tab-steps"), .class("tab-radio"))
                div(.class("tabs")) {
                    label(.for("tab-ingredients")) { texts.ingredients }
                    label(.for("tab-steps")) { "\(texts.steps) · \(stepCount)" }
                }
                div(.class("recipe-columns")) {
                    section(.class("ingredients")) {
                        h2 { texts.ingredients }
                        for (heading, items) in sections(recipe.ingredients) {
                            if let heading { h3 { heading } }
                            if !items.isEmpty {
                                ul { for item in items { IngredientLine(text: item) } }
                            }
                        }
                    }
                    section(.class("steps")) {
                        h2 { texts.steps }
                        for part in numbered {
                            if let heading = part.heading { h3 { heading } }
                            if !part.items.isEmpty {
                                ol(.custom(name: "start", value: String(part.start)), .style("counter-reset: step \(part.start - 1)")) {
                                    for item in part.items { li { item } }
                                }
                            }
                        }
                    }
                }
            }
            comments
            if canDelete {
                form(.class("danger-zone"), .method(.post), .action("/recipes/\(id)/delete"),
                     .custom(name: "hx-post", value: "/recipes/\(id)/delete"),
                     .custom(name: "hx-confirm", value: texts.confirmDelete(recipe.title))) {
                    button(.type(.submit), .class("danger")) { texts.delete }
                }
            }
            if let image = recipe.imageFile {
                dialog(.id("lightbox"), .class("lightbox"), .custom(name: "aria-label", value: recipe.title)) {
                    button(.type(.button), .class("lightbox-close"), .custom(name: "aria-label", value: texts.closeImage)) { "×" }
                    img(.src("/images/\(image)"), .alt(recipe.title), .custom(name: "loading", value: "lazy"))
                }
                script(.src(AssetVersion.path("/js/lightbox.js")), .custom(name: "defer", value: "")) {}
            }
            script(.src(AssetVersion.path("/js/wakelock.js")), .custom(name: "defer", value: "")) {}
            script(.src(AssetVersion.path("/js/servings.js")), .custom(name: "defer", value: "")) {}
        }
    }

    @HTMLBuilder private var tiles: some HTML {
        div(.class("tiles")) {
            if let servings = recipe.servings {
                if let base = Quantity.baseServings(servings) {
                    ServingsStepper(servings: servings, base: base, texts: texts)
                } else {
                    tile(texts.servings) { servings }
                }
            }
            if let minutes = recipe.displayMinutes {
                tile(texts.timeLabel) { texts.minutes(minutes) }
            }
            myRating
        }
        if let source = recipe.sourceURL {
            p(.class("recipe-source")) {
                "\(texts.source): "
                if let url = RecipeService.webAddress(source) {
                    a(.href(url.absoluteString), .target(.blank), .rel("noopener noreferrer")) { url.host ?? source }
                } else {
                    source
                }
            }
        }
    }

    private func tile(_ label: String, @HTMLBuilder value: () -> some HTML) -> some HTML {
        div(.class("tile")) {
            span(.class("tile-label")) { label }
            span(.class("tile-value")) { value() }
        }
    }

    @HTMLBuilder private var actionBar: some HTML {
        div(.class("recipe-bar")) {
            label(.id("wake-lock"), .class("switch"), .hidden) {
                Icon(name: .screen, size: 18)
                span { texts.keepScreenOn }
                input(.type(.checkbox))
            }
            a(.class("button"), .href("/recipes/\(id)/edit"), .custom(name: "aria-label", value: texts.edit)) {
                Icon(name: .edit, size: 18)
                span(.class("wide-label")) { texts.edit }
            }
        }
    }
}

/// An ingredient; a leading amount is marked so `servings.js` can scale it.
struct IngredientLine: HTML {
    let text: String

    var body: some HTML {
        if let quantity = Quantity.parse(text) {
            li(.data("qty", value: Quantity.attribute(quantity.low))) {
                span(.class("qty")) { quantity.text }
                quantity.rest
            }
            .attributes(.data("qty2", value: Quantity.attribute(quantity.high ?? 0)), when: quantity.high != nil)
        } else {
            li { text }
        }
    }
}

/// The servings tile with − and + (shown by `servings.js`), which scale the marked ingredient amounts.
struct ServingsStepper: HTML {
    let servings: String
    let base: Double
    let texts: Texts

    var body: some HTML {
        div(.class("tile servings"), .id("servings"), .data("base", value: Quantity.attribute(base))) {
            span(.class("tile-label")) { texts.servings }
            div(.class("stepper")) {
                button(.type(.button), .class("step"), .data("step", value: "-1"), .custom(name: "aria-label", value: texts.fewerServings), .hidden) { "−" }
                span(.class("tile-value"), .custom(name: "aria-live", value: "polite")) { servings }
                button(.type(.button), .class("step"), .data("step", value: "1"), .custom(name: "aria-label", value: texts.moreServings), .hidden) { "+" }
            }
        }
    }
}
