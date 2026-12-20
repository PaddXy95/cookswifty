import Foundation
import Vapor

/// Every text the user sees, one complete instance per language (`Texts.de`, `Texts.en`); read through `Texts`.
///
/// Each instance has to set every property, so the compiler guarantees that no language misses a text. Texts with
/// values are closures.
struct TextsData: Sendable {
    /// `de` or `en`, for `<html lang>` and formatting.
    let languageCode: String
    /// Locale for numbers and dates.
    let localeIdentifier: String

    // MARK: Shell
    let navRecipes: String
    let navNewRecipe: String
    let navAccount: String
    let navAdmin: String
    let logout: String
    let menu: String
    let openMenu: String

    // MARK: Errors
    let errorTitle: @Sendable (UInt) -> String
    let backToStart: String
    let notFound: String
    let forbidden: String
    let badRequest: String
    let requestTooLarge: String
    let internalError: String
    let originRejected: String
    let originMissing: String

    // MARK: Login
    let loginTitle: String
    let loginIntro: String
    let loginWith: @Sendable (String) -> String
    let loginDenied: @Sendable (String) -> String
    let loginFailed: @Sendable (String) -> String
    let loginExpired: String
    let loginAgain: String
    let providerUnreachable: @Sendable (String) -> String
    let providerMisconfigured: @Sendable (String) -> String

    // MARK: Recipe validation
    let titleRequired: String
    let titleTooLong: String
    let descriptionTooLong: String
    let servingsTooLong: String
    let sourceInvalid: String
    let minutesInvalid: String
    let tooManyItems: String
    let itemTooLong: String
    let starsInvalid: String
    let commentTooLong: String

    // MARK: Images
    let imageInvalid: String
    let imageTooLarge: String

    // MARK: Recipe list
    let recipesTitle: String
    let searchLabel: String
    let searchPlaceholder: String
    let sortLabel: String
    let sortNewest: String
    let sortTitle: String
    let sortRating: String
    let random: String
    let emptyCollection: String
    let emptyCollectionAction: String
    let noResults: @Sendable (String) -> String
    let noRating: String
    let starsLabel: @Sendable (String, Int) -> String
    let noRatingLabel: String

    // MARK: Recipe page
    let servings: String
    let prepTime: String
    let cookTime: String
    let totalTime: String
    let minutes: @Sendable (Int) -> String
    let source: String
    let ingredients: String
    let steps: String
    let keepScreenOn: String
    let edit: String
    let anotherOne: String
    let delete: String
    let confirmDelete: @Sendable (String) -> String
    let ratingsTitle: String
    let yourRating: String
    let starsLegend: String
    let noStars: String
    let starCount: @Sendable (Int) -> String
    let comment: String
    let saveRating: String
    let noOtherRatings: String

    // MARK: Recipe form
    let newRecipeTitle: String
    let editRecipeTitle: String
    let titleLabel: String
    let descriptionLabel: String
    let prepMinutesLabel: String
    let cookMinutesLabel: String
    let totalMinutesLabel: String
    let sourceLabel: String
    let imageLabel: String
    let removeImage: String
    let headingHint: String
    let stepsHint: String
    let save: String
    let cancel: String
    let formHasErrors: String

    // MARK: Account and admin
    let accountTitle: String
    let accountName: String
    let accountSubject: String
    let accountIssuer: String
    let accountHint: String
    let adminUsersTitle: String
    let adminUsersHint: String
    let columnName: String
    let columnSubject: String
    let columnAdmin: String
    let columnLastLogin: String
    let never: String
    let you: String
    let makeAdmin: String
    let revokeAdmin: String
    let forceLogout: String
    let deleteUser: String
    let confirmForceLogout: @Sendable (String) -> String
    let confirmDeleteUser: @Sendable (String) -> String
    let notYourself: String
    let lastAdmin: String
    let adminBySubject: String

    // MARK: Redesign
    let timeLabel: String
    let ratingLabel: String
    let photo: String
    let changePhoto: String

    let minutesUnit: String

    // MARK: Own rating and comments
    let myStars: @Sendable (Int) -> String
    let clearRating: String
    let commentsTitle: String
    let addComment: String
    let commentPlaceholder: String
    let noComments: String
    let deleteComment: String
    let confirmDeleteComment: String
    let commentRequired: String
    let saved: String
    let recipeSaved: String
    let fewerServings: String
    let moreServings: String

