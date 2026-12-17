import Domain
import SwiftUI

struct AccountPicker: View {
    @Environment(AppModel.self) private var model
    let title: String
    @Binding var selection: UUID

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

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options) { account in
                Label(account.name, systemImage: account.kind.icon).tag(account.id)
            }
        }
        .pickerStyle(.menu)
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
