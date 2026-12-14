import Domain
import Foundation
import SwiftUI

struct PurchaseDetailView: View {
    let purchaseID: UUID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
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
                            let repaid = purchase.repaid(for: share.id)
                            let remaining = purchase.remaining(for: share.id)
                            let overpaid = purchase.overpaid(for: share.id)
                            friendRow(share: share, index: index, repaid: repaid, remaining: remaining, overpaid: overpaid)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    if remaining > 0 {
                                        Button("Settle", systemImage: "checkmark.circle") {
                                            do {
                                                try model.setSettled(true, shareID: share.id, for: purchaseID)
                                            } catch {
                                                errorMessage = error.localizedDescription
                                            }
                                        }
                                        .tint(Color.financeAccent)
                                        .accessibilityIdentifier("detail.settle.\(index)")
                                    } else if share.isSettled && repaid < share.amount {
                                        Button("Reopen", systemImage: "arrow.uturn.backward") {
                                            do {
                                                try model.setSettled(false, shareID: share.id, for: purchaseID)
                                            } catch {
                                                errorMessage = error.localizedDescription
                                            }
                                        }
                                        .tint(.orange)
                                        .accessibilityIdentifier("detail.reopen.\(index)")
                                    }
                                }
                        }
                    }
                    .listRowBackground(Color.financeCard)
                }

                if purchase.kind == .expense, !purchase.repayments.isEmpty {
                    Section {
                        ForEach(purchase.repayments.enumerated(), id: \.element.id) { index, payment in
                            let name = purchase.shares.first { $0.id == payment.shareID }?.name ?? "Friend"
                            let account = model.accountName(payment.accountID)
                            repaymentRow(payment: payment, name: name, account: account, index: index)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button("Undo", systemImage: "arrow.uturn.backward", role: .destructive) {
                                        pendingUndo = payment
                                    }
                                }
                        }
                    } header: {
                        Text("Repayments")
                    } footer: {
                        Text("Undo a friend’s repayments before removing them from the split, or undo all repayments before deleting this expense.")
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

    @ViewBuilder
    private func friendRow(share: Share, index: Int, repaid: Int64, remaining: Int64, overpaid: Int64) -> some View {
        let isPaid = remaining == 0
        let left = HStack(spacing: 8) {
            Text(share.name)
                .font(.body.weight(.semibold))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            friendStatusPill(share: share, repaid: repaid, remaining: remaining, overpaid: overpaid)
        }
        let right = HStack(spacing: 10) {
            Text(model.money(share.amount))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(isPaid ? Color.secondary : Color.primary)
                .fixedSize()
            if remaining > 0 {
                Button {
                    selectedShare = share
                } label: {
                    Text("Repay")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.financeAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.financeAccent.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .contentShape(Capsule())
                .fixedSize()
                .accessibilityIdentifier("detail.repay.\(index)")
                .accessibilityHint("Record a payment from \(share.name)")
            }
        }

        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    left
                    right
                }
            } else {
                HStack(alignment: .center, spacing: 8) {
                    left
                    Spacer(minLength: 8)
                    right
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func friendStatusPill(share: Share, repaid: Int64, remaining: Int64, overpaid: Int64) -> some View {
        if overpaid > 0 {
            HStack(spacing: 3) {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text("Paid +\(model.money(overpaid))")
                    .font(.caption.weight(.semibold))
                    .accessibilityLabel("Paid in full, \(model.money(overpaid)) extra")
            }
            .foregroundStyle(Color.financeAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.financeAccent.opacity(0.14), in: Capsule())
            .fixedSize()
        } else if remaining == 0 && share.isSettled && repaid < share.amount {
            HStack(spacing: 3) {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text("Settled")
                    .font(.caption.weight(.semibold))
                    .accessibilityLabel("Settled")
            }
            .foregroundStyle(Color.teal)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.teal.opacity(0.14), in: Capsule())
            .fixedSize()
        } else if remaining == 0 {
            HStack(spacing: 3) {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text("Paid")
                    .font(.caption.weight(.semibold))
                    .accessibilityLabel("Paid in full")
            }
            .foregroundStyle(Color.financeAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.financeAccent.opacity(0.14), in: Capsule())
            .fixedSize()
        } else {
            let isPartial = remaining < share.amount
            Text(isPartial ? "\(model.money(remaining)) left" : "Unpaid")
                .font(.caption.weight(.medium))
                .foregroundStyle(isPartial ? Color.orange : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    isPartial ? Color.orange.opacity(0.14) : Color.primary.opacity(0.08),
                    in: Capsule()
                )
                .fixedSize()
        }
    }

    @ViewBuilder
    private func repaymentRow(payment: Repayment, name: String, account: String, index: Int) -> some View {
        let icon = Image(systemName: "arrow.down.left")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.financeAccent)
            .frame(width: 36, height: 36)
            .background(Color.financeAccent.opacity(0.12), in: Circle())
            .accessibilityHidden(true)

        let details = VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.body.weight(.semibold))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            Text("\(account) · \(payment.date.formatted(.dateTime.day().month(.abbreviated)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        let trailing = HStack(spacing: 10) {
            Text("+\(model.money(payment.amount))")
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.financeAccent)
                .fixedSize()
            Button(role: .destructive) {
                pendingUndo = payment
            } label: {
                Text("Undo")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .contentShape(Capsule())
            .fixedSize()
            .accessibilityIdentifier("detail.undo.\(index)")
            .accessibilityLabel("Undo repayment")
        }

        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        icon
                        details
                    }
                    trailing
                }
            } else {
                HStack(spacing: 12) {
                    icon
                    details
                    trailing
                }
            }
        }
        .padding(.vertical, 4)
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
