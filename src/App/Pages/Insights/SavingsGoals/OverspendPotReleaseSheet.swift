import Application
import Domain
import SwiftUI

struct OverspendPotReleaseSheet: View {
    private struct AllocationKey: Hashable {
        let accountID: UUID
        let goalID: UUID
    }

    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.dismiss) private var dismiss

    let shortfalls: [OverspendAccountShortfall]
    let transactionTitle: String
    let confirmButtonTitle: String
    let onConfirm: ([(goalID: UUID, accountID: UUID, amount: Int64)]) throws -> Void

    @State private var inputs: [AllocationKey: String] = [:]
    @State private var errorMessage: String?
    @State private var committed = false

    init(
        shortfalls: [OverspendAccountShortfall],
        transactionTitle: String,
        confirmButtonTitle: String = "Release & Save",
        onConfirm: @escaping ([(goalID: UUID, accountID: UUID, amount: Int64)]) throws -> Void
    ) {
        self.shortfalls = shortfalls
        self.transactionTitle = transactionTitle
        self.confirmButtonTitle = confirmButtonTitle
        self.onConfirm = onConfirm
    }

    private func parsedAmount(for key: AllocationKey) -> Int64? {
        let raw = (inputs[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return 0 }
        return MoneyInput.parse(raw)
    }

    private func selectedTotal(for accountID: UUID) -> Int64 {
        let goals = model.ledger.fundingGoals(for: accountID)
        var sum: Int128 = 0
        for item in goals {
            let key = AllocationKey(accountID: accountID, goalID: item.goal.id)
            if let value = parsedAmount(for: key), value > 0 {
                sum += Int128(value)
            }
        }
        return Int64(clamping: sum)
    }

    private var allValid: Bool {
        guard !shortfalls.isEmpty else { return false }
        for shortfall in shortfalls {
            let goals = model.ledger.fundingGoals(for: shortfall.accountID)
            var accountSum: Int128 = 0
            for item in goals {
                let key = AllocationKey(accountID: shortfall.accountID, goalID: item.goal.id)
                guard let cents = parsedAmount(for: key), cents >= 0, cents <= item.reservedCents else {
                    return false
                }
                accountSum += Int128(cents)
            }
            if accountSum < Int128(shortfall.shortfallCents) {
                return false
            }
        }
        return true
    }

    private var builtReleases: [(goalID: UUID, accountID: UUID, amount: Int64)] {
        var result: [(goalID: UUID, accountID: UUID, amount: Int64)] = []
        for shortfall in shortfalls {
            for item in model.ledger.fundingGoals(for: shortfall.accountID) {
                let key = AllocationKey(accountID: shortfall.accountID, goalID: item.goal.id)
                if let cents = parsedAmount(for: key), cents > 0 {
                    result.append((goalID: item.goal.id, accountID: shortfall.accountID, amount: cents))
                }
            }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            List {
                headerBanner
                ForEach(shortfalls) { shortfall in
                    shortfallSection(for: shortfall)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle("Release Reserved Funds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("overspend.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmButtonTitle, action: confirm)
                        .disabled(committed || !allValid)
                        .accessibilityIdentifier("overspend.confirm")
                }
            }
            .alert("Couldn’t release funds", isPresented: Binding(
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

    private var headerBanner: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not enough unreserved balance")
                        .font(.headline)
                    let label = transactionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text(label.isEmpty
                        ? "This transaction dips into money reserved in your savings goals. Choose which pots to release from before saving."
                        : "Saving “\(label)” dips into money reserved in your savings goals. Choose which pots to release from before saving.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(Color.financeCard)
    }

    private func shortfallSection(for shortfall: OverspendAccountShortfall) -> some View {
        let goals = model.ledger.fundingGoals(for: shortfall.accountID)
        let selected = selectedTotal(for: shortfall.accountID)
        let remaining = max(0, Int64(clamping: Int128(shortfall.shortfallCents) - Int128(selected)))
        let currency = shortfall.currencyCode

        return Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Balance after")
                        .foregroundStyle(.secondary)
                    Spacer()
                    privacy.amountText(MoneyInput.display(shortfall.balanceAfter, currency: currency))
                        .fontWeight(.semibold)
                        .foregroundStyle(shortfall.balanceAfter < 0 ? .red : .primary)
                        .monospacedDigit()
                }
                HStack {
                    Text("Reserved in pots")
                        .foregroundStyle(.secondary)
                    Spacer()
                    privacy.amountText(MoneyInput.display(shortfall.reservedCents, currency: currency))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
                Divider()
                HStack {
                    Text(remaining == 0 ? "Shortfall covered" : "Need to release")
                        .fontWeight(.semibold)
                        .foregroundStyle(remaining == 0 ? Color.financeAccent : .orange)
                    Spacer()
                    if remaining == 0 {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.financeAccent)
                    } else {
                        privacy.amountText(MoneyInput.display(remaining, currency: currency))
                            .fontWeight(.bold)
                            .foregroundStyle(.orange)
                            .monospacedDigit()
                    }
                }
            }
            .font(.subheadline)
            .padding(.vertical, 2)

            ForEach(goals, id: \.goal.id) { item in
                potReleaseRow(
                    goal: item.goal,
                    reservedCents: item.reservedCents,
                    shortfall: shortfall,
                    remainingShortfall: remaining
                )
            }
        } header: {
            HStack {
                Text(shortfall.accountName)
                Spacer()
                Button("Auto-fill") {
                    TrayHaptics.shared.selection()
                    autoFill(shortfall: shortfall, goals: goals)
                }
                .font(.caption.weight(.semibold))
                .textCase(nil)
                .accessibilityIdentifier("overspend.autofill.\(shortfall.accountName)")
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private func potReleaseRow(
        goal: SavingsGoal,
        reservedCents: Int64,
        shortfall: OverspendAccountShortfall,
        remainingShortfall: Int64
    ) -> some View {
        let key = AllocationKey(accountID: shortfall.accountID, goalID: goal.id)
        let current = parsedAmount(for: key)
        let invalid = current == nil || (current ?? 0) > reservedCents
        let accent = SavingsGoalPalette.color(for: goal.colorName)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: goal.icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 32, height: 32)
                    .background(accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("Reserved: \(privacy.mask(MoneyInput.display(reservedCents, currency: shortfall.currencyCode)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                let needed = min(reservedCents, (current ?? 0) + remainingShortfall)
                if needed > 0 && needed != (current ?? 0) {
                    Button(needed == reservedCents ? "All" : "Cover") {
                        TrayHaptics.shared.selection()
                        inputs[key] = MoneyInput.edit(needed)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.financeAccent.opacity(0.12), in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("overspend.pot.fill.\(goal.name)")
                }
            }

            HStack(spacing: 8) {
                Text(shortfall.currencyCode)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextField(MoneyInput.edit(0), text: Binding(
                    get: { inputs[key] ?? "" },
                    set: { inputs[key] = $0 }
                ))
                .keyboardType(.decimalPad)
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(invalid ? .red : .primary)
                .accessibilityLabel("Release from \(goal.name)")
                .accessibilityIdentifier("overspend.pot.amount.\(goal.name)")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.financePaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if invalid {
                Text("Enter an amount up to \(privacy.mask(MoneyInput.display(reservedCents, currency: shortfall.currencyCode))).")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private func autoFill(
        shortfall: OverspendAccountShortfall,
        goals: [(goal: SavingsGoal, reservedCents: Int64)]
    ) {
        var remaining = shortfall.shortfallCents
        for item in goals {
            let key = AllocationKey(accountID: shortfall.accountID, goalID: item.goal.id)
            if remaining <= 0 {
                inputs[key] = ""
            } else {
                let take = min(item.reservedCents, remaining)
                inputs[key] = MoneyInput.edit(take)
                remaining -= take
            }
        }
    }

    private func confirm() {
        guard !committed, allValid else { return }
        do {
            try onConfirm(builtReleases)
            committed = true
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