    /// Tabs on „Neues Rezept“.
    let fromManual: String
    let fromURL: String
    let fromFile: String
    let newRecipeWays: String
    let urlLabel: String
    let urlHint: String
    let loadRecipe: String
    let checkAndSave: String
    let recipeExists: String
    let noRecipeFound: String
    let addressInvalid: String
    let addressNotAllowed: String
    let pageUnreachable: String
    let pageTooLarge: String
    let noteTimeUnreadable: String
    let noteImageMissing: String

    /// File import.
    let fileLabel: String
    let fileHint: String
    let importButton: String
    let importDocs: String
    let importAnother: String
    let summaryTitle: String
    let summaryCreated: String
    let summarySkipped: String
    let summaryFailed: String
    let summaryNotes: String
    let summaryNothing: String
    let noteCommentWithoutAccount: String
    let fileMissing: String
    let fileUnknownFormat: String
    let fileTooLarge: String
    let fileUnreadable: String

    let importNoTitle: String
    let noteSourceDropped: String

    let importBusy: String
    let importBusyHint: String
    let loadBusy: String

    let sourcePlaceholder: String

    let openImage: String
    let closeImage: String

    /// Background file import.
    let importUploading: String
    let importRunningTitle: String
    let importReading: String
    let importProgress: @Sendable (Int, Int) -> String
    let importClosable: String
    let importFailedTitle: String
    let importFailed: String
    let importAlreadyRunning: String
    let importLatestRunning: @Sendable (String) -> String
    let importLatestDone: @Sendable (String) -> String
    let importShowProgress: String
    let importShowSummary: String

    let importServerBusy: String

    let servingsCount: @Sendable (String) -> String

    /// App API.
    let apiUnauthorized: String
    let apiDocsTitle: String
    let apiDocsIntro: String
    let apiDocsSpec: String
    let apiDocsGuide: String

    let apiInvalidGrant: String
    let apiRedirectUnknown: String
    let apiInvalidRequest: String
    let apiDeviceNameInvalid: String
    let authorizeTitle: String
    let authorizeText: @Sendable (String, String) -> String
    let authorizeHint: String
    let authorizeConnect: String
    let devicesTitle: String
    let devicesEmpty: String
    let deviceSince: @Sendable (String) -> String
    let deviceRevoke: String

    /// Sharing a recipe.
    let share: String
    let shareTitle: String
    let shareHint: String
    let shareSend: String
    let shareCopied: String
    let shareEnd: String
    let shareEndConfirm: String
    let shareLinkLabel: String
    let sharedFooter: String

    let importURLBusy: String

    // MARK: end of texts (new texts go above this line)
}

/// The texts of one language, as a reference: pages hand it to every component, and copying a struct of hundreds of
/// texts into each of them overflowed the stack while rendering. Reads go to `TextsData` (`texts.save`).
@dynamicMemberLookup
final class Texts: Sendable {
    let data: TextsData

    init(_ data: TextsData) {
        self.data = data
    }

    subscript<T>(dynamicMember keyPath: KeyPath<TextsData, T>) -> T {
        data[keyPath: keyPath]
    }

    /// The texts of a language.
    /// - Parameter language: The language.
    /// - Returns: `de` or `en`.
    static func `for`(_ language: Language) -> Texts {
        switch language {
        case .de: .de
        case .en: .en
        }
    }

    /// A number in the language's format.
    /// - Parameters:
    ///   - value: The number.
    ///   - fractionDigits: Digits after the separator.
    /// - Returns: E.g. „4,3“ (de) or "4.3" (en).
    func number(_ value: Double, fractionDigits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(fractionDigits)).locale(Locale(identifier: data.localeIdentifier)))
    }

    /// A date with time, e.g. „20. Dez. 2026, 10:15“.
    /// - Parameter date: The moment.
    /// - Returns: The formatted text.
    func dateTime(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute().locale(Locale(identifier: data.localeIdentifier)))
    }

    /// A date in the language's medium format.
    /// - Parameter date: The date.
    /// - Returns: E.g. „20.12.2026“ (de) or "Dec 20, 2026" (en).
    func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: data.localeIdentifier)))
    }
}

extension Application {
    /// The texts of the configured language.
    var texts: Texts { Texts.for(appConfig.language) }
}

extension Request {
    /// The texts of the configured language.
    var texts: Texts { application.texts }
}
