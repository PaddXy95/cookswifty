@testable import App
import Foundation
import Testing

@Suite("ImportText")
struct ImportTextTests {
    @Test func isoDurations() {
        #expect(ImportText.minutes("PT1H30M") == 90)
        #expect(ImportText.minutes("P0DT45M") == 45)
        #expect(ImportText.minutes("PT90M") == 90)
        #expect(ImportText.minutes("PT2H") == 120)
        #expect(ImportText.minutes("P1DT2H") == 1_560)
        #expect(ImportText.minutes("PT30M45S") == 31)
    }

    @Test func numbersAreMinutes() {
        #expect(ImportText.minutes(25) == 25)
        #expect(ImportText.minutes(25.0) == 25)
        #expect(ImportText.minutes("40") == 40)
        #expect(ImportText.minutes(["minValue": 15]) == 15)
        #expect(ImportText.minutes(["nonsense", "PT10M"]) == 10)
    }

    @Test func germanAndEnglishFreeText() {
        #expect(ImportText.minutes("1 Stunde 30 Minuten") == 90)
        #expect(ImportText.minutes("1 Std. 30 Min.") == 90)
        #expect(ImportText.minutes("90 min") == 90)
        #expect(ImportText.minutes("1 hour 30 minutes") == 90)
        #expect(ImportText.minutes("2 hrs") == 120)
        #expect(ImportText.minutes("1,5 Stunden") == 90)
    }

    @Test func unreadableIsNil() {
        #expect(ImportText.minutes("etwas Geduld") == nil)
        #expect(ImportText.minutes(nil) == nil)
        #expect(ImportText.minutes("") == nil)
        #expect(ImportText.minutes("PT0M") == nil)
    }

    @Test func htmlToPlainText() {
        #expect(ImportText.plain("Ofen <b>vorheizen</b>&nbsp;&amp; fetten.<br>Dann  backen.") == "Ofen vorheizen & fetten.\nDann backen.")
        #expect(ImportText.plain("<p>Eins</p><p>Zwei &#8211; drei &#x2013; vier &quot;x&quot; &lt;y&gt; &#39;z&#39;</p>") == "Eins\nZwei – drei – vier \"x\" <y> 'z'")
        #expect(ImportText.plain("  Schnell\n\n\n gemacht  ") == "Schnell\n\ngemacht")
    }

    @Test func stringsFromShapes() {
        #expect(ImportText.strings("eins\nzwei") == ["eins", "zwei"])
        #expect(ImportText.strings(["eins", " ", "zwei"]) == ["eins", "zwei"])
        #expect(ImportText.strings([["@type": "PronounceableText", "textValue": "200 g Mehl"]]) == ["200 g Mehl"])
        #expect(ImportText.strings(nil) == [])
    }

    /// Runs `body` and fails when it takes longer than `limit`.
    func expectFast(_ limit: Duration = .seconds(2), _ body: () -> Void) {
        let elapsed = ContinuousClock().measure(body)
        #expect(elapsed < limit, "took \(elapsed)")
    }

    @Test func hostileTextStaysLinear() {
        let opens = String(repeating: "<", count: 300_000)
        expectFast { #expect(ImportText.plain(opens) == opens) }
        let digits = String(repeating: "1", count: 300_000) + " x"
        expectFast { #expect(ImportText.minutes(digits) == nil) }
        let tagsOnly = String(repeating: "<b>", count: 100_000)
        expectFast { #expect(ImportText.plain(tagsOnly).isEmpty) }
    }

    @Test func breaksAndBlockEndsStillBecomeLines() {
        #expect(ImportText.plain("a<br>b<BR/>c< br />d</p>e</ H2 >f<br class=x>g") == "a\nb\nc\nd\ne\nfg")
        #expect(ImportText.plain("3 < 5 und 7 > 2") == "3 2")
        #expect(ImportText.plain("Rest <ohne Ende") == "Rest <ohne Ende")
    }
}
