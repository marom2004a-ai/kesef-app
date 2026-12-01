import Foundation
import SwiftData
import UIKit

/// תור קליטה לרכישות Apple Pay.
/// הפעולה מהקיצורים רצה לפעמים כשהאייפון נעול (משלמים בלחיצה כפולה על הכפתור הצדדי),
/// ואז מסד הנתונים המוצפן לא תמיד נגיש. לכן הפעולה רק שומרת את הרכישה בתור קטן
/// (UserDefaults — נגיש גם כשהמכשיר נעול אחרי פתיחה ראשונה) ושולחת התראה,
/// והאפליקציה מעבירה את התור למסד הנתונים כשהיא נפתחת / כשלוחצים על ההתראה.
/// כך עושות גם אפליקציות אחרות שקולטות רכישות מ-Wallet.
enum CaptureQueue {
    struct Capture: Codable, Equatable {
        var id: UUID
        var amountText: String?
        var merchant: String?
        var card: String?
        var details: String?
        var receivedAt: Date
    }

    static let key = "applePayCaptureQueue"

    static func load() -> [Capture] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Capture].self, from: data)) ?? []
    }

    private static func save(_ list: [Capture]) {
        if let data = try? JSONEncoder().encode(Array(list.suffix(100))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func enqueue(_ c: Capture) {
        var list = load()
        list.append(c)
        save(list)
    }

    /// מעביר את כל הרכישות שבתור למסד הנתונים (כממתינות לאישור). בטוח לקרוא כמה פעמים.
    @MainActor
    @discardableResult
    static func importPending(context: ModelContext) -> Int {
        guard UIApplication.shared.isProtectedDataAvailable else { return 0 }
        let list = load()
        guard !list.isEmpty else { return 0 }
        var remaining: [Capture] = []
        var imported = 0
        let service = PendingTransactionService(context: context)
        for c in list {
            // כבר נקלטה (למשל ייבוא כפול)
            if Ledger(context: context).entry(id: c.id) != nil { continue }
            do {
                _ = try service.ingestApplePay(amountText: c.amountText, merchant: c.merchant, cardLabel: c.card,
                                               details: c.details, entryID: c.id, receivedAt: c.receivedAt)
                imported += 1
            } catch {
                remaining.append(c)
            }
        }
        save(remaining)
        return imported
    }
}
