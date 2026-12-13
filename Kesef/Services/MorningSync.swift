import Foundation
import SwiftData
import SwiftUI
import Observation

/// סנכרון עם morning — המקור המשותף לשני השותפים.
/// • קבלות וחשבוניות שהופקו (מכל טלפון או מהאתר) נכנסות כהכנסות.
/// • הוצאות שאושרו ב-morning נכנסות כהוצאות, עם קישור לצילום.
/// • צילומי הוצאה שנשלחו ועוד לא אושרו מוצגים כ"ממתינות לאישור ב-morning".
/// נתונים נכנסים לספרים רק במצב אמיתי (Production) — מסמכי ניסיון לא נספרים.
@Observable
@MainActor
final class MorningSync {
    static let shared = MorningSync()

    enum State: Equatable { case idle, syncing, done(Date), failed(String), off(String) }

    var state: State = .idle
    /// טיוטות הוצאה שמחכות לאישור ב-morning (צילומים שנשלחו)
    var drafts: [ExpenseDraft] = []

    struct ExpenseDraft: Identifiable, Hashable {
        var id: String
        var supplier: String
        var amount: Money?
        var date: String
        var status: Int
        var url: URL?
        var statusLabel: String {
            switch status {
            case 50: return "הסריקה נכשלה"
            case 200: return "נדחתה"
            default: return "ממתינה לאישור"
            }
        }
    }

    static let lastSyncKey = "morningLastSync"

    static func syncIfStale() async {
        let last = UserDefaults.standard.double(forKey: lastSyncKey)
        if last == 0 || Date().timeIntervalSinceReferenceDate - last > 10 * 60 { await syncNow() }
    }

    static func syncNow() async { await shared.run() }

