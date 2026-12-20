import Application
import Domain
import SwiftUI

struct SchedulesView: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar
    @Environment(\.scheduleToday) private var today
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editor: RecurringSchedule?
    @State private var deleting: RecurringSchedule?
    @State private var errorMessage: String?

    var body: some View {
        let ledger = model.ledger
        let queue = ledger.dueQueue(asOf: today, upcomingWindowDays: .max, calendar: calendar)
        let active = queue.dueNow + queue.upcoming
        let inactive = ledger.schedules.filter { !$0.isActive || $0.isFinished(calendar: calendar) }
        List {
            AccountHeroCard(
                title: "Monthly committed spend",
                value: model.money(ledger.monthlyCommittedSpend(calendar: calendar)),
                isNegative: false, badge: model.currencyCode, systemImage: "calendar.badge.clock"
            ) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    metric("Active schedules", count: active.count)
                    metric("Active installments", count: active.count { $0.schedule.scheduleType == .installment })
                }
            }
            .accessibilityIdentifier("schedules.summary")
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if ledger.schedules.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No schedules yet")
                    } icon: {
                        Image(systemName: "calendar.badge.plus").foregroundStyle(Color.financeAccent)
                    }
                } description: {
                    Text("Use + to plan a bill, paycheck or installment. Review it on Home when it’s due.")
                }
                .listRowBackground(Color.clear)
            }

            if !queue.dueNow.isEmpty {
                Section("Due now") {
                    ForEach(queue.dueNow.enumerated(), id: \.element.id) { index, item in
                        row(item.schedule, due: item, index: index)
                    }
                }
                .listRowBackground(Color.financeCard)
            }
            if !queue.upcoming.isEmpty {
                Section("Upcoming & Active") {
                    ForEach(queue.upcoming) { item in row(item.schedule) }
                }
                .listRowBackground(Color.financeCard)
            }
            if !inactive.isEmpty {
                Section("Completed / Paused") {
                    ForEach(inactive) { schedule in row(schedule) }
                }
                .listRowBackground(Color.financeCard)
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 88, for: .scrollContent)
        .background(Color.financePaper)
        .overlay(alignment: .bottomTrailing) {
            FloatingAddButton(label: "Add schedule", identifier: "schedules.add") {
                guard let account = ledger.activeAccounts.first else { return }
                editor = RecurringSchedule(
                    title: "", category: CategoryCatalog.groups(for: .expense, in: ledger).first?.name ?? "Food",
                    accountID: account.id, amount: 0, anchorDay: calendar.component(.day, from: today), nextDueDate: today
                )
            }
            .padding(.trailing, 20)
            .padding(.bottom, 16)
        }
        .tint(Color.financeAccent)
        .navigationTitle("Recurring & Installments")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { schedule in
            ScheduleEditorSheet(schedule: schedule, editing: ledger.schedules.contains { $0.id == schedule.id })
        }
        .alert("Delete schedule?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { schedule in
            Button("Delete", role: .destructive) {
                do { try model.deleteSchedule(id: schedule.id) }
                catch { errorMessage = error.localizedDescription }
            }
            .accessibilityIdentifier("schedules.deleteConfirm")
            Button("Cancel", role: .cancel) {}
        } message: { schedule in
            Text("Stop scheduling \(schedule.title)? Previously posted transactions will stay in your ledger.")
        }
        .alert("Couldn’t update schedule", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func metric(_ title: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.75))
            privacy.amountText(String(count))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ schedule: RecurringSchedule, due: DueItem? = nil, index: Int = 0) -> some View {
        let finished = schedule.isFinished(calendar: calendar)
        return VStack(spacing: 6) {
            Button { editor = schedule } label: {
                ScheduleRow(schedule: schedule, due: due, showsProgress: due == nil)
            }
            .buttonStyle(.plain)
            .disabled(finished)
            .accessibilityIdentifier("schedules.row.\(schedule.title)")
            if let due {
                if let total = schedule.totalInstallments {
                    ProgressView(value: Double(schedule.completedInstallments), total: Double(total))
                        .tint(Color.financeAccent)
                        .accessibilityHidden(true)
                        .padding(.top, 3)
                }
                DueActions(item: due, index: index)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = schedule }
                .accessibilityIdentifier("schedules.delete.\(schedule.title)")
            if !finished {
                Button(schedule.isActive ? "Pause" : "Resume", systemImage: schedule.isActive ? "pause" : "play") {
                    var edited = schedule
                    edited.isActive.toggle()
                    do { try model.saveSchedule(edited, calendar: calendar) }
                    catch { errorMessage = error.localizedDescription }
                }
                .tint(Color.financeAccent)
                .accessibilityIdentifier("schedules.toggle.\(schedule.title)")
            }
        }
    }
}

struct ScheduleRow: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    let schedule: RecurringSchedule
    let due: DueItem?
    let showsProgress: Bool

    var body: some View {
        let amount = model.money(schedule.amount, currency: model.accountCurrency(schedule.accountID))
        VStack(alignment: .leading, spacing: 9) {
            TransactionRow(
                title: Text(schedule.title),
                subtitle: subtitle,
                amount: privacy.amountText(schedule.kind == .income ? "+" + amount : amount),
                systemImage: CategoryCatalog.icon(for: schedule.category, in: model.ledger, kind: schedule.kind)
            )
            .registryTone(schedule.kind == .income ? .positive : .neutral)
            if showsProgress, let progress = schedule.progressLabel, let total = schedule.totalInstallments {
                HStack(spacing: 10) {
                    ProgressView(value: Double(schedule.completedInstallments), total: Double(total))
                        .tint(Color.financeAccent)
                        .accessibilityHidden(true)
                    InstallmentCapsule(label: progress)
                }
                .padding(.leading, typeSize.isAccessibilitySize ? 0 : 56)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: Text {
        let date = schedule.nextDueDate.formatted(.dateTime.month(.abbreviated).day())
        if let due {
            let account = model.accountName(schedule.accountID)
            return due.status == .overdue
                ? Text("Overdue · \(date)").foregroundColor(.red)
                : Text("Today · \(account)")
        }
        let frequency = schedule.cadence.rawValue.capitalized
        if schedule.isFinished(calendar: calendar) {
            return schedule.remainingInstallments == 0 ? Text("Completed · \(frequency)") : Text("Ended · \(frequency)")
        }
        guard schedule.isActive else { return Text("Paused · \(frequency)") }
        let auto = schedule.autoPost ? " · Auto" : ""
        return Text("\(date) · \(frequency)\(auto)")
    }
}

struct InstallmentCapsule: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(Color.financeAccent)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.financeAccent.opacity(0.1), in: Capsule())
            .layoutPriority(1)
    }
}
