import Application
import Domain
import Foundation
import SwiftUI
import Infrastructure
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model

    @State private var errorMessage: String?
    @State private var backup = BackupController()

    var body: some View {
        List {
            NavigationLink("Categories") { CategoryManagerView() }
                .accessibilityIdentifier("settings.categories")
                .listRowBackground(Color.financeCard)

            NavigationLink("Recurring & Installments") { SchedulesView() }
                .accessibilityIdentifier("settings.schedules")
                .listRowBackground(Color.financeCard)

            NavigationLink {
                CurrencySettingsView()
            } label: {
                LabeledContent("Currency & Exchange Rates", value: model.currencyCode)
            }
            .accessibilityIdentifier("settings.currencies")
            .listRowBackground(Color.financeCard)

            Section {
                Picker("Month start day", selection: Binding(
                    get: { model.ledger.monthStartDay },
                    set: { day in
                        do { try model.setMonthStartDay(day) }
                        catch { errorMessage = error.localizedDescription }
                    }
                )) {
                    ForEach(1...28, id: \.self) { day in Text(String(day)).tag(day) }
                }
                .accessibilityIdentifier("settings.monthStartDay")
            } footer: {
                Text("Home totals and the calendar start on this day each month. Day 25 shows 25 Nov – 24 Dec.")
            }
            .listRowBackground(Color.financeCard)

            Section("Privacy") {
                Toggle("Hide balances", isOn: Bindable(privacy).hideBalances)
                    .accessibilityIdentifier("settings.hideBalances")
                Toggle("Face ID / Passcode lock", isOn: Binding(
                    get: { privacy.biometricLockEnabled },
                    set: { enabled in
                        if !privacy.setLockEnabled(enabled) {
                            errorMessage = "Set up a device passcode in iPhone Settings before enabling the lock."
                        }
                    }
                ))
                .accessibilityIdentifier("settings.biometricLock")
            }
            .listRowBackground(Color.financeCard)

            BackupSection(backup: backup)
        }
        .modifier(BackupPresentations(backup: backup))
        .alert("Couldn’t update settings", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Settings")
    }
}

private struct CurrencySettingsView: View {
    private struct EditingCurrency: Identifiable {
        let id: String
    }

    private static let commonCurrencyOrder = [
        "SGD", "USD", "EUR", "GBP", "MYR", "JPY", "CNY", "AUD", "THB", "IDR", "HKD", "CAD", "NZD", "INR", "PHP"
    ]

    @Environment(AppModel.self) private var model
    @State private var editingCurrency: EditingCurrency?
    @State private var errorMessage: String?

