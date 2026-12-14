import SwiftUI

struct AppShell: View {
    var body: some View {
        TabView {
            Tab("Home", systemImage: "house.fill") {
                NavigationStack {
                    HomeView()
                }
            }
            Tab("Accounts", systemImage: "wallet.bifold.fill") {
                NavigationStack {
                    AccountsView()
                }
            }
        }
        .withStyleDebugOverlay()
    }
}
