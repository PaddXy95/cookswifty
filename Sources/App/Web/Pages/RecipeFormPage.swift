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

/// Create or edit a recipe. Plan 3 adds „from URL“ and „import file“ to the new-recipe page.
struct RecipeFormPage: HTML {
    let nav: NavContext
    let values: RecipeForm
    /// The recipe being edited; nil for a new one.
    let recipe: Recipe?
    let errors: [String]
    let texts: Texts

    private var action: String { recipe?.id.map { "/recipes/\($0.uuidString)" } ?? "/recipes" }
    private var cancelLink: String { recipe?.id.map { "/recipes/\($0.uuidString)" } ?? "/" }

    var body: some HTML {
        PageLayout(title: recipe == nil ? texts.newRecipeTitle : texts.editRecipeTitle, nav: nav, texts: texts) {
            h1 { recipe == nil ? texts.newRecipeTitle : texts.editRecipeTitle }
            if !errors.isEmpty {
                div(.class("error"), .custom(name: "role", value: "alert")) {
                    p { texts.formHasErrors }
                    ul { for error in errors { li { error } } }
                }
            }
            form(.class("recipe-form"), .method(.post), .action(action), .custom(name: "enctype", value: "multipart/form-data")) {
                label {
                    texts.titleLabel
                    input(.type(.text), .name("title"), .value(values.title), .required, .custom(name: "maxlength", value: "200"))
                }
                label {
                    texts.descriptionLabel
                    textarea(.name("description"), .custom(name: "rows", value: "3")) { values.description ?? "" }
                }
                div(.class("row")) {
                    label {
                        texts.servings
                        input(.type(.text), .name("servings"), .value(values.servings ?? ""))
                    }
                    minutesField("prepMinutes", texts.prepMinutesLabel, values.prepMinutes)
                    minutesField("cookMinutes", texts.cookMinutesLabel, values.cookMinutes)
                    minutesField("totalMinutes", texts.totalMinutesLabel, values.totalMinutes)
                }
                label {
                    texts.sourceLabel
                    input(.type(.url), .name("sourceURL"), .value(values.sourceURL ?? ""), .placeholder("https://"))
                }
                label {
                    texts.ingredients
                    textarea(.name("ingredients"), .custom(name: "rows", value: "10")) { values.ingredients ?? "" }
                }
                p(.class("hint")) { texts.headingHint }
                label {
                    texts.steps
                    textarea(.name("instructions"), .custom(name: "rows", value: "14")) { values.instructions ?? "" }
                }
                p(.class("hint")) { texts.stepsHint }
                if let image = recipe?.imageFile {
                    img(.class("form-image"), .src("/images/\(image)"), .alt(""))
                    label(.class("checkbox")) {
                        input(.type(.checkbox), .name("removeImage"), .value("on"))
                        texts.removeImage
                    }
                }
                label {
                    texts.imageLabel
                    input(.type(.file), .name("image"), .custom(name: "accept", value: "image/jpeg,image/png,image/webp"))
                }
                div(.class("actions")) {
                    button(.type(.submit), .class("primary")) { texts.save }
                    a(.class("button"), .href(cancelLink)) { texts.cancel }
                }
            }
        }
    }

    private func minutesField(_ name: String, _ title: String, _ value: String?) -> some HTML {
        label {
            title
            input(.type(.text), .name(name), .value(value ?? ""), .custom(name: "inputmode", value: "numeric"),
                  .custom(name: "pattern", value: "[0-9]*"))
        }
    }
}
