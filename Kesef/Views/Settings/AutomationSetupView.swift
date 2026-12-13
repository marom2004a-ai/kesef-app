import SwiftUI

/// הגדרת אוטומציה לתשלומים נכנסים מביט / העברות (מבוסס SMS)
struct AutomationSetupView: View {
    @State private var notifStatus = ""

    var body: some View {
        List {
            Section("מצב") {
                LabeledContent("הרשאת התראות", value: notifStatus)
                if notifStatus != "מאושרת" {
                    Button("אישור התראות") { Task { _ = await NotificationService.requestAuthorization(); await refresh() } }
                }
            }
            Section {
                Text("1. קיצורים ← אוטומציה ← + ← הודעה.")
                Text("2. ״ההודעה מכילה״: מילה שמופיעה בהודעה על תשלום, למשל ״העביר לך״ (אפשר גם לבחור את השולח).")
                Text("3. ״הפעל מיד״ ← קיצור חדש ← הוסף פעולה: ״רישום תשלום נכנס״ של הכסף שלי.")
                Text("4. בשדה ״טקסט ההודעה״ בחר ״קלט של קיצור״ (תוכן ההודעה).")
                Text("מעכשיו כל תשלום כזה יופיע ב״ממתינים לאישור״ עם התראה — לחיצה פותחת אישור והפקת קבלה, עם פרטי הלקוח אם הוא שמור.")
                    .font(.caption).foregroundStyle(Theme.mutedText)
            } header: { Text("תשלומים נכנסים מלקוחות (ביט / העברות)") }
              footer: { Text("עובד רק אם מגיעה הודעת SMS על התשלום. התראה רגילה של אפליקציה (בלי SMS) — אפל לא מאפשרת לקיצורים לקרוא אותה.") }
        }
        .navigationTitle("אוטומציית ביט")
        .kesefScreen()
        .task { await refresh() }
    }

    private func refresh() async {
        switch await NotificationService.authorizationStatus() {
        case .authorized, .provisional, .ephemeral: notifStatus = "מאושרת"
        case .denied: notifStatus = "חסומה — יש לאשר בהגדרות iOS"
        default: notifStatus = "טרם התבקשה"
        }
    }
}
