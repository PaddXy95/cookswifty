import Elementary
import Foundation
import Vapor

/// The recipe form as submitted (`multipart/form-data`); numbers arrive as text.
struct RecipeForm: Content {
    var title: String = ""
    var description: String? = nil
    var servings: String? = nil
    var prepMinutes: String? = nil
    var cookMinutes: String? = nil
    var totalMinutes: String? = nil
    var sourceURL: String? = nil
    var ingredients: String? = nil
    var instructions: String? = nil
    var image: File? = nil
    var removeImage: String? = nil
    /// A pending image of a URL import, taken over on save when no new image was uploaded.
    var pendingImage: String? = nil

    /// The form filled from a stored recipe.
    /// - Parameter recipe: The recipe.
    init(recipe: Recipe) {
        title = recipe.title
        description = recipe.descriptionText
        servings = recipe.servings
        prepMinutes = recipe.prepMinutes.map(String.init)
        cookMinutes = recipe.cookMinutes.map(String.init)
        totalMinutes = recipe.totalMinutes.map(String.init)
        sourceURL = recipe.sourceURL
        ingredients = RecipeText.text(ingredients: recipe.ingredients)
        instructions = RecipeText.text(instructions: recipe.instructions)
    }

    init() {}

    /// Whether a new image was uploaded (browsers send an empty file part when none was chosen).
    var hasNewImage: Bool { (image?.data.readableBytes ?? 0) > 0 }

    /// The recipe input; numbers that are not whole numbers fail.
    /// - Parameter texts: For the error message.
    /// - Returns: The input (not yet validated).
    /// - Throws: 422 for a time that is not a number.
    func input(texts: Texts) throws -> RecipeInput {
        func minutes(_ raw: String?) throws -> Int? {
            guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
            guard let value = Int(raw) else { throw Abort(.unprocessableEntity, reason: texts.minutesInvalid) }
            return value
        }
        return RecipeInput(title: title, description: description, servings: servings,
                           prepMinutes: try minutes(prepMinutes), cookMinutes: try minutes(cookMinutes),
                           totalMinutes: try minutes(totalMinutes), sourceURL: sourceURL,
                           ingredients: RecipeText.ingredients(from: ingredients ?? ""),
                           instructions: RecipeText.instructions(from: instructions ?? ""))
    }
}

/// Create or edit a recipe: on wide screens three columns (photo, title, numbers, description and source | ingredients |
/// steps), on phones one. A new recipe shows the switch „Von Hand · Von URL · Datei“ above it.
struct RecipeFormPage: HTML {
    let nav: NavContext
    let values: RecipeForm
    /// The recipe being edited; nil for a new one.
    let recipe: Recipe?
    let errors: [String]
    let texts: Texts
    /// The active tab of a new recipe (a prefilled URL import shows „Von URL“).
    var tab: NewRecipeTabs.Tab = .manual
    /// Hints above the form, e.g. „Bitte prüfen und speichern.“
    var notices: [String] = []
    /// A recipe the URL import would duplicate.
    var duplicate: Recipe? = nil

    private var pendingImage: String? {
        values.pendingImage.flatMap { ImageStore.isValidName($0) ? $0 : nil }
    }

    private var action: String { recipe?.id.map { "/recipes/\($0.uuidString)" } ?? "/recipes" }
    private var cancelLink: String { recipe?.id.map { "/recipes/\($0.uuidString)" } ?? "/" }
    private var title: String { recipe == nil ? texts.newRecipeTitle : texts.editRecipeTitle }

