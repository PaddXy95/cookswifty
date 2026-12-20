import Elementary

/// The header with the menu on top: brand, the main links (a CSS-only drop-down on phones), the dice and the
/// new-recipe button. Links are plain (no `hx-boost`), so every page loads fully and its scripts run.
struct SiteNav: HTML {
    let context: NavContext
    let texts: Texts

    /// Menu entries as (item, label, path, icon); admin only for admins.
    private var items: [(NavItem, String, String, Icon.Name)] {
        var items: [(NavItem, String, String, Icon.Name)] = [
            (.recipes, texts.navRecipes, "/", .book),
            (.newRecipe, texts.navNewRecipe, "/recipes/new", .plus),
            (.account, texts.navAccount, "/account", .user),
        ]
        if context.isAdmin { items.append((.admin, texts.navAdmin, "/admin/users", .users)) }
        return items
    }

    var body: some HTML {
        header(.class("site-header")) {
            a(.class("brand"), .href("/")) {
                span(.class("brand-mark"), .custom(name: "aria-hidden", value: "true")) { Icon(name: .bowl, size: 18) }
                "CookSwifty"
            }
            input(.type(.checkbox), .id("nav-toggle"), .class("nav-toggle"), .custom(name: "aria-label", value: texts.openMenu))
            nav(.class("site-nav")) {
                for (item, label, href, icon) in items {
                    a(.href(href)) {
                        Icon(name: icon, size: 18)
                        label
                    }
                    .attributes(.class("active"), .custom(name: "aria-current", value: "page"), when: item == context.active)
                }
                form(.class("logout"), .method(.post), .action("/logout")) {
                    span(.class("username")) { context.displayName }
                    button(.type(.submit), .class("link-button")) { texts.logout }
                }
            }
            div(.class("header-actions")) {
                if let random = context.randomPath {
                    a(.class("icon-button"), .custom(name: "aria-label", value: texts.random), .href(random)) {
                        Icon(name: .dice)
                        span(.class("wide-label")) { texts.random }
                    }
                }
                a(.class("icon-button primary narrow-only"), .custom(name: "aria-label", value: texts.navNewRecipe), .href("/recipes/new")) {
                    Icon(name: .plus)
                }
                label(.class("nav-toggle-label icon-button"), .for("nav-toggle"), .custom(name: "aria-label", value: texts.menu)) {
                    Icon(name: .menu, size: 22)
                }
            }
        }
    }
}
