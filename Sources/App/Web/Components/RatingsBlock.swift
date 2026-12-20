import Elementary
import Foundation

/// The viewer's own stars (`#my-rating`): five big stars that save on tap, a way to remove the rating and a short
/// „saved“ note after each change.
struct MyRatingBlock: HTML {
    let recipeID: UUID
    let stars: Int?
    let saved: Bool
    let texts: Texts

    private var path: String { "/recipes/\(recipeID.uuidString)/rating" }

    var body: some HTML {
        form(.id("my-rating"), .class("my-rating"), .method(.post), .action(path),
             .custom(name: "hx-post", value: path), .custom(name: "hx-trigger", value: "change, submit"),
             .custom(name: "hx-target", value: "#my-rating"), .custom(name: "hx-swap", value: "outerHTML")) {
            fieldset(.class("star-picker")) {
                legend { texts.yourRating }
                div(.class("star-row")) {
                    for value in stride(from: 5, through: 1, by: -1) {
                        input(.type(.radio), .name("stars"), .value(String(value)), .id("star-\(value)"))
                            .attributes(.checked, when: stars == value)
                        label(.for("star-\(value)"), .custom(name: "aria-label", value: texts.starCount(value))) { "★" }
                    }
                }
            }
            div(.class("rating-status")) {
                if stars != nil {
                    button(.type(.submit), .name("clear"), .custom(name: "value", value: "1"), .class("link-button")) { texts.clearRating }
                }
                if saved {
                    span(.class("saved"), .custom(name: "role", value: "status")) { "✓ \(texts.saved)" }
                }
                noscript { button(.type(.submit)) { texts.saveRating } }
            }
        }
    }
}

/// The comments (`#comments`): a form to add one, then everyone's comments with name and date, newest first.
struct CommentsBlock: HTML {
    let recipeID: UUID
    let comments: [CommentView]
    let viewer: User
    let saved: Bool
    let texts: Texts

    private var path: String { "/recipes/\(recipeID.uuidString)/comments" }

    var body: some HTML {
        section(.id("comments"), .class("comments")) {
            h2 { texts.commentsTitle }
            form(.class("comment-form"), .method(.post), .action(path), .custom(name: "hx-post", value: path),
                 .custom(name: "hx-target", value: "#comments"), .custom(name: "hx-swap", value: "outerHTML")) {
                label(.class("visually-hidden"), .for("comment-text")) { texts.addComment }
                textarea(.name("text"), .id("comment-text"), .custom(name: "rows", value: "3"), .placeholder(texts.commentPlaceholder), .required) {}
                div(.class("actions")) {
                    button(.type(.submit), .class("primary")) { texts.addComment }
                    if saved {
                        span(.class("saved"), .custom(name: "role", value: "status")) { "✓ \(texts.saved)" }
                    }
                }
            }
            if comments.isEmpty {
                p(.class("muted")) { texts.noComments }
            } else {
                ul(.class("comment-list")) {
                    for comment in comments {
                        li {
                            div(.class("comment-meta")) {
                                strong { comment.displayName }
                                time(.custom(name: "datetime", value: ISO8601DateFormatter().string(from: comment.createdAt))) {
                                    texts.dateTime(comment.createdAt)
                                }
                                if viewer.isAdmin || comment.userID == viewer.id {
                                    form(.class("comment-delete"), .method(.post), .action("\(path)/\(comment.id.uuidString)/delete"),
                                         .custom(name: "hx-post", value: "\(path)/\(comment.id.uuidString)/delete"),
                                         .custom(name: "hx-target", value: "#comments"), .custom(name: "hx-swap", value: "outerHTML"),
                                         .custom(name: "hx-confirm", value: texts.confirmDeleteComment)) {
                                        button(.type(.submit), .class("link-button")) { texts.deleteComment }
                                    }
                                }
                            }
                            p(.class("comment-text")) { comment.text }
                        }
                    }
                }
            }
        }
    }
}
