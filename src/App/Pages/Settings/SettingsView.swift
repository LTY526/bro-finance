import Application
import Domain
import Foundation
import SwiftUI
import Infrastructure
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(AppearanceStore.self) private var appearance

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

            NavigationLink {
                AppearanceView()
            } label: {
                LabeledContent("Appearance") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(appearance.preset.accentColor)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(appearance.preset.displayName)
                    }
                }
            }
            .accessibilityIdentifier("settings.appearance")
            .listRowBackground(Color.financeCard)

            NavigationLink {
                ReceiptsGalleryView()
            } label: {
                let receiptCount = model.ledger.purchases.reduce(0) { $0 + $1.receipts.count }
                LabeledContent("Receipts Gallery", value: receiptCount == 0 ? "None" : "\(receiptCount)")
            }
            .accessibilityIdentifier("settings.receiptsGallery")
            .listRowBackground(Color.financeCard)

            NavigationLink {
                ShortcutsCatalogView()
            } label: {
                let defaultName = model.ledger.defaultShortcutAccountID
                    .flatMap { id in model.ledger.shortcutVisibleAccounts.first(where: { $0.id == id })?.name }
                    ?? "Ask Each Time"
                LabeledContent("Shortcuts", value: defaultName)
            }
            .accessibilityIdentifier("settings.shortcuts")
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

            Section {
                Toggle("Style Debug overlay", isOn: Bindable(styleDebug).showOverlay)
                    .accessibilityIdentifier("settings.styleDebugOverlay")
            } header: {
                Text("Developer")
            } footer: {
                Text("Show floating controls to tune theme colors, typography and spacing.")
            }
            .listRowBackground(Color.financeCard)

            Section {
                Text(AppVersionInfo.formattedFooter())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("settings.versionFooter")
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 20, trailing: 16))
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

