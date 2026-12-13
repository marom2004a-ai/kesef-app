import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Entry> { $0.statusRaw == "pendingReview" }) private var pending: [Entry]

    @Environment(\.modelContext) private var context

    var body: some View {
        #if DEBUG
        if let s = DemoMode.screen, DemoMode.standalone.contains(s) {
            NavigationStack { DemoMode.standaloneView(s) }
        } else {
            main
                .task { if DemoMode.isOn { DemoMode.applyNavigation(router: router, context: context) } }
        }
        #else
        main
        #endif
    }

    private var main: some View {
        @Bindable var router = router
        return ZStack {
            TabView(selection: $router.selectedTab) {
                NavigationStack { HomeView() }
                    .tabItem { Label("בית", systemImage: "house.fill") }
                    .tag(AppTab.home)
                NavigationStack { ReceiptsListView() }
                    .tabItem { Label("קבלות", systemImage: "doc.text.fill") }
                    .tag(AppTab.receipts)
                NavigationStack { ExpenseReceiptsListView() }
                    .tabItem { Label("הוצאות", systemImage: "camera.fill") }
                    .tag(AppTab.expenses)
                NavigationStack { ReceiptsHubView() }
                    .tabItem { Label("דוחות ומע״מ", systemImage: "chart.bar.doc.horizontal.fill") }
                    .tag(AppTab.reports)
                NavigationStack { MoreView() }
                    .tabItem { Label("עוד", systemImage: "square.grid.2x2.fill") }
                    .badge(pending.count)
                    .tag(AppTab.more)
            }
            .sheet(item: $router.showQuickAdd) { kind in
                NavigationStack {
                    if kind == .income { BusinessIncomeView() } else { ExpenseReceiptCaptureView() }
                }
            }
            .sheet(isPresented: $router.showPending) {
                NavigationStack {
                    PendingInboxView()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("סגירה") { router.showPending = false } } }
                }
            }

            CelebrationOverlay()

            // הסתרת נתונים במעבר בין אפליקציות
            if scenePhase != .active && lock.isEnabled {
                PrivacyCover()
            }
            if lock.isLocked {
                LockScreen()
            }
        }
        .task { await AppLifecycle.refresh() }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(.secondary)
        }
    }
}

struct LockScreen: View {
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill").font(.system(size: 56)).foregroundStyle(Theme.accent)
                Text("הנתונים נעולים").font(.title2.bold())
                Text("כדי לראות את המידע הפיננסי שלך יש לאמת זהות.").foregroundStyle(.secondary)
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("פתח עם \(AppLock.biometryName)", systemImage: "faceid")
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.gold)
                .padding(.horizontal, 40)
                if let e = lock.lastError { Text(e).font(.footnote).foregroundStyle(Theme.expense) }
            }
            .padding()
        }
        // בקשת Face ID רק כשהאפליקציה באמת פעילה על המסך — בקשה בזמן מעבר נכשלת ומציגה שגיאה
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, scenePhase == .active else { return }
            await lock.unlock()
        }
    }
}
