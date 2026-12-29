import Domain
import SwiftUI

/// Unified tile-based Account picker matching the Add Transaction & Repayment
/// 3-column `74pt` tile grid (`D11` Decision 5).
struct AccountPicker: View {
    @Environment(AppModel.self) private var model
    let title: String
    @Binding var selection: UUID

    @State private var showingSheet = false

    private var options: [Account] {
        let active = model.ledger.activeAccounts
        if active.contains(where: { $0.id == selection }) {
            return active
        }
        if let current = model.ledger.accounts.first(where: { $0.id == selection }) {
            return [current] + active
        }
        return active
    }

    private var selectedAccount: Account? {
        options.first(where: { $0.id == selection })
    }

    var body: some View {
        Button {
            TrayHaptics.shared.selection()
            showingSheet = true
        } label: {
            HStack(spacing: BroSpacing.sm) {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer(minLength: BroSpacing.sm)
                if let selectedAccount {
                    BroIconBadge(
                        systemName: selectedAccount.kind.icon,
                        active: false,
                        size: 26,
                        iconFont: .caption2.weight(.semibold),
                        idleBackground: BroColor.paper
                    )
                    Text(selectedAccount.name)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("Select account")
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingSheet) {
            NavigationStack {
                ScrollView {
                    let columns = Array(repeating: GridItem(.flexible(), spacing: BroSpacing.sm), count: 3)
                    LazyVGrid(columns: columns, spacing: BroSpacing.sm) {
                        ForEach(options) { account in
                            let selected = account.id == selection
                            let tileShape = RoundedRectangle(cornerRadius: BroRadius.tile, style: .continuous)
                            Button {
                                TrayHaptics.shared.selection()
                                selection = account.id
                                showingSheet = false
                            } label: {
                                VStack(spacing: 6) {
                                    BroIconBadge(
                                        systemName: account.kind.icon,
                                        active: selected,
                                        size: 32,
                                        idleBackground: BroColor.card
                                    )
                                    Text(account.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    Text(model.ledger.currency(for: account))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 74)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 8)
                                .background(
                                    tileShape.fill(selected ? Color.financeAccent.opacity(0.12) : Color.financePaper)
                                )
                                .overlay(
                                    tileShape.stroke(
                                        selected ? Color.financeAccent : BroColor.border,
                                        lineWidth: selected ? 1.5 : 1
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("accountPicker.option.\(account.name)")
                        }
                    }
                    .padding(BroLayoutMetrics.screenHorizontalPadding)
                }
                .background(Color.financeCard)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingSheet = false }
                            .broConfirmToolbarStyle()
                    }
                }
            }
            .tint(Color.financeAccent)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

extension AccountKind {
    var icon: String {
        switch self {
        case .bank: "building.columns.fill"
        case .wallet: "wallet.bifold.fill"
        case .cash: "banknote.fill"
        case .savings: "building.columns.circle.fill"
        case .investment: "chart.line.uptrend.xyaxis"
        case .creditCard: "creditcard.fill"
        case .loan: "doc.text.fill"
        }
    }

    var title: String {
        switch self {
        case .bank: "Bank"
        case .wallet: "Wallet"
        case .cash: "Cash"
        case .savings: "Savings"
        case .investment: "Investment"
        case .creditCard: "Credit card"
        case .loan: "Loan"
        }
    }

    var pluralTitle: String {
        switch self {
        case .bank: "Banks"
        case .wallet: "Wallets"
        case .cash: "Cash"
        case .savings: "Savings"
        case .investment: "Investments"
        case .creditCard: "Credit Cards"
        case .loan: "Loans"
        }
    }
}
