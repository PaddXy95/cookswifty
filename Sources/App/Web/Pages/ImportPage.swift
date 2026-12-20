import Elementary
import Foundation

/// „Neues Rezept · Datei“: the upload, or after an import its summary (spec „Zusammenfassung“).
struct ImportPage: HTML {
    static let docsURL = "https://github.com/PaddXy95/cookswifty/blob/main/docs/import.md"
    let nav: NavContext
    let summary: ImportSummary?
    let error: String?
    let texts: Texts

    var body: some HTML {
        PageLayout(title: summary == nil ? texts.newRecipeTitle : texts.summaryTitle, nav: nav, texts: texts) {
            NewRecipeTabs(active: .file, texts: texts)
            if let summary {
                SummaryView(summary: summary, texts: texts)
            } else {
                uploadForm
            }
        }
    }

    private var uploadForm: some HTML {
        form(.class("import-form card"), .method(.post), .action("/recipes/import-file"),
             .custom(name: "enctype", value: "multipart/form-data"), .data("busy", value: texts.importBusy)) {
            h1 { texts.newRecipeTitle }
            if let error {
                p(.class("error"), .custom(name: "role", value: "alert")) { error }
            }
            label(.class("field")) {
                span(.class("field-label")) { texts.fileLabel }
                input(.type(.file), .name("file"), .required, .custom(name: "accept", value: ".json,.zip,application/json,application/zip"))
                span(.class("hint")) {
                    texts.fileHint
                    " "
                    a(.href(Self.docsURL), .target(.blank), .custom(name: "rel", value: "noopener")) { texts.importDocs }
                }
            }
            button(.type(.submit), .class("primary")) { texts.importButton }
            p(.class("busy-status muted"), .custom(name: "role", value: "status"), .hidden) { texts.importBusyHint }
            script(.src(AssetVersion.path("/js/busy.js")), .custom(name: "defer", value: "")) {}
        }
    }
}

/// The lists of an import summary.
struct SummaryView: HTML {
    let summary: ImportSummary
    let texts: Texts

    var body: some HTML {
        section(.class("import-summary card")) {
            h1 { texts.summaryTitle }
            h2 { "\(texts.summaryCreated) (\(summary.created.count))" }
            if summary.created.isEmpty {
                p(.class("muted")) { texts.summaryNothing }
            } else {
                ul { for item in summary.created { li { a(.href("/recipes/\(item.id.uuidString)")) { item.title } } } }
            }
            if !summary.skipped.isEmpty {
                h2 { "\(texts.summarySkipped) (\(summary.skipped.count))" }
                ul { for title in summary.skipped { li { title } } }
            }
            if !summary.failed.isEmpty {
                h2 { "\(texts.summaryFailed) (\(summary.failed.count))" }
                ul { for item in summary.failed { li { strong { item.title }; ": "; item.reason } } }
            }
            if !summary.notes.isEmpty {
                h2 { "\(texts.summaryNotes) (\(summary.notes.count))" }
                ul { for item in summary.notes { li { strong { item.title }; ": "; note(item.note) } } }
            }
            a(.class("button"), .href("/recipes/new?from=file")) { texts.importAnother }
        }
    }

    private func note(_ note: ImportNote) -> String {
        switch note {
        case .timeUnreadable: texts.noteTimeUnreadable
        case .imageMissing: texts.noteImageMissing
        case .commentWithoutAccount(let name): "\(texts.noteCommentWithoutAccount) \(name)"
        case .sourceDropped(let source): "\(texts.noteSourceDropped) \(source)"
        }
    }
}
