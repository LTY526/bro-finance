import Application
import Domain
import SwiftUI

struct SavingsGoalsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @State private var adding = false
    @State private var showClosed = false

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        let active = model.ledger.activeSavingsGoals
        let closed = model.ledger.closedSavingsGoals
        let totalReserved = model.ledger.totalReservedInBaseCurrency()

        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(totalReserved: totalReserved, hasActive: !active.isEmpty)

            if active.isEmpty && closed.isEmpty {
                emptyCard
            } else {
                if !active.isEmpty {
                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(active) { goal in
                            NavigationLink {
                                SavingsGoalDetailView(goalID: goal.id)
                            } label: {
                                SavingsGoalPotTile(goal: goal)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("insights.goal.\(goal.name)")
                        }
                    }
                }

                if !closed.isEmpty {
                    closedArchiveSection(closed)
                }
            }
        }
        .sheet(isPresented: $adding) {
            SavingsGoalEditorSheet(goal: nil, defaultCurrency: model.currencyCode)
        }
    }

    private func sectionHeader(totalReserved: Int64, hasActive: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Savings Goals")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                if hasActive && totalReserved > 0 {
                    Text("\(privacy.amountText(model.money(totalReserved))) reserved")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 4)
            Button {
                adding = true
            } label: {
                ViewThatFits(in: .horizontal) {
                    Label("Add goal", systemImage: "plus")
                        .fixedSize()
                    Image(systemName: "plus")
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.financeAccent.opacity(0.1), in: Capsule())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Add savings goal")
            .accessibilityIdentifier("insights.addGoal")
        }
    }

    private var emptyCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "target")
                .font(.title2.weight(.medium))
                .foregroundStyle(Color.financeAccent)
                .frame(width: 46, height: 46)
                .background(Color.financeAccent.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Create a savings pot").font(.headline)
                Text("Reserve funds across your liquid accounts without changing real balances.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .registrySurface()
    }

    private func closedArchiveSection(_ closed: [SavingsGoal]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    showClosed.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Completed & Closed (\(closed.count))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: showClosed ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("insights.closedGoals.toggle")

            if showClosed {
                VStack(spacing: 8) {
                    ForEach(closed) { goal in
                        NavigationLink {
                            SavingsGoalDetailView(goalID: goal.id)
                        } label: {
                            ClosedSavingsGoalRow(goal: goal)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("insights.closedGoal.\(goal.name)")
                    }
                }
            }
        }
    }
}

private struct SavingsGoalPotTile: View {
    @Environment(PrivacyLock.self) private var privacy
    let goal: SavingsGoal

    var body: some View {
        let color = SavingsGoalPalette.color(for: goal.colorName)
        let saved = MoneyInput.display(goal.savedCents, currency: goal.currencyCode)
        let target = MoneyInput.display(goal.targetCents, currency: goal.currencyCode)
        let pct = Int((goal.progress * 100).rounded(.down))

        VStack(spacing: 10) {
            PotProgressRing(
                progress: goal.progress,
                icon: goal.icon,
                color: color,
                size: 62,
                lineWidth: 6,
                isReached: goal.isGoalReached
            )

            VStack(spacing: 3) {
                Text(goal.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                privacy.amountText(saved)
                    .font(.headline.bold().monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text("of \(privacy.amountText(target))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            if goal.isGoalReached {
                Text("Goal Reached")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(color.opacity(0.14), in: Capsule())
                    .fixedSize()
            } else {
                Text("\(pct)%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(color)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .registrySurface()
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(goal.name), \(privacy.accessibilityAmount(saved)) of \(privacy.accessibilityAmount(target)), \(pct) percent\(goal.isGoalReached ? ", Goal Reached" : "")")
    }
}

private struct ClosedSavingsGoalRow: View {
    @Environment(PrivacyLock.self) private var privacy
    let goal: SavingsGoal

    var body: some View {
        let color = SavingsGoalPalette.color(for: goal.colorName)
        let isCompleted = goal.status == .completed
        let pillColor: Color = isCompleted ? color : .secondary
        let statusText = isCompleted ? "Completed" : "Cancelled"
        let amount = MoneyInput.display(goal.finalSavedCents, currency: goal.currencyCode)
        let summary = goal.closedSummary ?? (isCompleted ? "Target met" : "Closed")

        VStack(alignment: .leading, spacing: 6) {
            // Row 1: Title (single line, tail truncation) + non-wrapping Amount
            HStack(spacing: 8) {
                Image(systemName: goal.icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 24, height: 24)
                    .background(color.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text(goal.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(0)
                privacy.amountText(amount)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
            }

            // Row 2: Non-wrapping status pill + release summary (single line, tail truncation)
            HStack(spacing: 8) {
                Text(statusText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(pillColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(pillColor.opacity(0.14), in: Capsule())
                    .fixedSize()
                    .layoutPriority(1)
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .registrySurface()
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(goal.name), \(statusText), \(privacy.accessibilityAmount(amount)), \(summary)")
    }
}
