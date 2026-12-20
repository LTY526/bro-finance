import Application
import Domain
import SwiftUI

struct DueQueueBanner: View {
    @Environment(AppModel.self) private var model
    let items: [DueItem]
    let manage: () -> Void
    let onPosted: (Date) -> Void
    @State private var expanded = false

    var body: some View {
        let accent: Color = items.first?.status == .overdue ? .red : .financeAccent
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Due now")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(String(items.count))
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 22)
                    .background(accent.opacity(0.11), in: Capsule())
                Spacer(minLength: 4)
                Button(action: manage) {
                    HStack(spacing: 4) {
                        Text("Manage")
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dueQueue.manage")
            }
            ForEach(items.prefix(expanded ? items.count : 2).enumerated(), id: \.element.id) { index, item in
                Divider()
                VStack(spacing: 5) {
                    ScheduleRow(schedule: item.schedule, due: item, showsProgress: false)
                    if isDeferredForReserves(item) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Text("Auto-post paused · Release reserved savings goal funds in \(model.accountName(item.schedule.accountID)) to post.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 2)
                    }
                    DueActions(item: item, index: index, onPosted: onPosted)
                }
                .padding(.top, 12)
                .padding(.bottom, 4)
            }
            if items.count > 2 {
                Divider()
                Button(expanded ? "Show fewer" : "Show all \(items.count) due") { expanded.toggle() }
                    .buttonStyle(.borderless)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .registrySurface()
    }

    private func isDeferredForReserves(_ item: DueItem) -> Bool {
        guard item.schedule.autoPost else { return false }
        let schedule = item.schedule
        let candidate = Purchase(
            kind: schedule.kind,
            title: schedule.title,
            category: schedule.category,
            accountID: schedule.accountID,
            destinationAccountID: schedule.destinationAccountID,
            total: schedule.amount,
            date: schedule.nextDueDate,
            destinationTotal: schedule.destinationAmount
        )
        return !model.ledger.overspendShortfalls(saving: candidate).isEmpty
    }
}

struct DueActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: DueItem
    let index: Int
    var onPosted: ((Date) -> Void)?
    @State private var confirming: DueItem?
    @State private var errorMessage: String?

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if let progress = item.schedule.progressLabel {
                InstallmentCapsule(label: progress)
            } else {
                Text(item.schedule.cadence.rawValue.capitalized)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button("Skip") {
                    do {
                        try model.skipDueOccurrence(scheduleID: item.id, occurrenceDate: item.dueDate, calendar: calendar)
                    } catch { errorMessage = error.localizedDescription }
                }
                .buttonStyle(.registryGhost)
                .accessibilityIdentifier("dueQueue.skip.\(index)")
                Button("Confirm") { confirming = item }
                    .buttonStyle(.registry)
                    .accessibilityIdentifier("dueQueue.confirm.\(index)")
            }
            .controlSize(.small)
        }
        .sheet(item: $confirming) { due in
            ConfirmOccurrenceSheet(item: due, onPosted: onPosted)
        }
        .alert("Couldn’t skip payment", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }
}

