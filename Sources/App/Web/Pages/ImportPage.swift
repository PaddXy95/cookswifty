import Elementary
import Foundation

/// „Neues Rezept · Datei“: the upload, with a link to the person's running or last import.
struct ImportPage: HTML {
    static let docsURL = "https://github.com/PaddXy95/cookswifty/blob/main/docs/import.md"
    let nav: NavContext
    let error: String?
    let latest: ImportJob?
    let texts: Texts

    var body: some HTML {
        PageLayout(title: texts.newRecipeTitle, nav: nav, texts: texts) {
            NewRecipeTabs(active: .file, texts: texts)
            if let latest {
                div(.class("notice"), .custom(name: "role", value: "status")) {
                    p {
                        latest.isActive ? texts.importLatestRunning(latest.filename) : texts.importLatestDone(latest.filename)
                        " "
                        a(.href("/imports/\(latest.id.uuidString)")) {
                            latest.isActive ? texts.importShowProgress : texts.importShowSummary
                        }
                    }
                }
            }
            uploadForm
        }
    }

    private var uploadForm: some HTML {
        form(.class("import-form card"), .method(.post), .action("/recipes/import-file"),
             .custom(name: "enctype", value: "multipart/form-data"), .data("busy", value: texts.importBusy),
             .data("upload", value: texts.importUploading)) {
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

/// „Neues Rezept · Datei“ after the upload: the import's progress, later its summary.
struct ImportJobPage: HTML {
    let nav: NavContext
    let job: ImportJob
    let texts: Texts

    var body: some HTML {
        PageLayout(title: job.isActive ? texts.importRunningTitle : texts.summaryTitle, nav: nav, texts: texts) {
            NewRecipeTabs(active: .file, texts: texts)
            ImportJobStatus(job: job, texts: texts)
        }
    }
}

/// `#import-status`: while the import runs a progress bar that reloads itself every second, then the summary or the
/// error.
struct ImportJobStatus: HTML {
    let job: ImportJob
    let texts: Texts

    var body: some HTML {
        switch job.state {
        case .reading:
            running(nil)
        case .running(let progress):
            running(progress)
        case .finished(let summary):
            div(.id("import-status")) { SummaryView(summary: summary, texts: texts) }
        case .failed(let message):
            div(.id("import-status"), .class("import-form card")) {
                h1 { texts.importFailedTitle }
                p(.class("error"), .custom(name: "role", value: "alert")) { message }
                a(.class("button"), .href("/recipes/new?from=file")) { texts.importAnother }
            }
        }
    }

    private func running(_ progress: ImportProgress?) -> some HTML {
        div(.id("import-status"), .class("import-form card"), .custom(name: "hx-get", value: "/imports/\(job.id.uuidString)/status"),
            .custom(name: "hx-trigger", value: "every 1s"), .custom(name: "hx-swap", value: "outerHTML")) {
            h1 { texts.importRunningTitle }
            p(.class("import-file")) { job.filename }
            if let progress, progress.total > 0 {
                Elementary.progress(.value(progress.done), .max(progress.total)) {}
                p(.custom(name: "aria-live", value: "polite")) { texts.importProgress(progress.done, progress.total) }
            } else {
                Elementary.progress {}
                p { texts.importReading }
            }
            p(.class("muted")) { texts.importClosable }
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
