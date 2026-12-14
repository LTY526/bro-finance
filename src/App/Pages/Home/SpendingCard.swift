import Application
import SwiftUI

struct SpendingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    let summary: MonthSummary
    @Binding var selectedMonth: Date?
    let month: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 0) {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                    .accessibilityIdentifier("home.month")
                Spacer(minLength: 4)
                monthButton(-1)
                monthButton(1)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Your spending")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
                Text(model.money(summary.spent))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .fontWidth(.expanded)
                    .monospacedDigit()
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)
                    .foregroundStyle(Color("Lime"))
                    .accessibilityIdentifier("home.spent")
                    .contentTransition(.numericText())
                if summary.income > 0 {
                    Text("Income · +\(model.money(summary.income))")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.top, 2)
                        .accessibilityIdentifier("home.income")
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 22)
        .background {
            ZStack(alignment: .trailing) {
                Color("Evergreen")
                Image(systemName: "chart.pie.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.042))
                    .frame(width: 228)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 70)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }

    private func monthButton(_ delta: Int) -> some View {
        Button {
            let start = calendar.dateInterval(of: .month, for: month)?.start ?? month
            guard let next = calendar.date(byAdding: .month, value: delta, to: start) else { return }
            selectedMonth = calendar.isDate(next, equalTo: .now, toGranularity: .month) ? nil : next
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.weight(.bold))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.1), in: Circle().inset(by: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta < 0 ? "Previous month" : "Next month")
        .accessibilityIdentifier(delta < 0 ? "home.previous" : "home.next")
    }
}
