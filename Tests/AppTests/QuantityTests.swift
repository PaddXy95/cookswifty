@testable import App
import Testing

@Suite("Quantity")
struct QuantityTests {
    @Test func parsesLeadingAmounts() {
        #expect(Quantity.parse("500 g Mehl") == Quantity(low: 500, high: nil, text: "500", rest: " g Mehl"))
        #expect(Quantity.parse("1,5 kg Äpfel")?.low == 1.5)
        #expect(Quantity.parse("0.25 l Milch")?.low == 0.25)
        #expect(Quantity.parse("3 Eier")?.rest == " Eier")
        #expect(Quantity.parse("1/2 TL Salz")?.low == 0.5)
        #expect(Quantity.parse("½ Zitrone")?.low == 0.5)
        #expect(Quantity.parse("1 1/2 Tassen Wasser")?.low == 1.5)
        #expect(Quantity.parse("1½ Tassen")?.low == 1.5)
        #expect(Quantity.parse("2-3 Zehen Knoblauch") == Quantity(low: 2, high: 3, text: "2-3", rest: " Zehen Knoblauch"))
        #expect(Quantity.parse("2 – 3 EL Öl")?.high == 3)
    }

    @Test func noAmountIsNil() {
        #expect(Quantity.parse("Salz und Pfeffer") == nil)
        #expect(Quantity.parse("Zimt") == nil)
        #expect(Quantity.parse("") == nil)
        #expect(Quantity.parse("Eier (3)") == nil)
    }

    @Test func baseServingsIsTheFirstNumber() {
        #expect(Quantity.baseServings("20 Stück") == 20)
        #expect(Quantity.baseServings("4") == 4)
        #expect(Quantity.baseServings("für 4 Personen") == 4)
        #expect(Quantity.baseServings("1 Laib") == 1)
        #expect(Quantity.baseServings("ein Blech") == nil)
        #expect(Quantity.baseServings("0") == nil)
    }
}
