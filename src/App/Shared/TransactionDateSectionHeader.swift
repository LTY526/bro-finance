import Domain
import Foundation
import SwiftUI

/// Groups any dated items into newest-first calendar-day sections.
struct DatedSection<Item>: Identifiable {
    let day: Date
    let items: [Item]
    var id: Date { day }

    static func group(
        _ items: [Item],
        date: (Item) -> Date,
        calendar: Calendar = .current
    ) -> [DatedSection<Item>] {
        var order: [Date] = []
        var buckets: [Date: [Item]] = [:]
        for item in items {
            let day = calendar.startOfDay(for: date(item))
            if buckets[day] == nil {
                order.append(day)
                buckets[day] = []
            }
            buckets[day]?.append(item)
        }
        return order.map { DatedSection(day: $0, items: buckets[$0] ?? []) }
    }
}

/// Date section header styled identically to `AccountsView`'s `groupHeader`
/// (uppercase secondary date label on the left, monospaced subtotal on the right).
struct TransactionDateSectionHeader: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme

    let day: Date
    let subtotalText: String?
    var subtotalTone: Tone = .neutral

    enum Tone {
        case neutral
        case positive
        case negative
    }

    private var subtotalColor: Color {
        switch subtotalTone {
        case .neutral:
            .secondary
        case .positive:
            scheme == .dark ? .mint : Color(red: 0.06, green: 0.61, blue: 0.44)
        case .negative:
            scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
        }
    }

    private var dateLabel: String {
        let sameYear = calendar.isDate(day, equalTo: .now, toGranularity: .year)
        let formatted: String = if sameYear {
            day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        } else {
            day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        }
        if calendar.isDateInToday(day) {
            return "Today · \(formatted)"
        }
        if calendar.isDateInYesterday(day) {
            return "Yesterday · \(formatted)"
        }
        return formatted
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(dateLabel)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer(minLength: 8)
            if let subtotalText {
                privacy.amountText(subtotalText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(subtotalColor)
                    .textCase(nil)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
