import Elementary

/// The switch „Von Hand · Von URL · Datei“ above a new recipe.
struct NewRecipeTabs: HTML {
    enum Tab: Sendable { case manual, url, file }

    let active: Tab
    let texts: Texts

    var body: some HTML {
        nav(.class("seg new-recipe-tabs"), .custom(name: "aria-label", value: texts.newRecipeWays)) {
            tab(.manual, "/recipes/new", texts.fromManual)
            tab(.url, "/recipes/new?from=url", texts.fromURL)
            tab(.file, "/recipes/new?from=file", texts.fromFile)
        }
    }

    private func tab(_ tab: Tab, _ href: String, _ label: String) -> some HTML {
        a(.href(href), .class(tab == active ? "active" : "")) { label }
            .attributes(.custom(name: "aria-current", value: "page"), when: tab == active)
    }
}
