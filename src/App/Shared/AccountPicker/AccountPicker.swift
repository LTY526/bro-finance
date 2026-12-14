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
        case .creditCard: "creditcard.fill"
        }
    }

    var title: String {
        switch self {
        case .bank: "Bank"
        case .wallet: "Wallet"
        case .cash: "Cash"
        case .creditCard: "Credit card"
        }
    }
}
