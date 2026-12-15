import Application
import Domain
import SwiftUI

struct CloseSavingsGoalSheet: View {
    private enum CloseOption: String, CaseIterable {
        case respective
        case singleAccount
    }

    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.dismiss) private var dismiss

    let goal: SavingsGoal
    var onClosed: (() -> Void)?

    @State private var option: CloseOption = .respective
    @State private var destinationAccountID: UUID?
    @State private var errorMessage: String?

    private var resolvedStatus: GoalStatus {
        goal.isGoalReached ? .completed : .cancelled
    }

    private var eligibleDestinations: [Account] {
        model.ledger.activeAccounts.filter { $0.currencyCode == goal.currencyCode }
    }

    private var resolvedDestinationID: UUID? {
        if let destinationAccountID, eligibleDestinations.contains(where: { $0.id == destinationAccountID }) {
            return destinationAccountID
        }
        return goal.allocations.first?.accountID ?? eligibleDestinations.first?.id
    }

    private var previewTransfers: [(from: String, amount: Int64)] {
        guard option == .singleAccount, let destID = resolvedDestinationID else { return [] }
        return goal.allocations
            .filter { $0.accountID != destID }
            .map { (from: model.accountName($0.accountID), amount: $0.reservedCents) }
    }

    var body: some View {
        NavigationStack {
            List {
                summarySection
                if !goal.allocations.isEmpty {
                    releaseModeSection
                    if option == .singleAccount {
                        destinationSection
                    } else {
                        respectivePreviewSection
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle(goal.isGoalReached ? "Target Met" : "Close Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("goal.close.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmLabel, action: confirmClose)
                        .disabled(option == .singleAccount && !goal.allocations.isEmpty && resolvedDestinationID == nil)
                        .accessibilityIdentifier("goal.close.confirm")
                }
            }
            .onAppear {
                if destinationAccountID == nil {
                    destinationAccountID = goal.allocations.first?.accountID ?? eligibleDestinations.first?.id
                }
            }
            .alert("Couldn’t close goal", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }

    private var confirmLabel: String {
        goal.isGoalReached ? "Complete" : "Close"
    }

    private var summarySection: some View {
        Section {
            HStack(spacing: 14) {
                PotProgressRing(
                    progress: goal.progress,
                    icon: goal.icon,
                    color: SavingsGoalPalette.color(for: goal.colorName),
                    size: 52,
                    lineWidth: 5,
                    isReached: goal.isGoalReached
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(goal.name)
                        .font(.headline)
                    HStack(spacing: 6) {
                        Text(resolvedStatus == .completed ? "Completed" : "Cancelled")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(resolvedStatus == .completed ? Color.financeAccent : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((resolvedStatus == .completed ? Color.financeAccent : Color.secondary).opacity(0.14), in: Capsule())
                        privacy.amountText(MoneyInput.display(goal.savedCents, currency: goal.currencyCode))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        } footer: {
            if goal.allocations.isEmpty {
                Text("This goal has no reserved funds. Closing moves it to your Completed & Closed archive.")
            } else {
                Text("Choose how to unlock the reserved funds from this goal.")
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private var releaseModeSection: some View {
        Section("Release funds") {
            optionRow(
                option: .respective,
                title: "Release to respective accounts",
                subtitle: "Unlocks each reserved amount back to its source account. No transfers recorded; real balances stay unchanged.",
                id: "goal.close.respective"
            )
            optionRow(
                option: .singleAccount,
                title: "Release all funds to one account",
                subtitle: "Unlocks reserves and records real transfers from other funding accounts into your chosen \(goal.currencyCode) account.",
                id: "goal.close.singleAccount"
            )
        }
        .listRowBackground(Color.financeCard)
    }

    private func optionRow(option value: CloseOption, title: String, subtitle: String, id: String) -> some View {
        let selected = option == value
        return Button {
            TrayHaptics.shared.selection()
            option = value
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.financeAccent : .secondary)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var respectivePreviewSection: some View {
        Section("Funds unlocked") {
            ForEach(goal.allocations) { allocation in
                HStack {
                    Text(model.accountName(allocation.accountID))
                    Spacer()
                    privacy.amountText(MoneyInput.display(allocation.reservedCents, currency: goal.currencyCode))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private var destinationSection: some View {
        Section {
            Picker("Destination account", selection: Binding(
                get: { resolvedDestinationID ?? UUID() },
                set: { destinationAccountID = $0 }
            )) {
                ForEach(eligibleDestinations) { account in
                    Label(account.name, systemImage: account.kind.icon).tag(account.id)
                }
            }
            .accessibilityIdentifier("goal.close.destination")

            if previewTransfers.isEmpty {
                Text("All reserved funds are already in this account. No transfers needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let destID = resolvedDestinationID {
                let destName = model.accountName(destID)
                ForEach(previewTransfers.indices, id: \.self) { index in
                    let item = previewTransfers[index]
                    HStack {
                        Label("\(item.from) → \(destName)", systemImage: "arrow.left.arrow.right")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                        privacy.amountText(MoneyInput.display(item.amount, currency: goal.currencyCode))
                            .font(.footnote.weight(.semibold).monospacedDigit())
                    }
                }
            }
        } header: {
            Text("Consolidation account")
        } footer: {
            Text("Any active \(goal.currencyCode) account can receive the consolidated funds, including credit cards or investments.")
        }
        .listRowBackground(Color.financeCard)
    }

    private func confirmClose() {
        do {
            if goal.allocations.isEmpty || option == .respective {
                try model.closeSavingsGoalToRespectiveAccounts(id: goal.id, status: resolvedStatus)
            } else if let destID = resolvedDestinationID {
                try model.closeSavingsGoalToSingleAccount(id: goal.id, destinationAccountID: destID, status: resolvedStatus)
            }
            dismiss()
            onClosed?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
