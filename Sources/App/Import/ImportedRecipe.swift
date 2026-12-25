import Foundation

/// A recipe read from an import, before it is stored.
struct ImportedRecipe: Sendable, Equatable {
    var input: RecipeInput
    /// Image addresses to try, best first (schema.org).
    var imageURLs: [URL] = []
    /// The image inside the file itself (Mealie ZIP), read when the recipe is stored.
    var image: ImageSource? = nil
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
    /// The source was not an http(s) address and was left out.
    case sourceDropped(String)

    /// The note for the log (English, safe).
    var logText: String {
        switch self {
        case .timeUnreadable: "time unreadable"
        case .imageMissing: "image missing"
        case .commentWithoutAccount(let name): "comment without account (\(name.logSafe))"
        case .sourceDropped(let source): "source left out (\(source.logSafe))"
        }
    }

    /// The note with its text cut for the summary.
    var shortened: ImportNote {
        switch self {
        case .timeUnreadable, .imageMissing: self
        case .commentWithoutAccount(let name): .commentWithoutAccount(ImportSummary.short(name))
        case .sourceDropped(let source): .sourceDropped(ImportSummary.short(source))
        }
    }
}
