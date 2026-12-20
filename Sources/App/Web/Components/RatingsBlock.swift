import Elementary
import Foundation

/// The ratings block of a recipe (`#ratings`): the own stars and comment as a form, below everyone else's.
struct RatingsBlock: HTML {
    let recipeID: UUID
    let mine: RatingView?
    let others: [RatingView]
    let texts: Texts

    var body: some HTML {
        section(.id("ratings"), .class("ratings")) {
            h2 { texts.ratingsTitle }
            form(.method(.post), .action("/recipes/\(recipeID.uuidString)/rating"),
                 .custom(name: "hx-post", value: "/recipes/\(recipeID.uuidString)/rating"),
                 .custom(name: "hx-target", value: "#ratings"), .custom(name: "hx-swap", value: "outerHTML")) {
                fieldset(.class("star-input")) {
                    legend { "\(texts.yourRating) – \(texts.starsLegend)" }
                    label {
                        input(.type(.radio), .name("stars"), .value(""))
                            .attributes(.checked, when: mine?.stars == nil)
                        texts.noStars
                    }
                    for value in 1...5 {
                        label(.custom(name: "aria-label", value: texts.starCount(value))) {
                            input(.type(.radio), .name("stars"), .value(String(value)))
                                .attributes(.checked, when: mine?.stars == value)
                            String(repeating: "★", count: value)
                        }
                    }
                }
                label {
                    texts.comment
                    textarea(.name("comment"), .custom(name: "rows", value: "3")) { mine?.comment ?? "" }
                }
                button(.type(.submit), .class("primary")) { texts.saveRating }
            }
            if others.isEmpty {
                p(.class("muted")) { texts.noOtherRatings }
            } else {
                ul(.class("rating-list")) {
                    for rating in others {
                        li {
                            strong { rating.displayName }
                            " "
                            if let stars = rating.stars {
                                span(.class("stars"), .custom(name: "aria-label", value: texts.starCount(stars))) {
                                    String(repeating: "★", count: stars)
                                }
                            }
                            if let date = rating.updatedAt {
                                " "
                                span(.class("muted")) { texts.date(date) }
                            }
                            if let comment = rating.comment {
                                p(.class("rating-comment")) { comment }
                            }
                        }
                    }
                }
            }
        }
    }
}
