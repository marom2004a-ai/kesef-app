import SwiftUI
import SwiftData

struct MoreView: View {
    @Query(filter: #Predicate<Entry> { $0.statusRaw == "pendingReview" }) private var pending: [Entry]

    var body: some View {
        List {
            Section {
                NavigationLink { MorningSettingsView() } label: { Label("חיבור ל-morning", systemImage: "link") }
                NavigationLink { ClientsView() } label: { Label("לקוחות", systemImage: "person.2.fill") }
                NavigationLink { PendingInboxView() } label: {
                    Label("תשלומים שממתינים לאישור", systemImage: "tray.full.fill").badge(pending.count)
                }
                NavigationLink { TransactionsView() } label: { Label("כל התנועות", systemImage: "list.bullet.rectangle") }
                NavigationLink { AdvisorChatView() } label: { Label("היועצת העסקית", systemImage: "sparkles") }
            }
            Section("העסק") {
                NavigationLink { PartnerSettingsView() } label: { Label("שותף וחלוקת רווחים", systemImage: "person.2") }
                NavigationLink { RecurringListView() } label: { Label("הוצאות קבועות (שכירות, ביטוח…)", systemImage: "repeat") }
                NavigationLink { AccountsView() } label: { Label("חשבון העסק", systemImage: "building.columns") }
                NavigationLink { CategoriesView() } label: { Label("קטגוריות", systemImage: "tag") }
            }
            Section("נתונים והגדרות") {
                NavigationLink { CSVImportView() } label: { Label("ייבוא דוח (Excel / CSV)", systemImage: "square.and.arrow.down") }
                NavigationLink { BackupView() } label: { Label("גיבוי ושחזור", systemImage: "externaldrive") }
                NavigationLink { AutomationSetupView() } label: { Label("אוטומציית ביט", systemImage: "bolt.fill") }
                NavigationLink { SettingsView() } label: { Label("הגדרות כלליות ואבטחה", systemImage: "gearshape") }
            }
        }
        .navigationTitle("עוד")
        .kesefScreen()
    }
}

struct SettingsView: View {
    @Environment(AppLock.self) private var lock
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.Key.faceIDEnabled) private var faceID = false
    @AppStorage(AppSettings.Key.lockAfterSeconds) private var lockAfter = 0
    @AppStorage(AppSettings.Key.billRemindersEnabled) private var billReminders = true
    @AppStorage(AppSettings.Key.vatRegistered) private var vatRegistered = true
    @AppStorage(AppSettings.Key.vatRateBP) private var vatRateBP = 1800
    @AppStorage(AppSettings.Key.vatPeriodMonths) private var vatPeriodMonths = 2
    @State private var notifStatus = "בודק…"
    @State private var showErase = false
    @State private var showErase2 = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Toggle("עוסק מורשה (גובה מע״מ)", isOn: $vatRegistered)
                if vatRegistered {
                    Stepper("שיעור מע״מ: \(vatRateBP / 100)%", value: $vatRateBP, in: 0...3000, step: 100)
                    Picker("תקופת דיווח", selection: $vatPeriodMonths) {
                        Text("חודשית").tag(1); Text("דו-חודשית").tag(2)
                    }
                }
            } header: { Text("מע״מ") }
              footer: { Text("השיעור בישראל הוא 18% מינואר 2025. אחוז המע״מ המוכר בכל קטגוריה (למשל רכב 2/3) נקבע במסך הקטגוריות.") }

            Section("אבטחה") {
                Toggle("נעילה עם \(AppLock.biometryName)", isOn: Binding(get: { faceID }, set: { on in
                    Task { let ok = await lock.setEnabled(on); faceID = on && ok }
                }))
                .disabled(!AppLock.canAuthenticate)
                if faceID {
                    Picker("נעל אחרי", selection: $lockAfter) {
                        Text("מיד").tag(0); Text("דקה").tag(60); Text("5 דקות").tag(300)
                    }
                }
                if let e = lock.lastError { Text(e).font(.caption).foregroundStyle(Theme.expense) }
                Text("הנתונים נשמרים במכשיר ומוגנים בהצפנת הקבצים של iOS. קבלות והוצאות נשמרות גם בחשבון ה-morning של העסק, כדי ששני השותפים יראו אותן. מפתחות morning נשמרים רק ב-Keychain של האייפון.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("התראות") {
                LabeledContent("הרשאת התראות", value: notifStatus)
                Button("בקשת הרשאה להתראות") {
                    Task { _ = await NotificationService.requestAuthorization(); await refreshStatus() }
                }
                Toggle("תזכורות לפני חיובים קבועים", isOn: $billReminders)
                    .onChange(of: billReminders) { _, _ in Task { await NotificationService.rescheduleBillReminders(context: context) } }
            }

            Section {
                Button("מחיקת כל הנתונים", role: .destructive) { showErase = true }
                if let message { Text(message).font(.caption) }
            } footer: { Text("מומלץ ליצור גיבוי לפני מחיקה.") }
        }
        .navigationTitle("הגדרות")
        .task { await refreshStatus() }
        .confirmationDialog("למחוק את כל הנתונים?", isPresented: $showErase, titleVisibility: .visible) {
            Button("כן, להמשיך", role: .destructive) { showErase2 = true }
        } message: { Text("כל הנתונים במכשיר יימחקו. מסמכים והוצאות ב-morning לא נמחקים.") }
        .alert("אישור אחרון", isPresented: $showErase2) {
            Button("מחיקה סופית", role: .destructive) {
                do { try BackupService(context: context).eraseAll(); message = "כל הנתונים נמחקו." }
                catch { message = "המחיקה נכשלה: \(error.localizedDescription)" }
            }
            Button("ביטול", role: .cancel) {}
        } message: { Text("לא ניתן לשחזר אלא מקובץ גיבוי.") }
    }

    private func refreshStatus() async {
        switch await NotificationService.authorizationStatus() {
        case .authorized, .provisional, .ephemeral: notifStatus = "מאושרת"
        case .denied: notifStatus = "חסומה — יש לאשר בהגדרות iOS"
        default: notifStatus = "טרם התבקשה"
        }
    }
}