    private func run() async {
        let env = MorningService.environment
        guard env != .demo, MorningService.isConfigured(env) else {
            state = .off("morning לא מחובר")
            return
        }
        guard state != .syncing else { return }
        state = .syncing
        do {
            // טיוטות הוצאה — בכל סביבה (זה רק תצוגה)
            drafts = try await Self.fetchDrafts(env: env)
            if env == .production {
                let context = Persistence.shared.mainContext
                try await Self.importDocuments(context: context)
                try await Self.importExpenses(context: context)
                try context.save()
            }
            let now = Date()
            UserDefaults.standard.set(now.timeIntervalSinceReferenceDate, forKey: Self.lastSyncKey)
            state = env == .production ? .done(now) : .off("מצב ניסיון — רק תצוגה, לא נכנס לספרים")
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: עזרים

    private static func iso(_ d: Date) -> String {
        let c = FinanceCalendar.israel.calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    private static func parseDay(_ s: String?) -> Date? {
        guard let s, s.count >= 10 else { return nil }
        let parts = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var c = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
        c.timeZone = FinanceCalendar.israel.calendar.timeZone
        return FinanceCalendar.israel.calendar.date(from: c)
    }

    private static func money(_ v: Any?) -> Money? {
        if let n = v as? NSNumber { return Money(decimal: n.decimalValue) }
        if let s = v as? String { return AmountParser.parse(s) }
        return nil
    }

    /// תחילת התקופה לסנכרון: 1 בינואר של השנה הקודמת
    private static var syncStart: Date {
        let cal = FinanceCalendar.israel
        let year = cal.calendar.component(.year, from: .now) - 1
        return cal.date(year: year, month: 1, day: 1)
    }

    private static func pages(_ path: String, body: [String: Any], env: MorningService.Environment = MorningService.environment) async throws -> [[String: Any]] {
        var all: [[String: Any]] = []
        var page = 1
        while page <= 30 {
            var b = body
            b["page"] = page
            b["pageSize"] = 100
            let json = try await MorningService.requestJSON(path, body: b, env: env) as? [String: Any]
            let items = json?["items"] as? [[String: Any]] ?? []
            all += items
            let pagesTotal = json?["pages"] as? Int ?? 1
            if page >= pagesTotal || items.isEmpty { break }
            page += 1
        }
        return all
    }

    // MARK: קבלות / חשבוניות → הכנסות

    private static func importDocuments(context: ModelContext) async throws {
        let vatRegistered = AppSettings.vat.isRegistered
        // עוסק מורשה: ההכנסה נספרת בחשבונית מס (305) ובחשבונית מס-קבלה (320). קבלה (400) באה אחרי חשבונית — לא סופרים פעמיים.
        let types = vatRegistered ? [305, 320] : [400, 320, 305]
        let items = try await pages("documents/search", body: ["fromDate": iso(syncStart), "toDate": iso(.now), "type": types])
        let ledger = Ledger(context: context)
        let existing = Dictionary(ledger.entries().compactMap { e in e.externalRef.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
        let incomeCats = ledger.categories().filter { $0.scope == .business && $0.isIncome }
        for d in items {
            guard let id = d["id"] as? String else { continue }
            let ref = "morning:\(id)"
            let status = d["status"] as? Int ?? 0
            let amount = money(d["amountLocal"]) ?? money(d["amount"]) ?? .zero
            let vat = money(d["vat"]) ?? .zero
            let date = parseDay(d["documentDate"] as? String) ?? .now
            let client = (d["client"] as? [String: Any])?["name"] as? String ?? ""
            let firstRow = (d["income"] as? [[String: Any]])?.first?["description"] as? String ?? ""
            let title = client.isEmpty ? (firstRow.isEmpty ? "הכנסה" : firstRow) : (firstRow.isEmpty ? client : "\(client) — \(firstRow)")
            let number = (d["number"] as? String) ?? (d["number"] as? NSNumber)?.stringValue ?? ""
            let url = (d["url"] as? [String: Any]).flatMap { ($0["he"] as? String) ?? ($0["origin"] as? String) }
            let cancelled = status == 4

            let e: Entry
            if let found = existing[ref] {
                e = found
            } else {
                guard !cancelled, amount.isPositive else { continue }
                e = Entry(kind: .income, status: .confirmed, amount: amount, date: date, title: title, scope: .business, source: .manual)
                e.confirmedAt = .now
                e.categoryID = incomeCats.first { firstRow.contains($0.name) }?.id
                e.accountID = ledger.accounts().first { $0.kind == .businessBank }?.id
                e.externalRef = ref
                context.insert(e)
            }
            e.amount = amount
            e.vatMinor = vatRegistered ? vat.minorUnits : nil
            e.date = date
            if e.title.isEmpty { e.title = title }
            e.remoteFileURL = url
            if !number.isEmpty && !e.note.contains("מס׳ \(number)") {
                e.note = (e.note.isEmpty ? "" : e.note + "\n") + "מסמך morning מס׳ \(number)"
            }
            if cancelled && e.status != .cancelled { e.status = .cancelled; e.updatedAt = .now }
        }
    }

    // MARK: הוצאות שאושרו ב-morning → הוצאות

    private static func importExpenses(context: ModelContext) async throws {
        let cal = FinanceCalendar.israel
        let items = try await pages("expenses/search", body: ["fromDate": iso(syncStart), "toDate": iso(cal.startOfMonth(.now))])
        let ledger = Ledger(context: context)
        let existing = Dictionary(ledger.entries().compactMap { e in e.externalRef.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
        let cats = ledger.categories().filter { $0.scope == .business && !$0.isIncome }
        for x in items {
            guard let id = x["id"] as? String else { continue }
            let ref = "morningExpense:\(id)"
            let status = x["status"] as? Int ?? 0
            let amount = money(x["amountLocal"]) ?? money(x["amount"]) ?? .zero
            let vat = money(x["vat"]) ?? .zero
            let date = parseDay(x["date"] as? String) ?? .now
            let supplier = (x["supplier"] as? [String: Any])?["name"] as? String ?? ""
            let classification = (x["accountingClassification"] as? [String: Any])?["title"] as? String ?? ""
            let desc = x["description"] as? String ?? ""
            let url = x["url"] as? String
            let deleted = status == 100

            let e: Entry
            if let found = existing[ref] {
                e = found
            } else {
                guard !deleted, amount.isPositive else { continue }
                let title = supplier.isEmpty ? (desc.isEmpty ? "הוצאה" : desc) : supplier
                e = Entry(kind: .expense, status: .confirmed, amount: amount, date: date, title: title, scope: .business, source: .manual)
                e.confirmedAt = .now
                e.categoryID = cats.first { !classification.isEmpty && (classification.contains($0.name) || $0.name.contains(classification)) }?.id
                e.accountID = ledger.accounts().first { $0.kind == .businessBank }?.id
                e.externalRef = ref
                context.insert(e)
            }
            e.amount = amount
            e.vatMinor = vat.minorUnits
            e.date = date
            e.remoteFileURL = url
            if deleted && e.status != .cancelled { e.status = .cancelled; e.updatedAt = .now }
        }
    }

    // MARK: טיוטות (צילומים שנשלחו ועוד לא אושרו)

    private static func fetchDrafts(env: MorningService.Environment) async throws -> [ExpenseDraft] {
        let from = FinanceCalendar.israel.addDays(-120, to: .now)
        let items = try await pages("expenses/drafts/search", body: ["fromDate": iso(from), "toDate": iso(.now)], env: env)
        return items.compactMap { d in
            guard let id = d["id"] as? String else { return nil }
            let status = d["status"] as? Int ?? 10
            let exp = d["expense"] as? [String: Any]
            let supplier = (exp?["supplier"] as? [String: Any])?["name"] as? String ?? ""
            return ExpenseDraft(id: id, supplier: supplier, amount: money(exp?["amount"]),
                                date: (exp?["date"] as? String).map { String($0.prefix(10)) } ?? "",
                                status: status, url: (d["url"] as? String).flatMap(URL.init(string:)))
        }
        .filter { $0.status != 200 }
    }
}

/// עזרים לקבצים שמורים ב-morning
enum ExpenseFiles {
    static func hasRemoteFile(_ e: Entry) -> Bool { !(e.remoteFileURL ?? "").isEmpty }
}

/// תג קטן בבית: מצב הסנכרון עם morning
struct SyncBadge: View {
    @State private var sync = MorningSync.shared

    var body: some View {
        Button { Task { await MorningSync.syncNow() } } label: {
            HStack(spacing: 6) {
                switch sync.state {
                case .syncing:
                    ProgressView().controlSize(.small)
                    Text("מסנכרן…")
                case .done:
                    Image(systemName: "checkmark.icloud.fill").foregroundStyle(Theme.income)
                    Text("מסונכרן")
                case .failed:
                    Image(systemName: "exclamationmark.icloud.fill").foregroundStyle(Theme.expense)
                    Text("שגיאה")
                case .off, .idle:
                    Image(systemName: "icloud.slash").foregroundStyle(Theme.mutedText)
                    Text("morning")
                }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("סנכרון עם morning")
    }
}
