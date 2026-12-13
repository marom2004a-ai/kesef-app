import SwiftUI
import SwiftData

/// תשלומים נכנסים שממתינים לאישור (מביט / SMS). לחיצה פותחת אישור והפקת קבלה.
struct PendingInboxView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Entry> { $0.statusRaw == "pendingReview" }, sort: \Entry.date, order: .reverse)
    private var pending: [Entry]
    @State private var reviewing: Entry?

    var body: some View {
        List {
            if pending.isEmpty {
                EmptyStateView(symbol: "checkmark.circle", title: "אין תשלומים שממתינים",
                               message: "תשלומים נכנסים מביט או מהעברות יופיעו כאן אחרי שתגדיר את האוטומציה (עוד ← אוטומציית ביט).")
                    .listRowBackground(Color.clear)
            }
            ForEach(pending) { e in
                Button { reviewing = e } label: {
                    HStack(spacing: 12) {
                        Image(systemName: e.kind == .income ? "arrow.down.circle.fill" : "tray.full.fill")
                            .font(.title3).foregroundStyle(Theme.gold)
                            .frame(width: 36, height: 36)
                            .background(Theme.surfaceHigh, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title.isEmpty ? "תשלום נכנס" : e.title).lineLimit(1)
                            Text(Fmt.dateTime(e.createdAt)).font(.caption).foregroundStyle(Theme.mutedText)
                        }
                        Spacer()
                        MoneyText(money: e.amount, font: .body.weight(.semibold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button("דחייה", role: .destructive) {
                        e.status = .cancelled
                        e.updatedAt = .now
                        try? context.save()
                        NotificationService.removePendingNotification(entryID: e.id)
                    }
                }
            }
        }
        .navigationTitle("ממתינים לאישור")
        .kesefScreen()
        .sheet(item: $reviewing) { e in NavigationStack { BusinessIncomeView(awaiting: e) } }
        .onChange(of: router.reviewEntryID) { _, id in openFromRouter(id) }
        .onAppear { openFromRouter(router.reviewEntryID) }
    }

    private func openFromRouter(_ id: UUID?) {
        guard let id else { return }
        if let e = pending.first(where: { $0.id == id }) { reviewing = e }
        router.reviewEntryID = nil
    }
}
