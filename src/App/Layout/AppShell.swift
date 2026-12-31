import SwiftUI

struct AppShell: View {
    @State private var shortcutNav = ShortcutNavigationBridge.shared

    var body: some View {
        TabView {
            Tab("Home", systemImage: "house.fill") {
                NavigationStack {
                    HomeView()
                }
            }
            Tab("Insights", systemImage: "chart.bar.xaxis") {
                NavigationStack {
                    InsightsView()
                }
            }
            Tab("Accounts", systemImage: "wallet.bifold.fill") {
                NavigationStack {
                    AccountsView()
                }
            }
            Tab("Settings", systemImage: "gearshape.fill") {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .sheet(item: $shortcutNav.pendingAddTransaction) { payload in
            ExpenseView(purchase: nil, prefill: payload)
        }
        .withStyleDebugOverlay()
    }
}
