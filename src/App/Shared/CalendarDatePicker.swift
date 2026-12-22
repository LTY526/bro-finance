import Foundation
import SwiftUI

/// Money Manager–inspired calendar date selector with a 6×7 Sunday-first grid
/// and an inline Month/Year quick-jump overlay.
struct MoneyManagerCalendarView: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme
    @Environment(\.registryTheme) private var theme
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

    private static let weekdayLabels = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let compactWeekdayLabels = ["S", "M", "T", "W", "T", "F", "S"]
    private static let shortMonthLabels = [
        "Jan", "Feb", "Mar", "Apr",
        "May", "Jun", "Jul", "Aug",
        "Sep", "Oct", "Nov", "Dec"
    ]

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

    private var sundayColor: Color {
        scheme == .dark
            ? Color(red: 1.0, green: 0.45, blue: 0.42)
            : Color(red: 0.88, green: 0.30, blue: 0.28)
    }

    private var saturdayColor: Color {
        scheme == .dark
            ? Color(red: 0.42, green: 0.68, blue: 1.0)
            : Color(red: 0.20, green: 0.48, blue: 0.88)
    }

    private var gridLineColor: Color {
        Color.primary.opacity(scheme == .dark ? 0.1 : 0.08)
    }

    private var canSelectToday: Bool {
        isSelectable(.now)
    }

    var body: some View {
        Group {
            if styleDebug.isNativeTransactionUI {
                nativeCalendarBody
            } else {
                legacyCalendarBody
            }
        }
        .background(Color.financeCard)
        .onAppear {
            let comps = calendar.dateComponents([.year, .month], from: selection)
            if let monthStart = calendar.date(from: comps) {
                displayedMonth = monthStart
                pickerYear = comps.year ?? pickerYear
            }
        }
        .onChange(of: selection) { _, newDate in
            showingMonthPicker = false
            let comps = calendar.dateComponents([.year, .month], from: newDate)
            if let monthStart = calendar.date(from: comps),
               !calendar.isDate(monthStart, equalTo: displayedMonth, toGranularity: .month) {
                displayedMonth = monthStart
            }
        }
    }

    private var legacyCalendarBody: some View {
        ZStack {
            VStack(spacing: 0) {
                if showsHeader {
                    standaloneHeader
                    Divider()
                }
                monthNavigationBar
                weekdayHeaderRow
                Divider().overlay(gridLineColor)
                calendarGrid
            }
            .padding(.bottom, showsHeader ? 8 : max(0, styleDebug.trayBottomPadding - 12))
            .accessibilityHidden(showingMonthPicker)

            if showingMonthPicker {
                monthYearOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }

    // MARK: - Native Apple Calendar Style

    private var nativeCalendarBody: some View {
        VStack(spacing: 4) {
            if showsHeader {
                standaloneHeader
                Divider().opacity(0.5)
            }
            if showingMonthPicker {
                nativeInlineMonthPicker
                    .transition(.opacity)
            } else {
                nativeMonthHeader
                nativeWeekdayRow
                nativeCalendarGrid
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, showsHeader ? 0 : 4)
        .padding(.bottom, showsHeader ? 10 : max(6, styleDebug.trayBottomPadding - 8))
    }

    private var nativeMonthHeader: some View {
        HStack(spacing: 8) {
            Button {
                TrayHaptics.shared.selection()
                pickerYear = calendar.component(.year, from: displayedMonth)
                withAnimation(.snappy(duration: 0.18)) {
                    showingMonthPicker = true
                }
            } label: {
                HStack(spacing: 5) {
                    Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.financeAccent)
                }
                .padding(.horizontal, 6)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose month and year, \(monthYearLabel(displayedMonth))")
            .accessibilityIdentifier("calendarPicker.monthYear")

            Spacer()

            HStack(spacing: 6) {
                Button {
                    TrayHaptics.shared.selection()
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(canGoPreviousMonth ? Color.financeAccent : Color.secondary.opacity(0.3))
                        .frame(width: 30, height: 30)
                        .background(Color.financePaper, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canGoPreviousMonth)
                .accessibilityLabel("Previous month")
                .accessibilityIdentifier("calendarPicker.prevMonth")

                Button {
                    TrayHaptics.shared.selection()
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(canGoNextMonth ? Color.financeAccent : Color.secondary.opacity(0.3))
                        .frame(width: 30, height: 30)
                        .background(Color.financePaper, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canGoNextMonth)
                .accessibilityLabel("Next month")
                .accessibilityIdentifier("calendarPicker.nextMonth")
            }
        }
        .padding(.horizontal, 2)
        .frame(height: 34)
    }

    private var nativeWeekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                Text(Self.compactWeekdayLabels[index])
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary.opacity(0.7))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 20)
    }

    private var nativeCalendarGrid: some View {
        let days = gridDays(for: displayedMonth)
        return VStack(spacing: 2) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { col in
                        let index = row * 7 + col
                        if index < days.count {
                            nativeDayCell(days[index])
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

    private func nativeDayCell(_ cell: DayCell) -> some View {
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
                        .frame(width: 32, height: 32)
                } else if isToday {
                    Circle()
                        .strokeBorder(Color.financeAccent.opacity(0.55), lineWidth: 1.5)
                        .background(Circle().fill(Color.financeAccent.opacity(0.08)))
                        .frame(width: 32, height: 32)
                }

                Text("\(cell.dayNumber)")
                    .font(.subheadline.weight(selected || isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(textColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var nativeInlineMonthPicker: some View {
        let displayedComps = calendar.dateComponents([.year, .month], from: displayedMonth)
        let currentComps = calendar.dateComponents([.year, .month], from: .now)
        let currentMonthDate = calendar.date(from: currentComps)
        let canJumpThisMonth = currentMonthDate.map(isMonthAllowed) ?? false
        let minYear = max(1900, minDate.map { calendar.component(.year, from: $0) } ?? 1900)
        let maxYear = min(2100, maxDate.map { calendar.component(.year, from: $0) } ?? 2100)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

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
                    .frame(height: 32)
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
                }
                .buttonStyle(.plain)
                .disabled(!canJumpThisMonth)
                .accessibilityIdentifier("calendarPicker.thisMonth")

                HStack(spacing: 6) {
                    Button {
                        TrayHaptics.shared.selection()
                        pickerYear = max(minYear, pickerYear - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(pickerYear > minYear ? Color.financeAccent : Color.secondary.opacity(0.3))
                            .frame(width: 30, height: 30)
                            .background(Color.financePaper, in: Circle())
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
                            .frame(width: 30, height: 30)
                            .background(Color.financePaper, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(pickerYear >= maxYear)
                    .accessibilityLabel("Next year")
                    .accessibilityIdentifier("calendarPicker.nextYear")
                }
            }
            .padding(.horizontal, 2)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(1...12, id: \.self) { month in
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
                        Text(Self.shortMonthLabels[month - 1])
                            .font(.subheadline.weight(isSelectedMonth ? .bold : .semibold))
                            .foregroundStyle(
                                !allowed
                                    ? Color.secondary.opacity(0.28)
                                    : (isSelectedMonth ? theme.onAccent : Color.primary)
                            )
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelectedMonth ? Color.financeAccent : Color.financePaper)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!allowed)
                    .accessibilityIdentifier("calendarPicker.month.\(month)")
                }
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Standalone Sheet Header

    private var standaloneHeader: some View {
        HStack(spacing: 8) {
            Text(headerTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            Button {
                TrayHaptics.shared.selection()
                jumpToToday()
            } label: {
                Text("Today")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(canSelectToday ? Color.financeAccent : Color.secondary.opacity(0.4))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSelectToday)
            .accessibilityIdentifier(todayIdentifier)

            if let onClose {
                Button {
                    TrayHaptics.shared.selection()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close date picker")
                .accessibilityIdentifier("calendarPicker.close")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Color.financePaper.opacity(scheme == .dark ? 0.55 : 0.7))
    }

    // MARK: - Month Navigation Bar

    private var canGoPreviousMonth: Bool {
        guard let prev = calendar.date(byAdding: .month, value: -1, to: displayedMonth) else { return false }
        return isMonthAllowed(prev)
    }

    private var canGoNextMonth: Bool {
        guard let next = calendar.date(byAdding: .month, value: 1, to: displayedMonth) else { return false }
        return isMonthAllowed(next)
    }

    private var monthNavigationBar: some View {
        HStack(spacing: 0) {
            Button {
                TrayHaptics.shared.selection()
                shiftMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(canGoPreviousMonth ? Color.primary : Color.secondary.opacity(0.3))
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canGoPreviousMonth)
            .accessibilityLabel("Previous month")
            .accessibilityIdentifier("calendarPicker.prevMonth")

            Spacer()

            Button {
                TrayHaptics.shared.selection()
                pickerYear = calendar.component(.year, from: displayedMonth)
                withAnimation(.snappy(duration: 0.18)) {
                    showingMonthPicker = true
                }
            } label: {
                HStack(spacing: 5) {
                    Text(monthYearLabel(displayedMonth))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose month and year, \(monthYearLabel(displayedMonth))")
            .accessibilityIdentifier("calendarPicker.monthYear")

            Spacer()

            Button {
                TrayHaptics.shared.selection()
                shiftMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(canGoNextMonth ? Color.primary : Color.secondary.opacity(0.3))
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canGoNextMonth)
            .accessibilityLabel("Next month")
            .accessibilityIdentifier("calendarPicker.nextMonth")
        }
        .padding(.horizontal, 6)
        .frame(height: 36)
    }

    // MARK: - Weekday Header Row

    private var weekdayHeaderRow: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                Text(Self.weekdayLabels[index])
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(weekdayHeaderColor(column: index))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 24)
    }

    private func weekdayHeaderColor(column: Int) -> Color {
        switch column {
        case 0: sundayColor
        case 6: saturdayColor
        default: .secondary
        }
    }

    // MARK: - 6×7 Calendar Grid

    private var calendarGrid: some View {
        let days = gridDays(for: displayedMonth)
        return VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { col in
                        let index = row * 7 + col
                        if index < days.count {
                            dayCell(days[index], column: col)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        if col < 6 {
                            Rectangle()
                                .fill(gridLineColor)
                                .frame(width: 0.5)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                if row < 5 {
                    Rectangle()
                        .fill(gridLineColor)
                        .frame(height: 0.5)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct DayCell {
        let date: Date
        let dayNumber: Int
        let isInDisplayedMonth: Bool
    }

    private func dayCell(_ cell: DayCell, column: Int) -> some View {
        let selected = calendar.isDate(cell.date, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(cell.date)
        let selectable = isSelectable(cell.date)

        let textColor: Color = {
            if selected {
                return theme.onAccent
            }
            if !selectable {
                return Color.secondary.opacity(0.22)
            }
            if !cell.isInDisplayedMonth {
                return Color.secondary.opacity(0.45)
            }
            switch column {
            case 0: return sundayColor
            case 6: return saturdayColor
            default: return .primary
            }
        }()

        return Button {
            guard selectable else { return }
            TrayHaptics.shared.selection()
            selectDate(cell.date)
        } label: {
            ZStack {
                if selected {
                    Rectangle()
                        .fill(Color.financeAccent)
                } else if isToday {
                    Rectangle()
                        .fill(Color.financeAccent.opacity(0.12))
                } else {
                    Color.clear
                }

                Text("\(cell.dayNumber)")
                    .font(.subheadline.weight(selected || isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(textColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if isToday && !selected {
                    Circle()
                        .fill(Color.financeAccent)
                        .frame(width: 4, height: 4)
                        .padding(.bottom, 3)
                }
            }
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

    // MARK: - Month/Year Quick-Jump Overlay

    private var monthYearOverlay: some View {
        let displayedComps = calendar.dateComponents([.year, .month], from: displayedMonth)
        let currentComps = calendar.dateComponents([.year, .month], from: .now)
        let currentMonthDate = calendar.date(from: currentComps)
        let canJumpThisMonth = currentMonthDate.map(isMonthAllowed) ?? false
        let minYear = max(1900, minDate.map { calendar.component(.year, from: $0) } ?? 1900)
        let maxYear = min(2100, maxDate.map { calendar.component(.year, from: $0) } ?? 2100)
        return ZStack {
            Color.black.opacity(scheme == .dark ? 0.55 : 0.32)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.18)) {
                        showingMonthPicker = false
                    }
                }

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("Date")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.onAccent)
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
                            .foregroundStyle(canJumpThisMonth ? theme.onAccent : theme.onAccent.opacity(0.4))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canJumpThisMonth)
                    .accessibilityIdentifier("calendarPicker.thisMonth")

                    Button {
                        TrayHaptics.shared.selection()
                        withAnimation(.snappy(duration: 0.18)) {
                            showingMonthPicker = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.onAccent)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close month picker")
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(Color.financeAccent)

                HStack {
                    Button {
                        TrayHaptics.shared.selection()
                        pickerYear = max(minYear, pickerYear - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(pickerYear > minYear ? Color.primary : Color.secondary.opacity(0.3))
                            .frame(width: 40, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(pickerYear <= minYear)
                    .accessibilityLabel("Previous year")
                    .accessibilityIdentifier("calendarPicker.prevYear")

                    Spacer()

                    Text(String(pickerYear))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.primary)

                    Spacer()

                    Button {
                        TrayHaptics.shared.selection()
                        pickerYear = min(maxYear, pickerYear + 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(pickerYear < maxYear ? Color.primary : Color.secondary.opacity(0.3))
                            .frame(width: 40, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(pickerYear >= maxYear)
                    .accessibilityLabel("Next year")
                    .accessibilityIdentifier("calendarPicker.nextYear")
                }
                .padding(.horizontal, 6)
                .frame(height: 36)
                .background(Color.financePaper.opacity(scheme == .dark ? 0.45 : 0.7))

                Divider()

                let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(1...12, id: \.self) { month in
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
                            Text(Self.shortMonthLabels[month - 1])
                                .font(.subheadline.weight(isSelectedMonth ? .bold : .medium))
                                .foregroundStyle(
                                    !allowed
                                        ? Color.secondary.opacity(0.28)
                                        : (isSelectedMonth ? Color.financeAccent : Color.primary)
                                )
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelectedMonth ? Color.financeAccent.opacity(0.14) : Color.clear)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!allowed)
                        .accessibilityIdentifier("calendarPicker.month.\(month)")
                    }
                }
                .padding(10)
            }
            .background(Color.financeCard)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Helpers

    private func monthYearLabel(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).year())
    }

    private func isMonthAllowed(_ monthStart: Date) -> Bool {
        let year = calendar.component(.year, from: monthStart)
        guard (1900...2100).contains(year) else { return false }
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
        // Sunday = 1 ... Saturday = 7 in Gregorian calendar
        let weekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingOffset = (weekday - 1 + 7) % 7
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
/// that presents the Money Manager–inspired calendar sheet.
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
            MoneyManagerCalendarView(
                selection: $selection,
                minDate: minDate,
                maxDate: maxDate,
                showsHeader: true,
                headerTitle: title,
                onSelect: { showingPicker = false },
                onClose: { showingPicker = false }
            )
            .presentationDetents([.height(410)])
            .presentationDragIndicator(.hidden)
        }
    }
}

private struct OptionalIdentifierModifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
