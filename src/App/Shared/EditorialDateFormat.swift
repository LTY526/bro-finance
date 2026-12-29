import Foundation

enum EditorialDateFormat {
    static func dayMonth(
        _ date: Date,
        calendar: Calendar = .current,
        locale: Locale = .current,
        timeZone: TimeZone? = nil
    ) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(day: .defaultDigits) \(month: .abbreviated)",
                locale: locale,
                timeZone: timeZone ?? calendar.timeZone,
                calendar: calendar
            )
        )
    }

    static func dayMonthYear(
        _ date: Date,
        calendar: Calendar = .current,
        locale: Locale = .current,
        timeZone: TimeZone? = nil
    ) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(day: .defaultDigits) \(month: .abbreviated) \(year: .padded(4))",
                locale: locale,
                timeZone: timeZone ?? calendar.timeZone,
                calendar: calendar
            )
        )
    }
}
