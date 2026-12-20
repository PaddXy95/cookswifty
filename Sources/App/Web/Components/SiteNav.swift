import Elementary

/// The site header: brand, a CSS-only burger toggle for phones, the menu and the logout form. Links are plain (no
/// `hx-boost`), so every page loads fully and its scripts run.
struct SiteNav: HTML {
    let context: NavContext
    let texts: Texts

    /// Menu entries as (item, label, path); admin only for admins.
    private var items: [(NavItem, String, String)] {
        var items: [(NavItem, String, String)] = [
            (.recipes, texts.navRecipes, "/"),
            (.newRecipe, texts.navNewRecipe, "/recipes/new"),
            (.account, texts.navAccount, "/account"),
        ]
        if context.isAdmin { items.append((.admin, texts.navAdmin, "/admin/users")) }
        return items
    }

    var body: some HTML {
        header(.class("site-header")) {
            a(.class("brand"), .href("/")) {
                img(.class("brand-icon"), .src("/favicon.svg"), .alt(""), .width(28), .height(28))
                "CookSwifty"
            }
            input(.type(.checkbox), .id("nav-toggle"), .class("nav-toggle"), .custom(name: "aria-label", value: texts.openMenu))
            label(.class("nav-toggle-label"), .for("nav-toggle"), .custom(name: "aria-label", value: texts.menu)) { "☰" }
            nav(.class("site-nav")) {
                for (item, label, href) in items {
                    a(.href(href)) { label }
                        .attributes(.class("active"), .custom(name: "aria-current", value: "page"), when: item == context.active)
                }
                form(.class("logout"), .method(.post), .action("/logout")) {
                    span(.class("username")) { context.displayName }
                    button(.type(.submit), .class("link-button")) { texts.logout }
                }
            }
        }
    }
}
