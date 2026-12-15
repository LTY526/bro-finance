import Application
import SwiftUI

struct SpendingCard: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    let summary: MonthSummary
    @Binding var selectedMonth: Date?
    let month: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 2) {
                Text(model.ledger.monthLabel(containing: month, calendar: calendar))
                    .font(.headline)
                    .minimumScaleFactor(0.75)
                    .lineLimit(2)
                    .accessibilityIdentifier("home.month")
                Spacer(minLength: 4)
                monthButton(-1)
                monthButton(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Your spending")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
                privacy.amountText(model.money(summary.spent))
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .fontWidth(.expanded)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(spendingColor)
                    .accessibilityIdentifier("home.spent")
                    .contentTransition(.numericText())
            }
            Divider().overlay(.white.opacity(0.16))
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                metric(
                    "Your income",
                    value: model.money(summary.income),
                    color: incomeColor,
                    identifier: "home.income"
                )
                metric(
                    "Balance",
                    value: balanceText,
                    color: summary.balance > 0 ? Color.financeHeroHighlight : .white,
                    identifier: "home.balance"
                )
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background {
            ZStack(alignment: .trailing) {
                Color.financeHeroSurface
                Image(systemName: "chart.pie.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.042))
                    .frame(width: 196)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 64)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: styleDebug.cardCornerRadius, style: .continuous))
        }
    }

    private var spendingColor: Color {
        summary.spent > 0 ? Color(red: 1.0, green: 0.45, blue: 0.42) : .white
    }

    private var incomeColor: Color {
        summary.income > 0 ? Color.financeHeroHighlight : .white
    }

    private var balanceText: String {
        summary.balance > 0 ? "+\(model.money(summary.balance))" : model.money(summary.balance)
    }

    private func metric(_ title: LocalizedStringKey, value: String, color: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.75))
            privacy.amountText(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .foregroundStyle(color)
                .accessibilityIdentifier(identifier)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func monthButton(_ delta: Int) -> some View {
        Button {
            let next = model.ledger.shiftedMonth(from: month, by: delta, calendar: calendar)
            let current = model.ledger.monthInterval(containing: .now, calendar: calendar)
            selectedMonth = next == current.start ? nil : next
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.caption.weight(.bold))
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.1), in: Circle().inset(by: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta < 0 ? "Previous month" : "Next month")
        .accessibilityIdentifier(delta < 0 ? "home.previous" : "home.next")
    }
}