    var body: some View {
        let foreignInUse = foreignAccountCurrencies
        let inUseSet = Set(foreignInUse)
        let displayed = orderedForeignCurrencies(inUse: foreignInUse)

        List {
            Section {
                Picker("Base currency", selection: Binding(
                    get: { model.currencyCode },
                    set: { code in
                        do { try model.changeCurrency(code) }
                        catch { errorMessage = error.localizedDescription }
                    }
                )) {
                    ForEach(Ledger.supportedCurrencies, id: \.self) { code in
                        Text(code).tag(code)
                    }
                }
                .accessibilityIdentifier("settings.baseCurrency")
            } footer: {
                Text("Used for Home summaries and Net Worth. Individual accounts can use any currency.")
            }
            .listRowBackground(Color.financeCard)

            Section {
                ForEach(displayed, id: \.self) { code in
                    let rate = model.ledger.rate(from: code, to: model.currencyCode)
                    let isCustom = model.ledger.exchangeRates[code] != nil
                    let isInUse = inUseSet.contains(code)
                    Button {
                        editingCurrency = EditingCurrency(id: code)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(code)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(statusLabel(inUse: isInUse, custom: isCustom))
                                    .font(.caption)
                                    .foregroundStyle(isCustom ? Color.financeAccent : .secondary)
                            }
                            Spacer(minLength: 8)
                            Text("1 \(code) = \(RateFormat.display(rate)) \(model.currencyCode)")
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.rate.\(code)")
                }
            } header: {
                Text("Exchange rates")
            } footer: {
                Text("Tap any currency to set a custom rate relative to \(model.currencyCode).")
            }
            .listRowBackground(Color.financeCard)
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Currency & Exchange Rates")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingCurrency) { item in
            ExchangeRateEditorSheet(currency: item.id)
        }
        .alert("Couldn’t update settings", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var foreignAccountCurrencies: [String] {
        var seen = Set<String>([model.currencyCode])
        var result: [String] = []
        for account in model.ledger.visibleAccounts {
            if seen.insert(account.currencyCode).inserted {
                result.append(account.currencyCode)
            }
        }
        return result
    }

    private func orderedForeignCurrencies(inUse: [String]) -> [String] {
        var seen = Set<String>([model.currencyCode])
        var result: [String] = []
        for code in inUse where seen.insert(code).inserted {
            result.append(code)
        }
        for code in Self.commonCurrencyOrder where Ledger.supportedCurrencies.contains(code) {
            if seen.insert(code).inserted {
                result.append(code)
            }
        }
        for code in Ledger.supportedCurrencies where seen.insert(code).inserted {
            result.append(code)
        }
        return result
    }

    private func statusLabel(inUse: Bool, custom: Bool) -> String {
        switch (inUse, custom) {
        case (true, true): "In use · Custom"
        case (true, false): "In use"
        case (false, true): "Custom"
        case (false, false): "Default"
        }
    }
}

private struct ExchangeRateEditorSheet: View {
    let currency: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var rateText = ""
    @State private var didLoadInitial = false
    @State private var errorMessage: String?
    @FocusState private var typingRate: Bool

    private var baseCurrency: String { model.currencyCode }
    private var defaultRate: Double { Ledger.defaultRate(from: currency, to: baseCurrency) }
    private var currentRate: Double { model.ledger.rate(from: currency, to: baseCurrency) }
    private var isCustom: Bool { model.ledger.exchangeRates[currency] != nil }
    private var parsedRate: Double? { RateFormat.parse(rateText) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("1 \(currency) =")
                            .foregroundStyle(.secondary)
                        TextField(RateFormat.edit(defaultRate), text: $rateText)
                            .keyboardType(.decimalPad)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .focused($typingRate)
                            .accessibilityIdentifier("settings.rate.input")
                        Text(baseCurrency)
                            .foregroundStyle(.secondary)
                        if typingRate {
                            KeyboardDismissButton { typingRate = false }
                        }
                    }
                } header: {
                    Text("Exchange rate")
                } footer: {
                    if let rate = parsedRate {
                        let sample: Int64 = 10_000
                        let converted = Int64((Double(sample) * rate).rounded(.toNearestOrAwayFromZero))
                        Text("Example: \(MoneyInput.display(sample, currency: currency)) ≈ \(MoneyInput.display(converted, currency: baseCurrency))")
                    } else {
                        Text("Enter a positive exchange rate.")
                            .foregroundStyle(.red)
                    }
                }
                .listRowBackground(Color.financeCard)

                if isCustom {
                    Section {
                        Button("Reset to default (\(RateFormat.display(defaultRate)))", role: .destructive) {
                            do {
                                try model.resetExchangeRate(for: currency)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                        .accessibilityIdentifier("settings.rate.reset")
                    }
                    .listRowBackground(Color.financeCard)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle("\(currency) to \(baseCurrency)")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !didLoadInitial {
                    rateText = RateFormat.edit(currentRate)
                    didLoadInitial = true
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("settings.rate.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let rate = parsedRate else { return }
                        do {
                            try model.setExchangeRate(rate, for: currency)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .disabled(parsedRate == nil)
                    .accessibilityIdentifier("settings.rate.save")
                }
            }
            .alert("Couldn’t save rate", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }
}

enum RateFormat {
    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let decimal = locale.decimalSeparator ?? "."
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: decimal, with: ".")
        guard !normalized.isEmpty, let value = Double(normalized), value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    static func display(_ rate: Double, locale: Locale = .current) -> String {
        if rate >= 100 {
            return rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...2)))
        }
        if rate >= 1 {
            return rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(2...4)))
        }
        return rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(2...6)))
    }

    static func edit(_ rate: Double, locale: Locale = .current) -> String {
        rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...6)))
    }
}

private struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
@Observable
private final class BackupController {
    var document: ExportDocument?
    var exporting = false
    var exportType: UTType = .json
    var filename = ""
    var importing = false
    var pending: Ledger?
    var clearing = false
    var resetting = false
    var confirmingReset = false
    var statusMessage: String?
    var errorMessage: String?

    func export(_ data: Data, type: UTType, name: String) {
        document = ExportDocument(data: data)
        exportType = type
        filename = name
        exporting = true
    }

    func perform(_ action: () throws -> Void) {
        do { try action() }
        catch { errorMessage = error.localizedDescription }
    }

