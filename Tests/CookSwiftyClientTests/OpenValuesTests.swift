import CookSwiftyClient
import Foundation
import Testing

@Suite struct OpenValuesTests {
    /// The enum values of a schema in the API spec (`enum: [a, b]` right below `<name>:`).
    func specValues(_ schema: String) throws -> [String] {
        let spec = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/CookSwiftyAPI/openapi.yaml")
        let text = try String(contentsOf: spec, encoding: .utf8)
        let block = try #require(text.components(separatedBy: "\n    \(schema):\n").dropFirst().first)
        let line = try #require(block.split(separator: "\n").first { $0.contains("enum: [") })
        let inner = line.split(separator: "[")[1].split(separator: "]")[0]
        return inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    @Test func knownListsMatchSpec() throws {
        #expect(ImportJobStatusValue.known.map(\.rawValue) == (try specValues("ImportJobStatus")))
        #expect(ImportNoteKindValue.known.map(\.rawValue) == (try specValues("ImportNoteKind")))
    }

    @Test func unknownValuesDecode() throws {
        let json = #"{"id":"0F2B4D63-8E57-4E0A-9C5B-3B1E2D4F5A6B","filename":"x.zip","status":"paused","summary":{"created":[],"skipped":[],"failed":[],"notes":[{"title":"A","kind":"too_spicy"}]}}"#
        let job = try JSONDecoder().decode(Components.Schemas.ImportJob.self, from: Data(json.utf8))
        #expect(job.status.rawValue == "paused")
        #expect(job.status.isKnown == false)
        #expect(job.summary?.notes.first?.kind.rawValue == "too_spicy")
        #expect(ImportJobStatusValue.finished.isKnown)
    }
}
