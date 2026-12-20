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
        originMissing: "Request rejected: origin missing.",
        loginTitle: "Sign in",
        loginIntro: "Your recipe collection.",
        loginWith: { "Sign in with \($0)" },
        loginDenied: { "\($0) denied the sign-in." },
        loginFailed: { "Sign-in with \($0) failed." },
        loginExpired: "The sign-in has expired or was already used.",
        loginAgain: "Sign in again",
        providerUnreachable: { "\($0) is not reachable right now. Please try again later." },
        providerMisconfigured: { "The sign-in settings do not match \($0). The server log names the reason." }
    )
}