enum AppVersionInfo {
    static func formattedFooter(infoDictionary: [String: Any]?) -> String {
        let shortVersion = (infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let buildString: String? = if let build = infoDictionary?["CFBundleVersion"] as? String {
            build.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let buildNumber = infoDictionary?["CFBundleVersion"] as? NSNumber {
            buildNumber.stringValue
        } else {
            nil
        }

        let version = (shortVersion?.isEmpty == false ? shortVersion : nil) ?? "0.0"
        if let build = buildString, !build.isEmpty {
            return "bro-finance v\(version) (build \(build))"
        }
        return "bro-finance v\(version)"
    }

    static func formattedFooter(bundle: Bundle = .main) -> String {
        formattedFooter(infoDictionary: bundle.infoDictionary)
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

private enum BackupSheet: Identifiable {
    case importer
    case exporter(URL)

    var id: String {
        switch self {
        case .importer: "importer"
        case .exporter(let url): "exporter:\(url.lastPathComponent)"
        }
    }
}

private enum BackupAlert {
    case confirmRestore(Ledger)
    case restored(String)
    case confirmClear
    case confirmResetStep1
    case confirmResetStep2
    case error(String)

    var title: String {
        switch self {
        case .confirmRestore: "Replace current ledger?"
        case .restored: "Backup restored"
        case .confirmClear: "Clear transactions?"
        case .confirmResetStep1: "Reset all data?"
        case .confirmResetStep2: "Permanently delete all ledger data?"
        case .error: "Couldn’t complete data operation"
        }
    }
}

@MainActor
@Observable
private final class BackupController {
    var sheet: BackupSheet?
    var alert: BackupAlert?
    private var exportedFileURL: URL?

    func export(_ data: Data, name: String) {
        perform {
            cleanupExportFile()
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("bro-finance-exports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            exportedFileURL = url
            sheet = .exporter(url)
        }
    }

    func cleanupExportFile() {
        if let url = exportedFileURL {
            try? FileManager.default.removeItem(at: url)
            exportedFileURL = nil
        }
    }

    func perform(_ action: () throws -> Void) {
        do { try action() }
        catch { alert = .error(error.localizedDescription) }
    }

    func presentDeferred(_ nextAlert: BackupAlert, delayMilliseconds: Int = 350) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            alert = nextAlert
        }
    }

    func handleImport(_ result: Result<Data, any Error>) {
        sheet = nil
        switch result {
        case .success(let data):
            do {
                let ledger = try LedgerBackup.parseJSON(data)
                presentDeferred(.confirmRestore(ledger))
            } catch {
                presentDeferred(.error(error.localizedDescription))
            }
        case .failure(let error):
            presentDeferred(.error(error.localizedDescription))
        }
    }
}

private struct DocumentImportPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (Result<Data, any Error>) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Use asCopy: true so iOS copies the picked file into our app's temporary Inbox
        // instead of resolving a FileProvider security-scoped bookmark in-place.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (Result<Data, any Error>) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (Result<Data, any Error>) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onPick(.failure(LedgerBackupError.unreadable))
                return
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
                if !scoped && url.path.contains("/tmp/") {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            do {
                var coordinatorError: NSError?
                var readResult: Result<Data, any Error>?
                NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
                    readResult = Result { try Data(contentsOf: coordinatedURL) }
                }
                if let coordinatorError { throw coordinatorError }
                guard let readResult else { throw LedgerBackupError.unreadable }
                onPick(.success(try readResult.get()))
            } catch {
                onPick(.failure(error))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

private struct DocumentExportPicker: UIViewControllerRepresentable {
    let url: URL
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onFinish()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish()
        }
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
                    backup.export(data, name: LedgerBackup.backupFilename())
                }
            }
            .accessibilityIdentifier("settings.exportBackup")
            Button("Export Transactions (CSV)") {
                backup.export(Data(LedgerBackup.exportCSV(model.ledger).utf8),
                              name: LedgerBackup.csvFilename())
            }
            .accessibilityIdentifier("settings.exportCSV")
            Button("Restore Backup") { backup.sheet = .importer }
                .accessibilityIdentifier("settings.restoreBackup")
            Button("Clear transactions", role: .destructive) { backup.alert = .confirmClear }
                .accessibilityIdentifier("settings.clearTransactions")
            Button("Reset all data", role: .destructive) { backup.alert = .confirmResetStep1 }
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
            .sheet(item: $backup.sheet, onDismiss: {
                backup.cleanupExportFile()
            }) { sheet in
                switch sheet {
                case .importer:
                    DocumentImportPicker(
                        contentTypes: [.json, .plainText, .data],
                        onPick: { backup.handleImport($0) },
                        onCancel: { backup.sheet = nil }
                    )
                    .ignoresSafeArea()
                case .exporter(let url):
                    DocumentExportPicker(url: url) {
                        backup.sheet = nil
                    }
                    .ignoresSafeArea()
                }
            }
            .alert(backup.alert?.title ?? "", isPresented: Binding(
                get: { backup.alert != nil },
                set: { if !$0 { backup.alert = nil } }
            ), presenting: backup.alert) { current in
                switch current {
                case .confirmRestore(let ledger):
                    Button("Restore", role: .destructive) {
                        do {
                            try model.replaceLedger(ledger)
                            backup.presentDeferred(
                                .restored("Restored \(ledger.accounts.count) accounts, \(ledger.purchases.count) transactions, \(ledger.budgets.count) budgets and \(ledger.schedules.count) schedules."),
                                delayMilliseconds: 250
                            )
                        } catch {
                            backup.presentDeferred(.error(error.localizedDescription), delayMilliseconds: 250)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                case .restored:
                    Button("OK", role: .cancel) {}
                case .confirmClear:
                    Button("Clear transactions", role: .destructive) {
                        backup.perform {
                            try model.clearTransactions()
                            ReceiptFileStore.shared.deleteAllReceipts()
                        }
                    }
                    .accessibilityIdentifier("settings.clearTransactionsConfirm")
                    Button("Cancel", role: .cancel) {}
                case .confirmResetStep1:
                    Button("Continue", role: .destructive) {
                        backup.presentDeferred(.confirmResetStep2, delayMilliseconds: 250)
                    }
                    Button("Cancel", role: .cancel) {}
                case .confirmResetStep2:
                    Button("Reset all data", role: .destructive) {
                        backup.perform {
                            try model.replaceLedger(AppModel.freshLedger(currency: model.currencyCode))
                            ReceiptFileStore.shared.deleteAllReceipts()
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                case .error:
                    Button("OK", role: .cancel) {}
                }
            } message: { current in
                switch current {
                case .confirmRestore(let ledger):
                    Text("The backup contains \(ledger.accounts.count) accounts, \(ledger.purchases.count) transactions, \(ledger.budgets.count) budgets and \(ledger.schedules.count) schedules. It will replace all current ledger data.")
                case .restored(let summary):
                    Text(summary)
                case .confirmClear:
                    Text("Delete all transactions, receipts, splits, repayments, savings goal allocations and movements, and investment valuations. Active savings goals, accounts, opening balances, schedules, categories and settings will stay.")
                case .confirmResetStep1:
                    Text("This will delete all accounts, transactions, schedules, categories and exchange rates. Export a backup first if you want to keep them.")
                case .confirmResetStep2:
                    Text("Start over with four default accounts in \(model.currencyCode), default categories and month start day 1. This cannot be undone.")
                case .error(let message):
                    Text(message)
                }
            }
    }
}
