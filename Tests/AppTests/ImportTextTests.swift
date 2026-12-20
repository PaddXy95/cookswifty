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
}
