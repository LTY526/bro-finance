import Domain
import SwiftUI

struct GoalMovementRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.registryTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 40

    let movement: GoalMovement
    var showDate: Bool = true

    private var accentColor: Color {
        SavingsGoalPalette.color(for: movement.goalColorName)
    }

    private var formattedAmount: String {
        MoneyInput.display(movement.amount, currency: movement.currencyCode)
    }

    private var formattedDate: String {
        movement.date.formatted(.dateTime.month(.abbreviated).day())
    }

    private var actionDescription: String {
        movement.kind == .goalReserve ? "Pot top up" : "Pot withdrawal"
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: theme.metrics.standardSpacing) {
                    HStack(spacing: theme.metrics.standardSpacing) {
                        movementIcon
                        movementLabels
                    }
                    movementAmount
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: theme.metrics.standardSpacing) {
                    movementIcon
                    movementLabels
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(0)
                    movementAmount
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(movement.routeTitle), \(actionDescription), \(formattedDate), \(privacy.accessibilityAmount(formattedAmount))")
    }

    private var movementIcon: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(accentColor)
                .frame(width: diameter, height: diameter)
                .background(accentColor.opacity(0.12), in: Circle())
            Image(systemName: movement.goalIcon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(accentColor, in: Circle())
                .overlay(Circle().stroke(Color.financeCard, lineWidth: 1.5))
                .offset(x: 3, y: 3)
        }
        .accessibilityHidden(true)
    }

    private var movementLabels: some View {
        VStack(alignment: .leading, spacing: theme.metrics.compactSpacing / 2) {
            Text(movement.routeTitle)
                .font(.body.weight(.medium))
                .lineLimit(1)
                .truncationMode(.tail)
            HStack(spacing: 6) {
                Text("Pot")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(accentColor.opacity(0.13), in: Capsule())
                    .fixedSize()
                Text(subtitleDetail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var subtitleDetail: String {
        let note = movement.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = note.isEmpty ? (movement.kind == .goalReserve ? "Top up" : "Withdraw") : note
        return showDate ? "\(formattedDate) · \(detail)" : detail
    }

    private var movementAmount: some View {
        privacy.amountText(formattedAmount)
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }
}
