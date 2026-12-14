import Domain
import Foundation
import SwiftUI

struct PurchaseDetailView: View {
    let purchaseID: UUID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var selectedShare: Share?
    @State private var confirmingDelete = false
    @State private var pendingUndo: Repayment?
    @State private var errorMessage: String?

    var body: some View {
        if let purchase = model.ledger.purchases.first(where: { $0.id == purchaseID }) {
            List {
                Section {
                    switch purchase.kind {
                    case .expense:
                        TransactionRow(
                            title: Text(purchase.category),
                            subtitle: Text(purchase.date, style: .date),
                            amount: Text(model.money(purchase.total)),
                            systemImage: CategoryCatalog.icon(for: purchase.category)
                        )
                        LabeledContent("Paid with", value: model.accountName(purchase.accountID))
                        LabeledContent("Your share", value: model.money(purchase.personalShare))
                        LabeledContent("Owed to you", value: model.money(purchase.outstanding))
                            .foregroundStyle(Color.financeAccent)
                    case .income:
                        TransactionRow(
                            title: Text(purchase.category),
                            subtitle: Text(purchase.date, style: .date),
                            amount: Text("+\(model.money(purchase.total))"),
                            systemImage: CategoryCatalog.icon(for: purchase.category)
                        )
                        .registryTone(.positive)
                        LabeledContent("Received in", value: model.accountName(purchase.accountID))
                        LabeledContent("Category", value: purchase.category)
                    case .transfer:
                        TransactionRow(
                            title: Text("Transfer"),
                            subtitle: Text(purchase.date, style: .date),
                            amount: Text(model.money(purchase.total)),
                            systemImage: "arrow.left.arrow.right"
                        )
                        LabeledContent("From", value: model.accountName(purchase.accountID))
                        LabeledContent("To", value: purchase.destinationAccountID.map(model.accountName) ?? "Unknown")
                    }
                } header: {
                    Text(sectionTitle(for: purchase.kind))
                }
                .listRowBackground(Color.financeCard)

                if purchase.kind == .expense, !purchase.shares.isEmpty {
                    Section("Friends") {
                        ForEach(purchase.shares.enumerated(), id: \.element.id) { index, share in
                            let remaining = purchase.remaining(for: share.id)
                            VStack(alignment: .leading, spacing: 8) {
                                LabeledContent(share.name, value: model.money(share.amount))
                                    .font(.headline)
                                if remaining > 0 {
                                    Button("Record repayment · \(model.money(remaining)) left") {
                                        selectedShare = share
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityHint("Record a payment from \(share.name)")
                                    .accessibilityIdentifier("detail.repay.\(index)")
                                } else {
                                    Label("Paid in full", systemImage: "checkmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(Color.financeAccent)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listRowBackground(Color.financeCard)
                }

                if purchase.kind == .expense, !purchase.repayments.isEmpty {
                    Section {
                        ForEach(purchase.repayments.enumerated(), id: \.element.id) { index, payment in
                            let name = purchase.shares.first { $0.id == payment.shareID }?.name ?? "Friend"
                            let account = model.accountName(payment.accountID)
                            VStack(alignment: .leading, spacing: 8) {
                                TransactionRow(
                                    title: Text(name),
                                    subtitle: Text("\(account) · \(payment.date, style: .date)"),
                                    amount: Text(model.money(payment.amount)),
                                    systemImage: "arrow.down.left"
                                )
                                .registryTone(.positive)
                                Button("Undo repayment", role: .destructive) {
                                    pendingUndo = payment
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("detail.undo.\(index)")
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text("Repayments")
                    } footer: {
                        Text("Undo all repayments listed here before changing the split or deleting this expense. You can still edit the title and category.")
                    }
                    .listRowBackground(Color.financeCard)
                }

                Section {
                    Button("Delete transaction", role: .destructive) { confirmingDelete = true }
                        .disabled(!purchase.repayments.isEmpty)
                        .accessibilityIdentifier("detail.delete")
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle(purchase.title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { editing = true }
                        .accessibilityIdentifier("detail.edit")
                }
            }
            .sheet(isPresented: $editing) {
                ExpenseView(purchase: purchase)
            }
            .sheet(item: $selectedShare) { share in
                RepaymentSheet(purchaseID: purchaseID, shareID: share.id)
            }
            .alert("Delete this transaction?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    do {
                        try model.deletePurchase(id: purchaseID)
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .accessibilityIdentifier("detail.deleteConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(deleteMessage(for: purchase))
            }
            .alert("Undo repayment?", isPresented: Binding(
                get: { pendingUndo != nil },
                set: { if !$0 { pendingUndo = nil } }
            ), presenting: pendingUndo) { payment in
                Button("Undo", role: .destructive) {
                    do {
                        try model.undo(repaymentID: payment.id, for: purchaseID)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .accessibilityIdentifier("detail.undoConfirm")
                Button("Cancel", role: .cancel) {}
            } message: { payment in
                let name = purchase.shares.first { $0.id == payment.shareID }?.name ?? "Friend"
                Text("This removes the \(model.money(payment.amount)) credit to \(model.accountName(payment.accountID)) on \(payment.date, style: .date). \(name) will owe that amount again.")
            }
            .alert("Couldn’t update transaction", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        } else {
            ContentUnavailableView("Transaction unavailable", systemImage: "receipt")
        }
    }

    private func sectionTitle(for kind: Purchase.Kind) -> String {
        switch kind {
        case .expense: "Full charge"
        case .income: "Income"
        case .transfer: "Transfer"
        }
    }

    private func deleteMessage(for purchase: Purchase) -> String {
        switch purchase.kind {
        case .expense:
            "This removes the \(model.money(purchase.total)) charge from \(model.accountName(purchase.accountID)) and any unpaid shares."
        case .income:
            "This removes the \(model.money(purchase.total)) income from \(model.accountName(purchase.accountID))."
        case .transfer:
            "This removes the \(model.money(purchase.total)) transfer from \(model.accountName(purchase.accountID)) to \(purchase.destinationAccountID.map(model.accountName) ?? "Unknown")."
        }
    }
}
