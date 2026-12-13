import SwiftUI
import Observation

/// הלשוניות של האפליקציה העסקית: בית, קבלות, הוצאות, דוחות, עוד.
enum AppTab: Hashable {
    case home, receipts, expenses, reports, more
}

/// ניווט גלובלי: פתיחת תשלום נכנס מהתראה / מ-App Intent, ופתיחת "קבלה ללקוח" / "צילום הוצאה" מכל מקום
@Observable
@MainActor
final class AppRouter {
    static let shared = AppRouter()

    var selectedTab: AppTab = .home
    /// תשלום נכנס לפתוח במסך האישור
    var reviewEntryID: UUID?
    var showQuickAdd: QuickAddKind?
    var showPending = false

    func openPending(_ id: UUID) {
        showPending = true
        reviewEntryID = id
    }
}

/// income = הכנסה + קבלה ללקוח; expense = צילום הוצאה
enum QuickAddKind: String, Identifiable {
    case expense, income
    var id: String { rawValue }
}