struct PartnerSettingsView: View {
    @AppStorage(AppSettings.Key.partnerName) private var name = "מרום"
    @AppStorage(AppSettings.Key.partnerShareBP) private var shareBP = 5000
    @AppStorage(AppSettings.Key.partnerBasis) private var basisRaw = PartnerBasis.profit.rawValue
    @Query private var entries: [Entry]

    var body: some View {
        let cal = FinanceCalendar.israel
        let settings = PartnerSettings(name: name, shareBasisPoints: shareBP, basis: PartnerBasis(rawValue: basisRaw) ?? .profit)
        let vat = AppSettings.vat
        let st: PartnerStatement = {
            if vat.isRegistered {
                let s = PartnerEngine.split(entries: entries.map(\.snapshot), period: cal.monthRange(.now), partner: settings, vat: vat)
                return PartnerStatement(base: s.base, share: s.partnerShare, paid: s.paidToPartner)
            }
            return PartnerEngine.statement(entries: entries.map(\.snapshot), period: cal.monthRange(.now), settings: settings)
        }()
        Form {
            Section {
                TextField("שם השותף", text: $name)
                Stepper("חלק השותף: \(shareBP / 100)%", value: $shareBP, in: 0...10_000, step: 500)
                Picker("החלוקה מחושבת", selection: $basisRaw) {
                    ForEach(PartnerBasis.allCases) { Text($0.label).tag($0.rawValue) }
                }
            } footer: {
                Text("0% = אין שותף. החלוקה חלה רק על הכנסות והוצאות שסווגו כעסקיות, ומחושבת אחרי מע״מ כשמוגדר עוסק מורשה. פירוט מלא במסך 'מע״מ וחלוקת רווח'.")
            }
            if shareBP > 0 {
                Section("החודש") {
                    LabeledContent("בסיס החישוב") { MoneyText(money: st.base) }
                    LabeledContent("חלק השותף") { MoneyText(money: st.share) }
                    LabeledContent("שולם לשותף") { MoneyText(money: st.paid) }
                    LabeledContent("נותר לשלם") { MoneyText(money: st.owed, font: .headline, colored: st.owed.isNegative) }
                    Text("תשלום לשותף נרשם כתנועה מסוג 'תשלום לשותף'. משיכה שלך מהעסק נרשמת כ'משיכת בעלים' — העברה, לא הוצאה.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("שותף")
    }
}
