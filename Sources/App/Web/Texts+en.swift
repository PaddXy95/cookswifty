extension Texts {
    /// English texts.
    static let en = Texts(
        languageCode: "en",
        localeIdentifier: "en_US",
        navRecipes: "Recipes",
        navNewRecipe: "New recipe",
        navAccount: "Account",
        navAdmin: "Admin",
        logout: "Sign out",
        menu: "Menu",
        openMenu: "Open menu",
        errorTitle: { "Error \($0)" },
        backToStart: "Back to the start page",
        notFound: "Not found.",
        forbidden: "Access denied.",
        badRequest: "Invalid request.",
        requestTooLarge: "The request is too large.",
        internalError: "Internal error.",
        originRejected: "Request rejected: its origin does not match this address. Is PUBLIC_URL right?",
        originMissing: "Request rejected: origin missing."
    )
}