    var body: some HTML {
        PageLayout(title: title, nav: nav, texts: texts) {
            if recipe == nil { NewRecipeTabs(active: tab, texts: texts) }
            if !notices.isEmpty || duplicate != nil {
                div(.class("notice"), .custom(name: "role", value: "status")) {
                    for notice in notices { p { notice } }
                    if let duplicate, let id = duplicate.id {
                        p {
                            texts.recipeExists
                            " "
                            a(.href("/recipes/\(id.uuidString)")) { duplicate.title }
                        }
                    }
                }
            }
            form(.id("recipe-form"), .class("recipe-form"), .method(.post), .action(action), .custom(name: "enctype", value: "multipart/form-data")) {
                div(.class("form-head")) {
                    h1 { title }
                    a(.class("button"), .href(cancelLink)) { texts.cancel }
                    button(.type(.submit), .class("primary")) { texts.save }
                }
                if !errors.isEmpty {
                    div(.class("form-errors error"), .custom(name: "role", value: "alert")) {
                        p(.style("margin: 0 0 4px; font-weight: 700")) { texts.formHasErrors }
                        ul(.style("margin: 0; padding-left: 20px")) { for error in errors { li { error } } }
                    }
                }
                div(.class("form-grid")) {
                    div(.class("form-basics")) {
                        label(.class("photo")) {
                            if let image = recipe?.imageFile {
                                img(.src("/images/\(image)"), .alt(""))
                            } else if let pendingImage {
                                img(.src("/images/pending/\(pendingImage)"), .alt(""))
                            } else {
                                Icon(name: .camera, size: 24)
                                span { texts.photo }
                            }
                            input(.type(.file), .name("image"), .id("image-input"), .custom(name: "accept", value: "image/jpeg,image/png,image/webp"),
                                  .custom(name: "aria-label", value: recipe?.imageFile == nil ? texts.photo : texts.changePhoto))
                        }
                        if let pendingImage {
                            input(.type(.hidden), .name("pendingImage"), .value(pendingImage))
                        }
                        field(texts.titleLabel, extraClass: "title-field") {
                            input(.type(.text), .name("title"), .value(values.title), .required, .custom(name: "maxlength", value: "200"))
                        }
                        if recipe?.imageFile != nil {
                            label(.class("checkbox")) {
                                input(.type(.checkbox), .name("removeImage"), .value("on"))
                                texts.removeImage
                            }
                        }
                        div(.class("numbers")) {
                            field(texts.servings) { input(.type(.text), .name("servings"), .value(values.servings ?? "")) }
                            minutesField("prepMinutes", texts.prepMinutesLabel, values.prepMinutes)
                            minutesField("cookMinutes", texts.cookMinutesLabel, values.cookMinutes)
                            minutesField("totalMinutes", texts.totalMinutesLabel, values.totalMinutes)
                        }
                        field(texts.descriptionLabel) {
                            textarea(.name("description"), .custom(name: "rows", value: "3"), .style("min-height: 5rem")) { values.description ?? "" }
                        }
                        field(texts.sourceLabel) {
                            input(.type(.text), .name("sourceURL"), .value(values.sourceURL ?? ""), .placeholder(texts.sourcePlaceholder),
                                  .custom(name: "maxlength", value: "2000"))
                        }
                    }
                    field(texts.ingredients, hint: texts.headingHint, extraClass: "tall") {
                        textarea(.name("ingredients"), .custom(name: "rows", value: "10")) { values.ingredients ?? "" }
                    }
                    field(texts.steps, hint: texts.stepsHint, extraClass: "tall") {
                        textarea(.name("instructions"), .custom(name: "rows", value: "10")) { values.instructions ?? "" }
                    }
                }
            }
            script(.src(AssetVersion.path("/js/form.js")), .custom(name: "defer", value: "")) {}
        }
    }

    private func field(_ title: String, hint: String? = nil, extraClass: String = "", @HTMLBuilder control: () -> some HTML) -> some HTML {
        label(.class("field \(extraClass)")) {
            span(.class("field-label")) { title }
            control()
            if let hint { span(.class("hint")) { hint } }
        }
    }

    private func minutesField(_ name: String, _ title: String, _ value: String?) -> some HTML {
        field(title) {
            span(.class("unit-input")) {
                input(.type(.text), .name(name), .value(value ?? ""), .custom(name: "inputmode", value: "numeric"),
                      .custom(name: "pattern", value: "[0-9]*"))
                span(.class("unit"), .custom(name: "aria-hidden", value: "true")) { texts.minutesUnit }
            }
        }
    }
}
