import Elementary

/// „Neues Rezept · Von URL“: one address field; the next step is the prefilled recipe form.
struct ImportURLPage: HTML {
    let nav: NavContext
    let url: String
    let error: String?
    let texts: Texts

    var body: some HTML {
        PageLayout(title: texts.newRecipeTitle, nav: nav, texts: texts) {
            NewRecipeTabs(active: .url, texts: texts)
            form(.class("import-form card"), .method(.post), .action("/recipes/import-url"), .data("busy", value: texts.loadBusy)) {
                h1 { texts.newRecipeTitle }
                if let error {
                    p(.class("error"), .custom(name: "role", value: "alert")) { error }
                }
                label(.class("field")) {
                    span(.class("field-label")) { texts.urlLabel }
                    input(.type(.text), .name("url"), .value(url), .required, .placeholder("https://"),
                          .custom(name: "autocomplete", value: "off"), .custom(name: "inputmode", value: "url"))
                    span(.class("hint")) { texts.urlHint }
                }
                button(.type(.submit), .class("primary")) { texts.loadRecipe }
                script(.src(AssetVersion.path("/js/busy.js")), .custom(name: "defer", value: "")) {}
            }
        }
    }
}
