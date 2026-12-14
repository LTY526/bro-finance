import SwiftUI

struct AppShell: View {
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
        .withStyleDebugOverlay()
    }
}
