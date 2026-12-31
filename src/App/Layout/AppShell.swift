import SwiftUI

enum AppShellTab: Hashable {
    case home
    case insights
    case accounts
    case settings
}

struct AppShell: View {
    @State private var shortcutNav = ShortcutNavigationBridge.shared
    @State private var selectedTab: AppShellTab = .home
    @State private var tabBarCollapseState = BroTabBarCollapseState()

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house.fill", value: AppShellTab.home) {
                NavigationStack {
                    HomeView()
                }
            }
            Tab("Insights", systemImage: "chart.bar.xaxis", value: AppShellTab.insights) {
                NavigationStack {
                    InsightsView()
                }
            }
            Tab("Accounts", systemImage: "wallet.bifold.fill", value: AppShellTab.accounts) {
                NavigationStack {
                    AccountsView()
                }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppShellTab.settings) {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .withStyleDebugOverlay()
        .broTabBarStyle(collapseState: tabBarCollapseState)
        .sheet(item: $shortcutNav.pendingAddTransaction) { payload in
            ExpenseView(purchase: nil, prefill: payload)
        }
        .onChange(of: selectedTab) { _, _ in
            tabBarCollapseState.expand()
        }
    }
}
