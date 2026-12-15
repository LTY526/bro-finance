import AppIntents
import Application
import Domain
import SwiftUI

struct ShortcutsCatalogView: View {
    @Environment(AppModel.self) private var model
    @State private var errorMessage: String?

    private struct PrebuiltShortcutInfo: Identifiable {
        let id: String
        let title: String
        let icon: String
        let phrase: String
        let summary: String
    }

    private struct CatalogActionInfo: Identifiable {
        let id: String
        let title: String
        let icon: String
        let modeBadge: String
        let summary: String
        let parameters: [String]
    }

    private static let prebuiltShortcuts: [PrebuiltShortcutInfo] = [
        PrebuiltShortcutInfo(
            id: "quickExpense",
            title: "Quick Expense",
            icon: "bolt.circle.fill",
            phrase: "“Quick expense in bro-finance”",
            summary: "Logs an Uncategorized expense in the background. Bind to the Action Button for 2-second capture."
        ),
        PrebuiltShortcutInfo(
            id: "addTransaction",
            title: "Add Transaction",
            icon: "plus.circle.fill",
            phrase: "“Add transaction in bro-finance”",
            summary: "Opens bro-finance straight to the Add Transaction sheet (honoring Face ID lock if enabled)."
        )
    ]

    private static let catalogActions: [CatalogActionInfo] = [
        CatalogActionInfo(
            id: "logTransaction",
            title: "Log Transaction",
            icon: "bolt.fill",
            modeBadge: "Background",
            summary: "Records an expense tagged #shortcut as Uncategorized (or a matching category). Protects reserved savings pots.",
            parameters: ["Amount", "Account?", "Note?", "Category?"]
        ),
        CatalogActionInfo(
            id: "openAddTransaction",
            title: "Open Add Transaction",
            icon: "square.and.pencil",
            modeBadge: "Opens App",
            summary: "Launches bro-finance directly into the Add Transaction form with optional prefilled values.",
            parameters: ["Amount?", "Note?", "Account?"]
        ),
        CatalogActionInfo(
            id: "getAccountBalance",
            title: "Get Account Balance",
            icon: "banknote",
            modeBadge: "Returns Number",
            summary: "Returns an account’s current balance for Shortcut math. Blocked whenever Face ID lock or Hide balances is enabled.",
            parameters: ["Account?"]
        ),
        CatalogActionInfo(
            id: "contributeToSavingsGoal",
            title: "Contribute to Savings Goal",
            icon: "target",
            modeBadge: "Background",
            summary: "Reserves available funds from a same-currency liquid account into an active savings goal.",
            parameters: ["Savings Goal", "Amount", "Account?", "Note?"]
        )
    ]

    private var defaultAccountBinding: Binding<UUID?> {
        Binding(
            get: { model.ledger.defaultShortcutAccountID },
            set: { selectedID in
                do {
                    try model.setDefaultShortcutAccount(selectedID)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        )
    }

    var body: some View {
        List {
            defaultAccountSection
            openShortcutsSection
            prebuiltShortcutsSection
            actionCatalogSection
            accountVisibilitySection
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t update Shortcuts settings", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var defaultAccountSection: some View {
        let visibleAccounts = model.ledger.shortcutVisibleAccounts
        return Section {
            Picker("Default account", selection: defaultAccountBinding) {
                Text("Ask Each Time").tag(nil as UUID?)
                ForEach(visibleAccounts) { account in
                    Label(account.name, systemImage: account.kind.icon)
                        .tag(account.id as UUID?)
                }
            }
            .accessibilityIdentifier("shortcuts.defaultAccount")
        } header: {
            Text("Quick Capture")
        } footer: {
            Text("Choose Ask Each Time to pick an account whenever you run Quick Expense, or pick a default account for one-tap logging.")
        }
        .listRowBackground(Color.financeCard)
    }

    private var openShortcutsSection: some View {
        Section {
            ShortcutsLink()
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityIdentifier("shortcuts.openApp")
        } footer: {
            Text("Open Apple Shortcuts to assign Quick Expense to your iPhone Action Button, Lock Screen, or custom automations.")
        }
        .listRowBackground(Color.financeCard)
    }

    private var prebuiltShortcutsSection: some View {
        Section("Ready-Made Shortcuts") {
            ForEach(Self.prebuiltShortcuts) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.icon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.financeAccent)
                        .frame(width: 36, height: 36)
                        .background(Color.financeAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.headline)
                        Text(item.phrase)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.financeAccent)
                        Text(item.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("shortcuts.prebuilt.\(item.id)")
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private var actionCatalogSection: some View {
        Section {
            ForEach(Self.catalogActions) { action in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: action.icon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.financeAccent)
                            .frame(width: 32, height: 32)
                            .background(Color.financeAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .accessibilityHidden(true)

                        Text(action.title)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Spacer(minLength: 4)

                        Text(action.modeBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                            .fixedSize()
                    }

                    Text(action.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(action.parameters, id: \.self) { param in
                                Text(param)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(Color.financeAccent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.financeAccent.opacity(0.1), in: Capsule())
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("shortcuts.catalog.\(action.id)")
            }
        } header: {
            Text("Action Catalog")
        } footer: {
            Text("Combine these actions in Apple Shortcuts to build custom workflows. Optional parameters are marked with “?”.")
        }
        .listRowBackground(Color.financeCard)
    }

    private var accountVisibilitySection: some View {
        Section {
            ForEach(model.ledger.activeAccounts) { account in
                Toggle(isOn: Binding(
                    get: { account.displayAtShortcut },
                    set: { enabled in
                        do {
                            try model.setAccountDisplayAtShortcut(enabled, id: account.id)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                )) {
                    HStack(spacing: 10) {
                        Image(systemName: account.kind.icon)
                            .foregroundStyle(account.displayAtShortcut ? Color.financeAccent : .secondary)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.name)
                                .font(.body.weight(.medium))
                            Text("\(account.currencyCode) · \(account.kind.title)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("shortcuts.accountToggle.\(account.name)")
            }
        } header: {
            Text("Accounts in Shortcuts")
        } footer: {
            Text("Only active accounts enabled here appear in Siri and Apple Shortcuts prompts. Disabling your default account resets it to Ask Each Time.")
        }
        .listRowBackground(Color.financeCard)
    }
}
