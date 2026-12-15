import Application
import Domain
import SwiftUI

struct SavingsGoalDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.dismiss) private var dismiss

    let goalID: UUID

    @State private var movementMode: SavingsGoalMovementMode?
    @State private var editing = false
    @State private var closing = false
    @State private var confirmingDelete = false
    @State private var undoingMovement: GoalMovement?
    @State private var errorMessage: String?

    private var goal: SavingsGoal? {
        model.ledger.savingsGoals.first(where: { $0.id == goalID })
    }

    var body: some View {
        Group {
            if let goal {
                let movements = model.ledger.goalMovements(for: nil).filter { $0.goalID == goal.id }
                List {
                    heroSection(goal: goal)
                    if goal.isActive {
                        actionsSection(goal: goal)
                    }
                    if !goal.allocations.isEmpty {
                        allocationsSection(goal: goal)
                    }
                    movementsSection(goal: goal, movements: movements)
                }
                .scrollContentBackground(.hidden)
                .background(Color.financePaper)
                .navigationTitle(goal.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if goal.isActive {
                            Button("Edit") { editing = true }
                                .accessibilityIdentifier("goal.detail.edit")
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            confirmingDelete = true
                        }
                        .accessibilityIdentifier("goal.detail.delete")
                    }
                }
                .sheet(item: $movementMode) { mode in
                    SavingsGoalMovementView(goalID: goal.id, initialMode: mode)
                }
                .sheet(isPresented: $editing) {
                    SavingsGoalEditorSheet(goal: goal, defaultCurrency: goal.currencyCode)
                }
                .sheet(isPresented: $closing) {
                    CloseSavingsGoalSheet(goal: goal)
                }
                .alert("Delete savings goal?", isPresented: $confirmingDelete) {
                    Button("Delete", role: .destructive) {
                        do {
                            try model.deleteSavingsGoal(id: goal.id)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .accessibilityIdentifier("goal.detail.deleteConfirm")
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if goal.isActive && goal.savedCents > 0 {
                        Text("This removes “\(goal.name)” and releases its reserved funds back to their accounts. Real account balances remain unchanged.")
                    } else {
                        Text("This permanently removes “\(goal.name)” from your savings goals.")
                    }
                }
                .alert(
                    "Undo this movement?",
                    isPresented: Binding(
                        get: { undoingMovement != nil },
                        set: { if !$0 { undoingMovement = nil } }
                    ),
                    presenting: undoingMovement
                ) { movement in
                    Button("Undo", role: .destructive) {
                        do {
                            try model.deleteGoalMovement(goalID: movement.goalID, eventID: movement.id)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .accessibilityIdentifier("goal.movement.undoConfirm")
                    Button("Cancel", role: .cancel) {}
                } message: { movement in
                    Text(movement.kind == .goalReserve
                        ? "This reverses the top-up from \(movement.accountName) and unlocks the reserved amount."
                        : "This reverses the withdrawal and reserves the amount back into \(movement.goalName).")
                }
                .alert("Couldn’t update goal", isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(errorMessage ?? "")
                }
            } else {
                ContentUnavailableView("Goal not found", systemImage: "target")
            }
        }
        .tint(Color.financeAccent)
    }

    private func heroSection(goal: SavingsGoal) -> some View {
        let color = SavingsGoalPalette.color(for: goal.colorName)
        let saved = MoneyInput.display(goal.savedCents, currency: goal.currencyCode)
        let target = MoneyInput.display(goal.targetCents, currency: goal.currencyCode)
        let pct = Int((goal.progress * 100).rounded(.down))

        return Section {
            VStack(spacing: 14) {
                PotProgressRing(
                    progress: goal.progress,
                    icon: goal.icon,
                    color: color,
                    size: 92,
                    lineWidth: 8,
                    isReached: goal.isGoalReached
                )

                VStack(spacing: 4) {
                    if !goal.isActive {
                        statusBadge(
                            goal.status == .completed ? "Completed" : "Cancelled",
                            color: goal.status == .completed ? color : .secondary
                        )
                    } else if goal.isGoalReached {
                        statusBadge("Goal Reached", color: color)
                    }

                    privacy.amountText(saved)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .accessibilityIdentifier("goal.detail.saved")

                    Text("of \(privacy.amountText(target)) · \(pct)%")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()

                    if goal.excessCents > 0 {
                        let excess = MoneyInput.display(goal.excessCents, currency: goal.currencyCode)
                        Text("+\(privacy.amountText(excess)) over target")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(color)
                    } else if goal.isActive && goal.remainingCents > 0 {
                        let remaining = MoneyInput.display(goal.remainingCents, currency: goal.currencyCode)
                        Text("\(privacy.amountText(remaining)) left to target")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let closedSummary = goal.closedSummary, !goal.isActive {
                        Text(closedSummary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    } else if let targetDate = goal.targetDate {
                        Label("Target \(targetDate.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .listRowBackground(Color.financeCard)
    }

    private func statusBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func actionsSection(goal: SavingsGoal) -> some View {
        Section {
            HStack(spacing: 12) {
                Button {
                    movementMode = .topUp
                } label: {
                    Label("Top up", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .accessibilityIdentifier("goal.detail.topUp")

                Button {
                    movementMode = .withdraw
                } label: {
                    Label("Withdraw", systemImage: "minus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .disabled(goal.savedCents == 0)
                .accessibilityIdentifier("goal.detail.withdraw")
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)

            Button {
                closing = true
            } label: {
                HStack {
                    Image(systemName: goal.isGoalReached ? "checkmark.seal.fill" : "archivebox")
                        .foregroundStyle(goal.isGoalReached ? Color.financeAccent : .secondary)
                    Text(goal.isGoalReached ? "Target met · Close goal" : "Close / Cancel goal")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("goal.detail.close")
            .listRowBackground(Color.financeCard)
        }
    }

    private func allocationsSection(goal: SavingsGoal) -> some View {
        let color = SavingsGoalPalette.color(for: goal.colorName)
        return Section("Funding accounts") {
            ForEach(goal.allocations) { allocation in
                let account = model.ledger.accounts.first(where: { $0.id == allocation.accountID })
                let share = goal.savedCents > 0 ? Double(allocation.reservedCents) / Double(goal.savedCents) : 0
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: account?.kind.icon ?? "building.columns.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(color)
                            .frame(width: 28, height: 28)
                            .background(color.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                        Text(account?.name ?? "Unknown account")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        privacy.amountText(MoneyInput.display(allocation.reservedCents, currency: goal.currencyCode))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    GeometryReader { proxy in
                        Capsule()
                            .fill(color.opacity(0.14))
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(color)
                                    .frame(width: proxy.size.width * min(1, max(0, share)))
                            }
                    }
                    .frame(height: 5)
                }
                .padding(.vertical, 2)
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private func movementsSection(goal: SavingsGoal, movements: [GoalMovement]) -> some View {
        Section("Movements") {
            if let closeEvent = goal.events.last(where: { $0.kind == .closeRelease || $0.kind == .closeConsolidate }) {
                HStack(spacing: 12) {
                    Image(systemName: goal.status == .completed ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(goal.status == .completed ? Color.financeAccent : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(closeEvent.note.isEmpty ? "Goal closed" : closeEvent.note)
                            .font(.subheadline.weight(.medium))
                        Text(closeEvent.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    privacy.amountText(MoneyInput.display(closeEvent.amount, currency: goal.currencyCode))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if movements.isEmpty {
                Text("No movements yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(movements.enumerated()), id: \.element.id) { index, movement in
                    GoalMovementRow(movement: movement)
                        .padding(.vertical, 2)
                        .accessibilityIdentifier("goal.detail.movement.\(index)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if goal.isActive {
                                Button("Undo", systemImage: "arrow.uturn.backward", role: .destructive) {
                                    undoingMovement = movement
                                }
                                .accessibilityIdentifier("goal.movement.undo.\(index)")
                            }
                        }
                        .contextMenu {
                            if goal.isActive {
                                Button("Undo movement", systemImage: "arrow.uturn.backward", role: .destructive) {
                                    undoingMovement = movement
                                }
                            }
                        }
                }
            }
        }
        .listRowBackground(Color.financeCard)
    }
}

extension SavingsGoalMovementMode: Identifiable {
    var id: String { rawValue }
}
