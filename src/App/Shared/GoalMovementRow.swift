import Domain
import SwiftUI

struct GoalMovementRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.broTheme) private var theme
    @Environment(\.broListDensity) private var density
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var roomyDiameter: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var compactDiameter: CGFloat = 36

    let movement: GoalMovement
    var showDate: Bool = true

    private var diameter: CGFloat {
        density == .roomy ? roomyDiameter : compactDiameter
    }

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
                VStack(alignment: .leading, spacing: density.iconToTextGap) {
                    HStack(alignment: .top, spacing: density.iconToTextGap) {
                        movementIcon
                        movementLabels
                    }
                    movementAmount
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: density.iconToTextGap) {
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
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    BroStatusPill("Pot", tint: accentColor)
                    Text(subtitleDetail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 6) {
                    BroStatusPill("Pot", tint: accentColor)
                    Text(subtitleDetail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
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
