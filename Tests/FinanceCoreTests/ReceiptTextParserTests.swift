import XCTest
#if canImport(FinanceCore)
@testable import FinanceCore
#else
@testable import Kesef
#endif

// קבלות לדוגמה בלבד (ספקים וסכומים מומצאים)
final class ReceiptTextParserTests: XCTestCase {
    func testTypicalSupermarketReceipt() {
        let lines = [
            "סופר בדיקה בע\"מ",
            "ח.פ 512345678",
            "תאריך: 03/11/2026  14:22",
            "חלב 3%           6.90",
            "לחם              12.50",
            "סה\"כ לפני מע\"מ   99.15",
            "מע\"מ 18%         17.85",
            "סה\"כ לתשלום     117.00",
            "אשראי            117.00",
        ]
        let r = ReceiptTextParser.parse(lines: lines, calendar: cal)
        XCTAssertEqual(r.total, ILS(117))
        XCTAssertEqual(r.vat, ILS(17, 85))
        XCTAssertEqual(r.supplier, "סופר בדיקה בע\"מ")
        XCTAssertEqual(cal.calendar.dateComponents([.year, .month, .day], from: r.date!), DateComponents(year: 2026, month: 11, day: 3))
    }

    func testTotalOnNextLineAndShortYear() {
        let r = ReceiptTextParser.parse(lines: ["תחנת דלק בדיקה", "24.10.26", "לתשלום", "250.40"], calendar: cal)
        XCTAssertEqual(r.total, ILS(250, 40))
        XCTAssertEqual(cal.calendar.component(.year, from: r.date!), 2026)
        XCTAssertNil(r.vat)
    }

    func testIgnoresLongNumbersAndImplausibleVAT() {
        let r = ReceiptTextParser.parse(lines: ["חנות בדיקה", "קבלה מס 1234567", "TOTAL 45.90", "מע\"מ 40.00"], calendar: cal)
        XCTAssertEqual(r.total, ILS(45, 90))
        XCTAssertNil(r.vat, "מע״מ גבוה מ-20% מהסכום לא סביר")
    }

    func testFallbackToLargestDecimal() {
        let r = ReceiptTextParser.parse(lines: ["ספק", "פריט 12.00", "פריט 30.50"], calendar: cal)
        XCTAssertEqual(r.total, ILS(30, 50))
    }
}