private struct ConfirmOccurrenceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    let item: DueItem
    let onPosted: ((Date) -> Void)?
    private struct PendingOverspend: Identifiable {
        let id = UUID()
        let shortfalls: [OverspendAccountShortfall]
    }

    @State private var amount: Int64
    @State private var credit: Int64
    @State private var date: Date
    @State private var posted = false
    @State private var pendingOverspend: PendingOverspend?
    @State private var errorMessage: String?

    init(item: DueItem, onPosted: ((Date) -> Void)?) {
        self.item = item
        self.onPosted = onPosted
        _amount = State(initialValue: item.schedule.amount)
        _credit = State(initialValue: item.schedule.destinationAmount ?? 0)
        _date = State(initialValue: item.dueDate)
    }

    var body: some View {
        let schedule = item.schedule
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(schedule.title).font(.headline)
                        let account = model.accountName(schedule.accountID)
                        let detail = schedule.destinationAccountID.map { account + " → " + model.accountName($0) }
                        Text(detail ?? "\(account) · \(schedule.category)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    ScheduleAmountButton(title: "Amount", currency: model.accountCurrency(schedule.accountID),
                                         amount: $amount, identifier: "dueQueue.amount")
                    if let destination = schedule.destinationAccountID, schedule.destinationAmount != nil {
                        ScheduleAmountButton(title: "Received", currency: model.accountCurrency(destination),
                                             amount: $credit, identifier: "dueQueue.destinationAmount")
                    }
                    CalendarDatePickerRow(title: "Date", selection: $date, identifier: "dueQueue.date")
                } footer: {
                    Text("Changes apply to this transaction only.")
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle("Confirm transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post", action: post)
                        .disabled(posted)
                        .accessibilityIdentifier("dueQueue.post")
                }
            }
            .sheet(item: $pendingOverspend) { pending in
                OverspendPotReleaseSheet(
                    shortfalls: pending.shortfalls,
                    transactionTitle: item.schedule.title,
                    confirmButtonTitle: "Release & Post"
                ) { releases in
                    let purchase = try model.releaseReservesAndPostDueOccurrence(
                        scheduleID: item.id,
                        occurrenceDate: item.dueDate,
                        overrideAmount: amount,
                        overrideDestinationAmount: item.schedule.destinationAmount == nil ? nil : credit,
                        overrideDate: date,
                        releases: releases,
                        date: .now,
                        calendar: calendar
                    )
                    posted = true
                    onPosted?(purchase.date)
                    dismiss()
                }
            }
            .alert("Couldn’t post transaction", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
        .tint(Color.financeAccent)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
    }

    private func post() {
        guard !posted else { return }
        let schedule = item.schedule
        let candidate = Purchase(
            kind: schedule.kind,
            title: schedule.title,
            category: schedule.category,
            accountID: schedule.accountID,
            destinationAccountID: schedule.destinationAccountID,
            total: amount,
            date: date,
            destinationTotal: schedule.destinationAmount == nil ? nil : credit
        )
        let shortfalls = model.ledger.overspendShortfalls(saving: candidate)
        if !shortfalls.isEmpty {
            pendingOverspend = PendingOverspend(shortfalls: shortfalls)
            return
        }
        do {
            let purchase = try model.postDueOccurrence(
                scheduleID: item.id, occurrenceDate: item.dueDate, overrideAmount: amount,
                overrideDestinationAmount: item.schedule.destinationAmount == nil ? nil : credit,
                overrideDate: date, calendar: calendar
            )
            posted = true
            onPosted?(purchase.date)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

struct UpcomingSchedulesBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    let items: [UpcomingOccurrence]
    let manage: () -> Void
    @State private var expanded = false

    private var totalUpcomingExpenseBase: Int64 {
        items.reduce(Int64(0)) { partial, item in
            let schedule = item.schedule
            let base = model.ledger.convert(
                schedule.amount,
                from: model.accountCurrency(schedule.accountID),
                to: model.currencyCode
            )
            switch schedule.kind {
            case .expense:
                return Int64(clamping: Int128(partial) + Int128(base))
            case .transfer:
                if let destID = schedule.destinationAccountID,
                   let dest = model.ledger.accounts.first(where: { $0.id == destID }),
                   dest.countTransfersAsExpense {
                    return Int64(clamping: Int128(partial) + Int128(base))
                }
                return partial
            case .income:
                return partial
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Upcoming")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(String(items.count))
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 22)
                    .background(Color.financeAccent.opacity(0.11), in: Capsule())
                Spacer(minLength: 4)
                if totalUpcomingExpenseBase > 0 {
                    privacy.amountText(model.money(totalUpcomingExpenseBase))
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Button(action: manage) {
                    HStack(spacing: 4) {
                        Text("Manage")
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.upcoming.manage")
            }

            ForEach(items.prefix(expanded ? items.count : 3).enumerated(), id: \.element.id) { index, item in
                Divider()
                Button(action: manage) {
                    upcomingRow(item)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.upcoming.\(index)")
            }

            if items.count > 3 {
                Divider()
                Button(expanded ? "Show fewer" : "Show all \(items.count) upcoming") {
                    expanded.toggle()
                }
                .buttonStyle(.borderless)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .accessibilityIdentifier("home.upcoming.toggle")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .registrySurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.upcoming.banner")
    }

    private func upcomingRow(_ item: UpcomingOccurrence) -> some View {
        let schedule = item.schedule
        let currency = model.accountCurrency(schedule.accountID)
        let formatted = model.money(schedule.amount, currency: currency)
        let dateText = item.dueDate.formatted(.dateTime.day().month(.abbreviated))
        let cadence = schedule.cadence.rawValue.capitalized
        let auto = schedule.autoPost ? " · Auto" : ""
        let subtitleText = "\(dateText) · \(cadence)\(auto)"

        let tone: TransactionRow.Tone = switch schedule.kind {
        case .income: .positive
        case .expense: .negative
        case .transfer: .neutral
        }
        let amountDisplay: String = switch schedule.kind {
        case .income: "+\(formatted)"
        case .expense: "-\(formatted)"
        case .transfer: formatted
        }

        return HStack(spacing: 10) {
            TransactionRow(
                title: Text(schedule.title),
                subtitle: Text(subtitleText),
                amount: privacy.amountText(amountDisplay),
                systemImage: CategoryCatalog.icon(for: schedule.category, in: model.ledger, kind: schedule.kind)
            )
            .registryTone(tone)

            if let progress = item.progressLabel {
                InstallmentCapsule(label: progress)
            }
        }
        .contentShape(Rectangle())
    }
}
