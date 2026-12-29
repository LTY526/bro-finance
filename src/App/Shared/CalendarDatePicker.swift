import Foundation
import SwiftUI

/// Borderless native-styled calendar date selector with a 6×7 Sunday-first grid
/// and an inline Month/Year quick-jump picker.
struct MoneyManagerCalendarView: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme
    @Environment(\.broTheme) private var theme
    @Environment(StyleDebugStore.self) private var styleDebug

    @Binding var selection: Date
    var minDate: Date? = nil
    var maxDate: Date? = nil
    var showsHeader: Bool = false
    var headerTitle: String = "Date"
    var todayIdentifier: String = "tray.date.today"
    var onSelect: (() -> Void)? = nil
    var onClose: (() -> Void)? = nil

    @State private var displayedMonth: Date
    @State private var showingMonthPicker = false
    @State private var pickerYear: Int

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard !symbols.isEmpty else { return ["S", "M", "T", "W", "T", "F", "S"] }
        let start = max(0, (calendar.firstWeekday - 1) % symbols.count)
        return Array(symbols[start...]) + Array(symbols[..<start])
    }

    private var monthSymbolsForPickerYear: [(index: Int, label: String)] {
        let symbols = calendar.shortStandaloneMonthSymbols
        let count: Int = {
            if let sample = calendar.date(from: DateComponents(year: pickerYear, month: 1, day: 1)),
               let range = calendar.range(of: .month, in: .year, for: sample) {
                return range.count
            }
            return symbols.count
        }()
        return (1...max(1, count)).map { month in
            let label = month - 1 < symbols.count ? symbols[month - 1] : "\(month)"
            return (month, label)
        }
    }

    init(
        selection: Binding<Date>,
        minDate: Date? = nil,
        maxDate: Date? = nil,
        showsHeader: Bool = false,
        headerTitle: String = "Date",
        todayIdentifier: String = "tray.date.today",
        onSelect: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        _selection = selection
        self.minDate = minDate
        self.maxDate = maxDate
        self.showsHeader = showsHeader
        self.headerTitle = headerTitle
        self.todayIdentifier = todayIdentifier
        self.onSelect = onSelect
        self.onClose = onClose
        let initial = selection.wrappedValue
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: initial)
        _displayedMonth = State(initialValue: cal.date(from: comps) ?? initial)
        _pickerYear = State(initialValue: comps.year ?? cal.component(.year, from: .now))
    }

    private var canSelectToday: Bool {
        isSelectable(.now)
    }

    private var canGoPreviousMonth: Bool {
        guard let prev = calendar.date(byAdding: .month, value: -1, to: displayedMonth) else { return false }
        return isMonthAllowed(prev)
    }

    private var canGoNextMonth: Bool {
        guard let next = calendar.date(byAdding: .month, value: 1, to: displayedMonth) else { return false }
        return isMonthAllowed(next)
    }

    var body: some View {
        VStack(spacing: 6) {
            if showingMonthPicker {
                inlineMonthPicker
                    .transition(.opacity)
            } else {
                monthHeader
                weekdayRow
                calendarGrid
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, showsHeader ? 12 : max(6, styleDebug.trayBottomPadding - 8))
        .background(Color.financeCard.ignoresSafeArea(edges: .bottom))
        .onAppear {
            syncDisplayedMonth(to: clampedMonth(for: selection))
        }
        .onChange(of: selection) { _, newDate in
            showingMonthPicker = false
            let target = clampedMonth(for: newDate)
            if !calendar.isDate(target, equalTo: displayedMonth, toGranularity: .month) {
                displayedMonth = target
            }
        }
    }

    // MARK: - Month Header & Grid

    private var monthHeader: some View {
        HStack(spacing: 8) {
            Button {
                TrayHaptics.shared.selection()
                pickerYear = calendar.component(.year, from: displayedMonth)
                withAnimation(.snappy(duration: 0.18)) {
                    showingMonthPicker = true
                }
            } label: {
                HStack(spacing: 6) {
                    Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.financeAccent)
                }
                .padding(.horizontal, 4)
                .frame(minHeight: BroLayoutMetrics.minimumHitSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose month and year, \(monthYearLabel(displayedMonth))")
            .accessibilityIdentifier("calendarPicker.monthYear")

            Spacer()

            HStack(spacing: 8) {
                Button {
                    TrayHaptics.shared.selection()
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(canGoPreviousMonth ? Color.primary : Color.secondary.opacity(0.3))
                        .frame(width: 42, height: 42)
                        .background(Color.financePaper, in: Circle())
                        .overlay(Circle().stroke(BroColor.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!canGoPreviousMonth)
                .accessibilityLabel("Previous month")
                .accessibilityIdentifier("calendarPicker.prevMonth")

                Button {
                    TrayHaptics.shared.selection()
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(canGoNextMonth ? Color.primary : Color.secondary.opacity(0.3))
                        .frame(width: 42, height: 42)
                        .background(Color.financePaper, in: Circle())
                        .overlay(Circle().stroke(BroColor.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!canGoNextMonth)
                .accessibilityLabel("Next month")
                .accessibilityIdentifier("calendarPicker.nextMonth")
            }
        }
        .padding(.horizontal, 2)
        .frame(minHeight: 44)
    }

    private var weekdayRow: some View {
        let symbols = weekdaySymbols
        return HStack(spacing: 0) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary.opacity(0.7))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }

    private struct DayCell {
        let date: Date
        let dayNumber: Int
        let isInDisplayedMonth: Bool
    }

    private var calendarGrid: some View {
        let days = gridDays(for: displayedMonth)
        return VStack(spacing: 2) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { col in
                        let index = row * 7 + col
                        if index < days.count {
                            dayCell(days[index])
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dayCell(_ cell: DayCell) -> some View {
        let selected = calendar.isDate(cell.date, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(cell.date)
        let selectable = isSelectable(cell.date)

        let textColor: Color = {
            if selected { return theme.onAccent }
            if !selectable { return Color.secondary.opacity(0.22) }
            if !cell.isInDisplayedMonth { return Color.secondary.opacity(0.35) }
            if isToday { return Color.financeAccent }
            return .primary
        }()

        return Button {
            guard selectable else { return }
            TrayHaptics.shared.selection()
            selectDate(cell.date)
        } label: {
            ZStack {
                if selected {
                    Circle()
                        .fill(Color.financeAccent)
                        .frame(width: 40, height: 40)
                } else if isToday {
                    Circle()
                        .strokeBorder(Color.financeAccent.opacity(0.55), lineWidth: 1.5)
                        .background(Circle().fill(Color.financeAccent.opacity(0.08)))
                        .frame(width: 40, height: 40)
                }

                Text("\(cell.dayNumber)")
                    .font(.subheadline.weight(selected || isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(textColor)
            }
            .frame(maxWidth: .infinity, minHeight: 40, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!selectable)
        .accessibilityLabel(cell.date.formatted(date: .complete, time: .omitted))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(
            cell.isInDisplayedMonth
                ? "calendarPicker.day.\(cell.dayNumber)"
                : "calendarPicker.overflow.\(cell.dayNumber)"
        )
    }

    // MARK: - Inline Month/Year Picker

    private var inlineMonthPicker: some View {
        let displayedComps = calendar.dateComponents([.year, .month], from: displayedMonth)
        let currentComps = calendar.dateComponents([.year, .month], from: .now)
        let currentMonthDate = calendar.date(from: currentComps)
        let canJumpThisMonth = currentMonthDate.map(isMonthAllowed) ?? false
        let baseYear = currentComps.year ?? pickerYear
        let minYear = minDate.map { calendar.component(.year, from: $0) } ?? (baseYear - 100)
        let maxYear = maxDate.map { calendar.component(.year, from: $0) } ?? (baseYear + 100)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        let months = monthSymbolsForPickerYear

        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    TrayHaptics.shared.selection()
                    withAnimation(.snappy(duration: 0.18)) {
                        showingMonthPicker = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(String(pickerYear))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.financeAccent)
                    }
                    .padding(.horizontal, 6)
                    .frame(minHeight: BroLayoutMetrics.minimumHitSize)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    TrayHaptics.shared.selection()
                    if let thisMonth = currentMonthDate, isMonthAllowed(thisMonth) {
                        displayedMonth = thisMonth
                        pickerYear = currentComps.year ?? pickerYear
                    }
                    withAnimation(.snappy(duration: 0.18)) {
                        showingMonthPicker = false
                    }
                } label: {
                    Text("This month")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(canJumpThisMonth ? Color.financeAccent : Color.secondary.opacity(0.35))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Color.financeAccent.opacity(0.12), in: Capsule())
                        .frame(minHeight: BroLayoutMetrics.minimumHitSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canJumpThisMonth)
                .accessibilityIdentifier("calendarPicker.thisMonth")

                HStack(spacing: 2) {
                    Button {
                        TrayHaptics.shared.selection()
                        pickerYear = max(minYear, pickerYear - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(pickerYear > minYear ? Color.financeAccent : Color.secondary.opacity(0.3))
                            .frame(width: 32, height: 32)
                            .background(Color.financePaper, in: Circle())
                            .frame(minWidth: BroLayoutMetrics.minimumHitSize, minHeight: BroLayoutMetrics.minimumHitSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(pickerYear <= minYear)
                    .accessibilityLabel("Previous year")
                    .accessibilityIdentifier("calendarPicker.prevYear")

                    Button {
                        TrayHaptics.shared.selection()
                        pickerYear = min(maxYear, pickerYear + 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(pickerYear < maxYear ? Color.financeAccent : Color.secondary.opacity(0.3))
                            .frame(width: 32, height: 32)
                            .background(Color.financePaper, in: Circle())
                            .frame(minWidth: BroLayoutMetrics.minimumHitSize, minHeight: BroLayoutMetrics.minimumHitSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(pickerYear >= maxYear)
                    .accessibilityLabel("Next year")
                    .accessibilityIdentifier("calendarPicker.nextYear")
                }
            }
            .padding(.horizontal, 2)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(months, id: \.index) { item in
                    let month = item.index
                    let targetDate = calendar.date(from: DateComponents(year: pickerYear, month: month, day: 1))
                    let allowed = targetDate.map(isMonthAllowed) ?? false
                    let isSelectedMonth = displayedComps.year == pickerYear && displayedComps.month == month
                    Button {
                        TrayHaptics.shared.selection()
                        if let targetDate, allowed {
                            displayedMonth = targetDate
                        }
                        withAnimation(.snappy(duration: 0.18)) {
                            showingMonthPicker = false
                        }
                    } label: {
                        Text(item.label)
                            .font(.subheadline.weight(isSelectedMonth ? .bold : .semibold))
                            .foregroundStyle(
                                !allowed
                                    ? Color.secondary.opacity(0.28)
                                    : (isSelectedMonth ? theme.onAccent : Color.primary)
                            )
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelectedMonth ? Color.financeAccent : Color.financePaper)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!allowed)
                    .accessibilityAddTraits(isSelectedMonth ? .isSelected : [])
                    .accessibilityIdentifier("calendarPicker.month.\(month)")
                }
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Helpers

    private func monthYearLabel(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).year())
    }

    private func syncDisplayedMonth(to date: Date) {
        let comps = calendar.dateComponents([.year, .month], from: date)
        if let monthStart = calendar.date(from: comps) {
            displayedMonth = monthStart
            pickerYear = comps.year ?? pickerYear
        }
    }

    private func clampedMonth(for date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        if let minDate {
            let minDay = calendar.startOfDay(for: minDate)
            if day < minDay { return minDay }
        }
        if let maxDate {
            let maxDay = calendar.startOfDay(for: maxDate)
            if day > maxDay { return maxDay }
        }
        return date
    }

    private func isMonthAllowed(_ monthStart: Date) -> Bool {
        guard let interval = calendar.dateInterval(of: .month, for: monthStart) else { return false }
        let monthStartDay = calendar.startOfDay(for: interval.start)
        let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.start
        let monthEndDay = calendar.startOfDay(for: lastDay)
        if let minDate, monthEndDay < calendar.startOfDay(for: minDate) {
            return false
        }
        if let maxDate, monthStartDay > calendar.startOfDay(for: maxDate) {
            return false
        }
        return true
    }

    private func shiftMonth(by delta: Int) {
        if let shifted = calendar.date(byAdding: .month, value: delta, to: displayedMonth),
           isMonthAllowed(shifted) {
            displayedMonth = shifted
        }
    }

    private func jumpToToday() {
        guard canSelectToday else { return }
        selectDate(.now)
    }

    private func selectDate(_ date: Date) {
        let timeComps = calendar.dateComponents([.hour, .minute, .second], from: selection)
        let dayComps = calendar.dateComponents([.year, .month, .day], from: date)
        var merged = DateComponents()
        merged.year = dayComps.year
        merged.month = dayComps.month
        merged.day = dayComps.day
        merged.hour = timeComps.hour
        merged.minute = timeComps.minute
        merged.second = timeComps.second
        let finalDate = calendar.date(from: merged) ?? date
        selection = finalDate
        if let monthStart = calendar.date(from: DateComponents(year: dayComps.year, month: dayComps.month, day: 1)) {
            displayedMonth = monthStart
        }
        onSelect?()
    }

    private func isSelectable(_ date: Date) -> Bool {
        let day = calendar.startOfDay(for: date)
        if let minDate, day < calendar.startOfDay(for: minDate) {
            return false
        }
        if let maxDate, day > calendar.startOfDay(for: maxDate) {
            return false
        }
        return true
    }

    private func gridDays(for monthAnchor: Date) -> [DayCell] {
        let monthComps = calendar.dateComponents([.year, .month], from: monthAnchor)
        guard let firstOfMonth = calendar.date(from: monthComps) else { return [] }
        let weekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingOffset = (weekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingOffset, to: firstOfMonth) else { return [] }

        return (0..<42).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: gridStart) else { return nil }
            let dayNum = calendar.component(.day, from: date)
            let inMonth = calendar.isDate(date, equalTo: firstOfMonth, toGranularity: .month)
            return DayCell(date: date, dayNumber: dayNum, isInDisplayedMonth: inMonth)
        }
    }
}

/// Drop-in Form row replacement for `DatePicker(..., displayedComponents: .date)`
/// that presents the borderless calendar sheet.
struct CalendarDatePickerRow: View {
    let title: String
    @Binding var selection: Date
    var minDate: Date? = nil
    var maxDate: Date? = nil
    var identifier: String? = nil

    @State private var showingPicker = false

    var body: some View {
        Button {
            TrayHaptics.shared.selection()
            showingPicker = true
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(selection.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.financeAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(OptionalIdentifierModifier(identifier: identifier))
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                MoneyManagerCalendarView(
                    selection: $selection,
                    minDate: minDate,
                    maxDate: maxDate,
                    showsHeader: false,
                    headerTitle: title,
                    onSelect: { showingPicker = false },
                    onClose: { showingPicker = false }
                )
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Today") {
                            TrayHaptics.shared.selection()
                            selection = todayPreservingTime(from: selection)
                            showingPicker = false
                        }
                        .disabled(!isTodaySelectable)
                        .accessibilityIdentifier("tray.date.today")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            TrayHaptics.shared.selection()
                            showingPicker = false
                        }
                        .broConfirmToolbarStyle()
                        .accessibilityIdentifier("calendarPicker.close")
                    }
                }
            }
            .tint(Color.financeAccent)
            .presentationDetents([.height(470)])
            .presentationDragIndicator(.visible)
        }
    }

    private var isTodaySelectable: Bool {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        if let minDate, today < cal.startOfDay(for: minDate) { return false }
        if let maxDate, today > cal.startOfDay(for: maxDate) { return false }
        return true
    }

    private func todayPreservingTime(from existing: Date) -> Date {
        let cal = Calendar.current
        let timeComps = cal.dateComponents([.hour, .minute, .second], from: existing)
        let dayComps = cal.dateComponents([.year, .month, .day], from: .now)
        var merged = DateComponents()
        merged.year = dayComps.year
        merged.month = dayComps.month
        merged.day = dayComps.day
        merged.hour = timeComps.hour
        merged.minute = timeComps.minute
        merged.second = timeComps.second
        return cal.date(from: merged) ?? .now
    }
}

private struct OptionalIdentifierModifier: ViewModifier {
    let identifier: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
