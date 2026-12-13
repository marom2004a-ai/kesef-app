import Foundation

/// מפענח טקסט שזוהה מצילום קבלה (OCR) לסכום, מע״מ, תאריך וספק.
/// זהיר: מעדיף שורות עם מילות מפתח ("סה״כ", "לתשלום", "מע״מ"). מה שלא בטוח — נשאר ריק להשלמה ידנית.
public enum ReceiptTextParser {
    public struct Result: Equatable, Sendable {
        public var total: Money?
        public var vat: Money?
        public var date: Date?
        public var supplier: String?
    }

    static let totalKeys = ["סה\"כ לתשלום", "סה״כ לתשלום", "לתשלום", "סה\"כ", "סה״כ", "סהכ", "total", "סכום כולל", "סך הכל", "סך הכול", "amount due"]
    static let vatKeys = ["מע\"מ", "מע״מ", "מעמ", "vat"]
    static let excludeTotalKeys = ["לפני מע", "ללא מע", "חייב במע", "subtotal", "עודף", "change", "שולם במזומן"]

    /// סכומים בשורה: 1,234.50 / 1234.5 / 45.90 / ‎₪ 12
    static func amounts(in rawLine: String) -> [Money] {
        // אחוזים (18%) אינם סכומים
        let line = rawLine.replacingOccurrences(of: #"\d+(?:\.\d+)?\s*%"#, with: " ", options: .regularExpression)
        let pattern = #"(?<![\d.,])(\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+\.\d{1,2}|\d+)(?![\d])"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = line as NSString
        return re.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let s = ns.substring(with: m.range(at: 1))
            // מספרים ארוכים בלי נקודה עשרונית הם כנראה מספרי קבלה/טלפון/ח״פ
            if !s.contains(".") && s.replacingOccurrences(of: ",", with: "").count > 5 { return nil }
            return AmountParser.parse(s)?.absolute
        }
        .filter { $0.isPositive }
    }

    static func lower(_ s: String) -> String { s.lowercased() }

    public static func parse(lines raw: [String], calendar cal: FinanceCalendar = .israel) -> Result {
        let lines = raw.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var r = Result()

        // סכום כולל: שורה עם מילת "סה״כ"/"לתשלום" (לא "לפני מע״מ"), הסכום הגדול בה או בשורה שאחריה
        var totals: [Money] = []
        for (i, l) in lines.enumerated() {
            let low = lower(l)
            guard totalKeys.contains(where: { low.contains(lower($0)) }),
                  !excludeTotalKeys.contains(where: { low.contains(lower($0)) }) else { continue }
            var found = amounts(in: l)
            if found.isEmpty, i + 1 < lines.count { found = amounts(in: lines[i + 1]) }
            if let m = found.max() { totals.append(m) }
        }
        let withDecimals = lines.flatMap { l in amounts(in: l).filter { $0.minorUnits % 100 != 0 || l.contains(".") } }
        r.total = totals.max() ?? withDecimals.max()

        // מע״מ: שורה עם "מע״מ" — הסכום הקטן מהכולל (לא האחוז 17/18)
        for (i, l) in lines.enumerated() {
            let low = lower(l)
            guard vatKeys.contains(where: { low.contains(lower($0)) }),
                  !low.contains("לפני"), !low.contains("ללא"), !low.contains("חייב") else { continue }
            var found = amounts(in: l).filter { !( $0.minorUnits == 1700 || $0.minorUnits == 1800) || l.contains(".") }
            if found.isEmpty, i + 1 < lines.count { found = amounts(in: lines[i + 1]) }
            if let total = r.total { found = found.filter { $0 < total } }
            if let v = found.max() { r.vat = v; break }
        }
        // מע״מ לא סביר (יותר מ-20% מהכולל) — מוותרים
        if let v = r.vat, let t = r.total, v.minorUnits * 100 > t.minorUnits * 20 { r.vat = nil }

        // תאריך: 24/11/2026, 24.11.26, 24-11-2026
        if let re = try? NSRegularExpression(pattern: #"(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})"#) {
            for l in lines {
                let ns = l as NSString
                guard let m = re.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)),
                      let d = Int(ns.substring(with: m.range(at: 1))), let mo = Int(ns.substring(with: m.range(at: 2))),
                      var y = Int(ns.substring(with: m.range(at: 3))) else { continue }
                if y < 100 { y += 2000 }
                guard (1...31).contains(d), (1...12).contains(mo), (2015...2100).contains(y) else { continue }
                let date = cal.date(year: y, month: mo, day: d)
                if date <= Date().addingTimeInterval(86_400) { r.date = date; break }
            }
        }

        // ספק: השורה הראשונה שיש בה אותיות ולא מילות מערכת
        let skip = ["קבלה", "חשבונית", "מקור", "העתק", "עוסק", "ח.פ", "ח\"פ", "טל", "tel", "תאריך", "קופה", "www", "@"]
        r.supplier = lines.prefix(6).first { l in
            let letters = l.filter { $0.isLetter }.count
            return letters >= 2 && letters * 2 >= l.count / 2 && !skip.contains(where: { lower(l).contains(lower($0)) })
        }.map { String($0.prefix(40)) }
        return r
    }
}
