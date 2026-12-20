extension Texts {
    /// German texts.
    static let de = Texts(
        languageCode: "de",
        localeIdentifier: "de_DE",
        navRecipes: "Rezepte",
        navNewRecipe: "Neues Rezept",
        navAccount: "Konto",
        navAdmin: "Admin",
        logout: "Abmelden",
        menu: "Menü",
        openMenu: "Menü öffnen",
        errorTitle: { "Fehler \($0)" },
        backToStart: "Zur Startseite",
        notFound: "Nicht gefunden.",
        forbidden: "Kein Zugriff.",
        badRequest: "Ungültige Anfrage.",
        requestTooLarge: "Die Anfrage ist zu groß.",
        internalError: "Interner Fehler.",
        originRejected: "Anfrage abgelehnt: Herkunft passt nicht zur Adresse. Stimmt PUBLIC_URL?",
        originMissing: "Anfrage abgelehnt: Herkunft fehlt.",
        loginTitle: "Anmelden",
        loginIntro: "Deine Rezeptsammlung.",
        loginWith: { "Mit \($0) anmelden" },
        loginDenied: { "\($0) hat die Anmeldung abgelehnt." },
        loginFailed: { "Anmeldung über \($0) fehlgeschlagen." },
        loginExpired: "Die Anmeldung ist abgelaufen oder wurde schon benutzt.",
        loginAgain: "Erneut anmelden",
        providerUnreachable: { "\($0) ist gerade nicht erreichbar. Bitte später erneut versuchen." },
        providerMisconfigured: { "Die Anmeldeeinstellungen passen nicht zu \($0). Der Grund steht im Server-Log." }
    )
}