    func handleImport(_ result: Result<URL, any Error>) {
        Task { @MainActor in
            // Let UIDocumentPickerViewController finish dismissing before presenting an alert.
            try? await Task.sleep(for: .milliseconds(350))
            do {
                let url = try result.get()
                let data = try await Self.readCoordinatedData(from: url)
                pending = try LedgerBackup.parseJSON(data)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private nonisolated static func readCoordinatedData(from url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var coordinatorError: NSError?
            var readResult: Result<Data, any Error>?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
                readResult = Result { try Data(contentsOf: coordinatedURL) }
            }
            if let coordinatorError { throw coordinatorError }
            guard let readResult else { throw LedgerBackupError.unreadable }
            return try readResult.get()
        }.value
    }
}

private struct BackupSection: View {
    @Environment(AppModel.self) private var model
    let backup: BackupController

    var body: some View {
        Section {
            Button("Export Backup (JSON)") {
                backup.perform {
                    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                    let data = try LedgerBackup.exportJSON(model.ledger, appVersion: version)
                    backup.export(data, type: .json, name: LedgerBackup.backupFilename())
                }
            }
            .accessibilityIdentifier("settings.exportBackup")
            Button("Export Transactions (CSV)") {
                backup.export(Data(LedgerBackup.exportCSV(model.ledger).utf8),
                              type: .commaSeparatedText, name: LedgerBackup.csvFilename())
            }
            .accessibilityIdentifier("settings.exportCSV")
            Button("Restore Backup") { backup.importing = true }
                .accessibilityIdentifier("settings.restoreBackup")
            Button("Clear transactions", role: .destructive) { backup.clearing = true }
                .accessibilityIdentifier("settings.clearTransactions")
            Button("Reset all data", role: .destructive) { backup.resetting = true }
                .accessibilityIdentifier("settings.resetAllData")
        } header: {
            Text("Data & Backup")
        } footer: {
            Text("Exports include unmasked amounts. Keep these files private. Only JSON backups can be restored.")
        }
        .listRowBackground(Color.financeCard)
    }
}

private struct BackupPresentations: ViewModifier {
    @Environment(AppModel.self) private var model
    @Bindable var backup: BackupController

    func body(content: Content) -> some View {
        content
            .fileExporter(isPresented: $backup.exporting, document: backup.document,
                          contentType: backup.exportType, defaultFilename: backup.filename) { result in
                backup.document = nil
                if case .failure(let error) = result {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        backup.errorMessage = error.localizedDescription
                    }
                }
            }
            .fileImporter(isPresented: $backup.importing, allowedContentTypes: [.json, .plainText, .data]) { result in
                backup.handleImport(result)
            }
            .alert("Replace current ledger?", isPresented: Binding(
                get: { backup.pending != nil }, set: { if !$0 { backup.pending = nil } }
            ), presenting: backup.pending) { ledger in
                Button("Restore", role: .destructive) {
                    backup.perform {
                        try model.replaceLedger(ledger)
                        backup.statusMessage = "Restored \(ledger.accounts.count) accounts, \(ledger.purchases.count) transactions, \(ledger.budgets.count) budgets and \(ledger.schedules.count) schedules."
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { ledger in
                Text("The backup contains \(ledger.accounts.count) accounts, \(ledger.purchases.count) transactions, \(ledger.budgets.count) budgets and \(ledger.schedules.count) schedules. It will replace all current ledger data.")
            }
            .alert("Backup restored", isPresented: Binding(
                get: { backup.statusMessage != nil }, set: { if !$0 { backup.statusMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(backup.statusMessage ?? "")
            }
            .alert("Clear transactions?", isPresented: $backup.clearing) {
                Button("Clear transactions", role: .destructive) { backup.perform { try model.clearTransactions() } }
                    .accessibilityIdentifier("settings.clearTransactionsConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Delete all transactions, splits and repayments. Accounts, opening balances, schedules, categories and settings will stay.")
            }
            .alert("Reset all data?", isPresented: $backup.resetting) {
                Button("Continue", role: .destructive) {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        backup.confirmingReset = true
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will delete all accounts, transactions, schedules, categories and exchange rates. Export a backup first if you want to keep them.")
            }
            .alert("Permanently delete all ledger data?", isPresented: $backup.confirmingReset) {
                Button("Reset all data", role: .destructive) {
                    backup.perform { try model.replaceLedger(AppModel.freshLedger(currency: model.currencyCode)) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Start over with four default accounts in \(model.currencyCode), default categories and month start day 1. This cannot be undone.")
            }
            .alert("Couldn’t complete data operation", isPresented: Binding(
                get: { backup.errorMessage != nil }, set: { if !$0 { backup.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(backup.errorMessage ?? "")
            }
    }
}
