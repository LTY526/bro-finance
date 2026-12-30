import Application
import Domain
import SwiftUI

struct CalendarMonthView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    let month: Date
    let purchases: [Purchase]
    @Binding var selectedDay: Date?

    private var weekdays: [String] {
        (0..<7).map { calendar.shortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + $0) % 7] }
    }

    var body: some View {
        let cycle = model.ledger.monthInterval(containing: month, calendar: calendar)
        let offset = (calendar.component(.weekday, from: cycle.start) - calendar.firstWeekday + 7) % 7
        let count = calendar.dateComponents([.day], from: cycle.start, to: cycle.end).day ?? 0
        let days = Dictionary(grouping: purchases) { calendar.startOfDay(for: $0.date) }
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: 7), spacing: 4) {
                ForEach(weekdays, id: \.self) { weekday in
                    Text(weekday)
                        .font(.caption2.bold()).foregroundStyle(.secondary)
                }
                ForEach(-offset..<0, id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach(0..<count, id: \.self) { index in
                    if let date = calendar.date(byAdding: .day, value: index, to: cycle.start) {
                        let day = calendar.startOfDay(for: date)
                        cell(day, summary: days[day].map { model.ledger.transactionSummary($0, calendar: calendar) })
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.large)
            HStack {
                if let selectedDay {
                    Text(selectedDay, format: .dateTime.weekday().day().month())
                    Spacer()
                    Button("Show all") { self.selectedDay = nil }
                        .buttonStyle(.borderless)
                } else {
                    Text("Daily spending and income in \(model.currencyCode)")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
            .padding(.horizontal, 6)
        }
    }

    private func cell(_ day: Date, summary: MonthSummary?) -> some View {
        let selected = day == selectedDay
        let today = calendar.isDateInToday(day)
        return Button {
            selectedDay = selected ? nil : day
        } label: {
            VStack(spacing: 1) {
                let number = calendar.component(.day, from: day)
                Text(number == 1 && model.ledger.monthStartDay != 1
                     ? day.formatted(.dateTime.day().month(.abbreviated)) : String(number))
                    .font(.subheadline.weight(today || selected ? .bold : .regular))
                    .foregroundStyle(today ? BroColor.accent : .primary)
                if let summary {
                    if summary.spent > 0 { compact(summary.spent, sign: "−", color: BroColor.statusNegative) }
                    if summary.income > 0 { compact(summary.income, sign: "+", color: BroColor.statusPositive) }
                    if summary.income == 0 && summary.spent == 0 {
                        Circle().fill(.secondary).frame(width: 4, height: 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .top)
            .padding(.top, 3)
            .background(BroColor.accent.opacity(selected ? 0.16 : 0), in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
            .overlay { if today { RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous).stroke(BroColor.accent) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, style: .date))
        .accessibilityValue(summary.map { "Spent \(privacy.accessibilityAmount(model.money($0.spent))), income \(privacy.accessibilityAmount(model.money($0.income)))" } ?? "No transactions")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(today ? "calendar.today" : "calendar.day.\(calendar.component(.day, from: day))")
    }

    private func compact(_ cents: Int64, sign: String, color: Color) -> some View {
        let value = Double(cents) / 100
        let text = value >= 1000
            ? value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
            : value.formatted(.number.precision(.fractionLength(0...2)))
        return privacy.amountText(sign + text).font(.caption2.weight(.medium)).foregroundStyle(color)
    }
}
