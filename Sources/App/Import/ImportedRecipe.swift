import Foundation

/// A recipe read from an import, before it is stored.
struct ImportedRecipe: Sendable, Equatable {
    var input: RecipeInput
    /// Image addresses to try, best first (schema.org).
    var imageURLs: [URL] = []
    /// Image bytes from the file itself (Mealie ZIP).
    var imageData: Data? = nil
    /// The source had an image (Mealie's `image` field), so a missing one is worth a note.
    var expectsImage = false
    var createdAt: Date? = nil
    /// The importer's own stars (Mealie's average, rounded).
    var stars: Int? = nil
    var comments: [ImportedComment] = []
    /// Parts that could not be taken over.
    var notes: [ImportNote] = []
}

/// A comment from an import with its author's user name.
struct ImportedComment: Sendable, Equatable {
    let username: String?
    let text: String
    let createdAt: Date?
}

/// Something the import could not take over; shown in the summary.
enum ImportNote: Sendable, Equatable {
    case timeUnreadable
    case imageMissing
    case commentWithoutAccount(String)
}
