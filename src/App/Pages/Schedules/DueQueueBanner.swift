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

    private func transferEffect(for schedule: RecurringSchedule) -> TransferAccountingEffect {
        let synthetic = Purchase(
            kind: .transfer,
            title: schedule.title,
            category: schedule.category,
            accountID: schedule.accountID,
            destinationAccountID: schedule.destinationAccountID,
            total: schedule.amount,
            date: schedule.nextDueDate,
            destinationTotal: schedule.destinationAmount
        )
        return model.ledger.transferAccountingEffect(for: synthetic)
    }

    private var totalUpcomingExpenseBase: Int64 {
        items.reduce(Int64(0)) { partial, item in
            let schedule = item.schedule
            switch schedule.kind {
            case .expense:
                let base = model.ledger.convert(
                    schedule.amount,
                    from: model.accountCurrency(schedule.accountID),
                    to: model.currencyCode
                )
                return Int64(clamping: Int128(partial) + Int128(base))
            case .transfer:
                if case .expense(_, let baseAmount) = transferEffect(for: schedule) {
                    return Int64(clamping: Int128(partial) + Int128(baseAmount))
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

        let tone: TransactionRow.Tone
        let amountDisplay: String
        let icon: String
        switch schedule.kind {
        case .income:
            tone = .positive
            amountDisplay = "+\(formatted)"
            icon = CategoryCatalog.icon(for: schedule.category, in: model.ledger, kind: .income)
        case .expense:
            tone = .negative
            amountDisplay = "-\(formatted)"
            icon = CategoryCatalog.icon(for: schedule.category, in: model.ledger, kind: .expense)
        case .transfer:
            switch transferEffect(for: schedule) {
            case .expense(let category, _):
                tone = .negative
                amountDisplay = "-\(formatted)"
                icon = CategoryCatalog.icon(for: category, in: model.ledger, kind: .expense)
            case .income:
                let destCurrency = schedule.destinationAccountID.map(model.accountCurrency) ?? currency
                let credited = schedule.destinationAmount ?? schedule.amount
                tone = .positive
                amountDisplay = "+\(model.money(credited, currency: destCurrency))"
                icon = "arrow.left.arrow.right"
            case .neutral:
                tone = .neutral
                amountDisplay = formatted
                icon = "arrow.left.arrow.right"
            }
        }

        return UpcomingScheduleRowContent(
            title: schedule.title,
            subtitle: subtitleText,
            amountDisplay: amountDisplay,
            systemImage: icon,
            tone: tone,
            progressLabel: item.progressLabel
        )
    }
}

private struct UpcomingScheduleRowContent: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.registryTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconDiameter: CGFloat = 40

    let title: String
    let subtitle: String
    let amountDisplay: String
    let systemImage: String
    let tone: TransactionRow.Tone
    let progressLabel: String?

    private var toneColor: Color {
        switch tone {
        case .neutral: .secondary
        case .positive: theme.positive
        case .negative: theme.negative
        }
    }

    private var toneDescription: Text? {
        switch tone {
        case .neutral: nil
        case .positive: Text("Positive amount")
        case .negative: Text("Negative amount")
        }
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: theme.metrics.standardSpacing) {
                    HStack(spacing: theme.metrics.standardSpacing) {
                        iconView
                        labelView
                    }
                    if let progressLabel {
                        InstallmentCapsule(label: progressLabel)
                    }
                    amountView
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: theme.metrics.standardSpacing) {
                    iconView
                    labelView
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(0)
                    HStack(spacing: theme.metrics.compactSpacing) {
                        if let progressLabel {
                            InstallmentCapsule(label: progressLabel)
                                .layoutPriority(1)
                        }
                        amountView
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .layoutPriority(2)
                    }
                    .layoutPriority(1)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(toneDescription ?? Text(verbatim: ""))
    }

    private var iconView: some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(toneColor)
            .frame(width: iconDiameter, height: iconDiameter)
            .background(toneColor.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
    }

    private var labelView: some View {
        VStack(alignment: .leading, spacing: theme.metrics.compactSpacing / 2) {
            Text(title)
                .font(.body.weight(.medium))
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var amountView: some View {
        privacy.amountText(amountDisplay)
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(toneColor)
    }
}
