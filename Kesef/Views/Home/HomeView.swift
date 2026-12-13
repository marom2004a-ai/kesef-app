import SwiftUI
import SwiftData

/// מסך הבית של העסק: כמה הרווחנו אחרי מע״מ, כמה מע״מ לשלם, החלוקה עם השותף,
/// ושני כפתורים גדולים — קבלה ללקוח וצילום הוצאה.
struct HomeView: View {
    @Environment(AppRouter.self) private var router
    @Query(filter: #Predicate<Entry> { $0.scopeRaw == "business" }) private var entries: [Entry]
    @Query private var categories: [Category]
    @AppStorage(AppSettings.Key.vatRegistered) private var vatRegistered = true
    @AppStorage(AppSettings.Key.partnerShareBP) private var partnerBP = 0
    @AppStorage(AppSettings.Key.partnerName) private var partnerName = "מרום"

    private let cal = FinanceCalendar.israel

    private struct Model {
        var series: [MonthPoint]
        var profit: Money
        var changeBP: Int?
        var isRecord: Bool
        var partnerShare: Money?
        var vat: VatStatement
        var vatPeriod: Range<Date>
        var awaitingIncome: Int
        var missingReceipts: Int
        var periodExpenseCount: Int
        var pendingCount: Int
        var companion: CompanionMessage
    }

    private func buildModel() -> Model {
        let all = entries.map(\.snapshot)
        let deductible = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.vatDeductibleBP) })
        let vatSettings = AppSettings.vat
        let series = MonthlySeries.businessProfit(entries: all, months: 6, now: .now, vat: vatSettings, deductibleBP: deductible, calendar: cal)
        let current = series.last?.value ?? .zero
        let previous = series.count > 1 ? series[series.count - 2].value : .zero
        let period = VatEngine.period(containing: .now, settings: vatSettings, calendar: cal)
        let st = VatEngine.statement(entries: all, period: period, settings: vatSettings, deductibleBP: deductible, calendar: cal)

        let expenses = entries.filter { $0.kind == .expense && $0.status == .confirmed }.sorted { $0.date > $1.date }
        let inPeriod = expenses.filter { period.contains($0.date) }
        let missing = inPeriod.filter { $0.receiptImage == nil && !ExpenseFiles.hasRemoteFile($0) }.count
        let streak = Streaks.receipts(hasReceiptNewestFirst: expenses.prefix(60).map { $0.receiptImage != nil || ExpenseFiles.hasRemoteFile($0) })
        let since = IncomeReceipts.since
        let awaiting = entries.filter { IncomeReceipts.isAwaiting($0, since: since) }.count
        let pending = entries.filter { $0.status == .pendingReview }.count
        let share: Money? = (partnerBP > 0 && current.isPositive) ? current.multiplied(byBasisPoints: partnerBP) : nil
        let change = MonthlySeries.changeBP(current: current, previous: previous)
        let companion = CompanionAdvisor.message(CompanionInput(
            isBusiness: true, pendingCount: pending, missingReceipts: missing, receiptStreak: streak, changeBP: change,
            isRecordMonth: MonthlySeries.isRecord(series), dayOfMonth: cal.day(.now), incomesAwaitingReceipt: awaiting))
        return Model(series: series, profit: current, changeBP: change, isRecord: MonthlySeries.isRecord(series),
                     partnerShare: share, vat: st, vatPeriod: period, awaitingIncome: awaiting, missingReceipts: missing,
                     periodExpenseCount: inPeriod.count, pendingCount: pending, companion: companion)
    }

    var body: some View {
        let m = buildModel()
        ScrollView {
            VStack(spacing: 14) {
                header
                heroCard(m)
                if m.pendingCount > 0 { pendingCard(m.pendingCount) }
                NavigationLink { ReceiptsHubView() } label: { CompanionCard(message: m.companion) }
                    .buttonStyle(.plain)
                if vatRegistered { vatCard(m) }
                HStack(spacing: 10) {
                    awaitingTile(m)
                    receiptsTile(m)
                }
                Color.clear.frame(height: 4)
            }
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
        .refreshable { await MorningSync.syncNow() }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .task { await MorningSync.syncIfStale() }
        .onAppear {
            if m.isRecord && cal.day(.now) >= 10 {
                Celebrations.shared.celebrate("record-\(cal.monthKey(.now))", message: "חודש שיא לעסק! 🏆")
            }
        }
    }

    // MARK: חלקים

    private var greeting: String {
        switch cal.calendar.component(.hour, from: .now) {
        case 5..<12: return "בוקר טוב"
        case 12..<17: return "צהריים טובים"
        case 17..<22: return "ערב טוב"
        default: return "לילה טוב"
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting).font(.system(size: 26, weight: .bold, design: .rounded))
                Text("חברים על 4 · \(Fmt.monthYear(.now))").font(.subheadline).foregroundStyle(Theme.mutedText)
            }
            Spacer()
            SyncBadge()
        }
        .padding(.top, 8)
    }

    private func heroCard(_ m: Model) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("העסק הרוויח החודש · אחרי מע״מ").font(.subheadline).foregroundStyle(Theme.mutedText)
            MoneyText(money: m.profit, font: .system(size: 46, weight: .bold, design: .rounded),
                      color: m.profit.isNegative ? Theme.expense : Theme.goldBright)
            HStack(spacing: 8) {
                if let c = m.changeBP {
                    Label("\(abs(c) / 100)% מהחודש שעבר", systemImage: c >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(c >= 0 ? Theme.income : Theme.expense)
                        .background((c >= 0 ? Theme.income : Theme.expense).opacity(0.14), in: Capsule())
                }
                if m.isRecord {
                    Text("🏆 שיא").font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(Theme.goldBright).background(Theme.gold.opacity(0.15), in: Capsule())
                }
            }
            if let share = m.partnerShare {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("החלק שלך").font(.caption).foregroundStyle(Theme.mutedText)
                        MoneyText(money: m.profit - share, font: .headline)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("החלק של \(partnerName)").font(.caption).foregroundStyle(Theme.mutedText)
                        MoneyText(money: share, font: .headline)
                    }
                }
            }
            MiniBars(points: m.series).frame(height: 54).padding(.top, 4)
        }
        .card()
    }

    private func vatCard(_ m: Model) -> some View {
        NavigationLink { VatReportView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "percent").font(.title3.weight(.semibold)).foregroundStyle(Theme.gold)
                    .frame(width: 40, height: 40).background(Theme.gold.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.vat.vatPayable.isNegative ? "החזר מע״מ צפוי" : "מע״מ לתשלום עד \(Fmt.dayMonth(m.vat.dueDate))")
                        .font(.subheadline).foregroundStyle(Theme.mutedText)
                    MoneyText(money: m.vat.vatPayable.absolute, font: .title3.weight(.bold))
                    Text("תקופה \(reportPeriodTitle(m.vatPeriod, months: AppSettings.vat.periodMonths))")
                        .font(.caption2).foregroundStyle(Theme.mutedText)
                }
                Spacer()
                Image(systemName: "chevron.left").foregroundStyle(Theme.mutedText)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func pendingCard(_ count: Int) -> some View {
        Button { router.showPending = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").font(.title3).foregroundStyle(Theme.onGold)
                    .frame(width: 40, height: 40).background(Theme.gold, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 1 ? "תשלום אחד מחכה לאישור" : "\(count) תשלומים מחכים לאישור").font(.headline)
                    Text("ביט / העברות — אישור והפקת קבלה").font(.caption).foregroundStyle(Theme.mutedText)
                }
                Spacer()
                Image(systemName: "chevron.left").foregroundStyle(Theme.mutedText)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func smallTile<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(Theme.mutedText)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.hairline.opacity(0.6), lineWidth: 0.5))
    }

    private func awaitingTile(_ m: Model) -> some View {
        NavigationLink { ReceiptsHubView() } label: {
            smallTile("הכנסות בלי קבלה") {
                Text("\(m.awaitingIncome)").font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(m.awaitingIncome == 0 ? Theme.income : Theme.warning)
                Text(m.awaitingIncome == 0 ? "הכול מסודר ✓" : "לחץ להפקה").font(.caption2).foregroundStyle(Theme.mutedText)
            }
        }
        .buttonStyle(.plain)
    }

    private func receiptsTile(_ m: Model) -> some View {
        let done = m.periodExpenseCount - m.missingReceipts
        return NavigationLink { BusinessPeriodReportView() } label: {
            smallTile("קבלות הוצאה בתקופה") {
                Text("\(done)/\(m.periodExpenseCount)").font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                ProgressView(value: m.periodExpenseCount == 0 ? 1 : Double(done) / Double(m.periodExpenseCount))
                    .tint(m.missingReceipts == 0 ? Theme.income : Theme.gold)
            }
        }
        .buttonStyle(.plain)
    }

    /// שני הכפתורים הגדולים — הדברים שעושים כל יום
    private var actionBar: some View {
        HStack(spacing: 10) {
            Button { router.showQuickAdd = .income } label: {
                Label("קבלה ללקוח", systemImage: "doc.badge.plus").frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.gold)
            Button { router.showQuickAdd = .expense } label: {
                Label("צילום הוצאה", systemImage: "camera.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.gold.opacity(0.6), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Theme.background)
    }
}

/// גרף עמודות קטן של 6 חודשים — החודש הנוכחי בזהב
struct MiniBars: View {
    var points: [MonthPoint]

    var body: some View {
        let maxAbs = max(1, points.map { abs($0.value.minorUnits) }.max() ?? 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                let isLast = i == points.count - 1
                VStack(spacing: 4) {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(p.value.isNegative ? Theme.expense.opacity(0.6) : (isLast ? Theme.gold : Theme.hairline))
                        .frame(height: max(4, 36 * CGFloat(abs(p.value.minorUnits)) / CGFloat(maxAbs)))
                    Text(Fmt.shortMonth(p.monthStart)).font(.system(size: 10)).foregroundStyle(isLast ? Theme.goldBright : Theme.mutedText)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}
