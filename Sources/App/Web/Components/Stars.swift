import Elementary

/// Average stars with the number of ratings, e.g. „★ 4,3 (3)“; „–“ without ratings.
struct Stars: HTML {
    let average: Double?
    let count: Int
    let texts: Texts

    var body: some HTML {
        if let average {
            let value = texts.number(average, fractionDigits: 1)
            span(.class("stars"), .custom(name: "aria-label", value: texts.starsLabel(value, count))) {
                "★ \(value) "
                span(.class("count")) { "(\(count))" }
            }
        } else {
            span(.class("stars muted"), .custom(name: "aria-label", value: texts.noRatingLabel)) { texts.noRating }
        }
    }
}
