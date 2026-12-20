extension String {
    /// The text for a log line: control and line-separator characters become `?` (so a value cannot forge log lines or
    /// send terminal escapes) and long values are cut to 200 characters plus „…“.
    var logSafe: String {
        let cleaned = String(String.UnicodeScalarView(unicodeScalars.map { scalar in
            scalar.properties.generalCategory == .control || scalar == "\u{2028}" || scalar == "\u{2029}" ? "?" : scalar
        }))
        return cleaned.count > 200 ? String(cleaned.prefix(200)) + "…" : cleaned
    }
}
