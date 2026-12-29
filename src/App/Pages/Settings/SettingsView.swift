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

            NavigationLink("Transfer-Expense Setting") { TransferExpenseSettingsView() }
                .accessibilityIdentifier("settings.transferExpense")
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
    @Environment(FXSyncSettings.self) private var fxSync
    @State private var editingCurrency: EditingCurrency?
    @State private var errorMessage: String?

    var body: some View {
        let foreignInUse = foreignAccountCurrencies
        let inUseSet = Set(foreignInUse)
        let displayed = orderedForeignCurrencies(inUse: foreignInUse)
        let hasSyncedHistory = model.ledger.exchangeRateHistory.contains { $0.source == .auto }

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

                Picker("Past reports", selection: Binding(
                    get: { model.ledger.historicalFXMode },
                    set: { mode in
                        do { try model.setHistoricalFXMode(mode) }
                        catch { errorMessage = error.localizedDescription }
                    }
                )) {
                    Text("Transaction date rate").tag(HistoricalFXMode.transactionDate)
                    Text("Current rate").tag(HistoricalFXMode.currentRate)
                }
                .accessibilityIdentifier("settings.fxMode")
            } footer: {
                Text(model.ledger.historicalFXMode == .transactionDate
                    ? "Past Home totals, Insights and Budgets stay frozen at each transaction’s date rate. Live account balances and Net Worth always use today’s rate."
                    : "Past reports recalculate using today’s live rates. Individual account transactions always keep their original currency.")
            }
            .listRowBackground(Color.financeCard)

            Section {
                Picker("Auto-update rates", selection: Bindable(fxSync).frequency) {
                    ForEach(FXAutoSyncFrequency.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .accessibilityIdentifier("settings.fxAutoSync")

                Button {
                    Task { await fxSync.syncNow(into: model) }
                } label: {
                    HStack {
                        Text(fxSync.isSyncing ? "Updating rates…" : "Update now")
                        Spacer()
                        if fxSync.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(Color.financeAccent)
                        }
                    }
                }
                .disabled(fxSync.isSyncing)
                .accessibilityIdentifier("settings.fxUpdateNow")
            } header: {
                Text("Live Rate Updates")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let error = fxSync.lastSyncError {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                    if let syncedAt = fxSync.lastSyncedAt {
                        Text("Last updated \(syncedAt.formatted(date: .abbreviated, time: .shortened)) via Frankfurter (free, no API key, currency codes only). Pinned custom rates stay untouched.")
                    } else {
                        Text("Fetches public exchange rates from Frankfurter (free, no API key, currency codes only). Manually customized rates stay pinned until you reset them.")
                    }
                }
            }
            .listRowBackground(Color.financeCard)

            Section {
                ForEach(displayed, id: \.self) { code in
                    let rate = model.ledger.rate(from: code, to: model.currencyCode)
                    let isPinned = model.ledger.pinnedExchangeRateCurrencies.contains(code)
                    let isLive = !isPinned && hasSyncedHistory && model.ledger.exchangeRates[code] != nil
                    let isInUse = inUseSet.contains(code)
                    Button {
                        editingCurrency = EditingCurrency(id: code)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(code)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(statusLabel(inUse: isInUse, pinned: isPinned, live: isLive))
                                    .font(.caption)
                                    .foregroundStyle(isPinned ? Color.financeAccent : .secondary)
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
                Text("Tap any currency to pin a custom rate relative to \(model.currencyCode). Pinned rates are preserved during auto-updates.")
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

    private func statusLabel(inUse: Bool, pinned: Bool, live: Bool) -> String {
        switch (inUse, pinned, live) {
        case (true, true, _): "In use · Pinned"
        case (false, true, _): "Pinned"
        case (true, false, true): "In use · Live"
        case (false, false, true): "Live"
        case (true, false, false): "In use"
        case (false, false, false): "Default"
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
    private var isPinned: Bool { model.ledger.pinnedExchangeRateCurrencies.contains(currency) }
    private var hasSyncedRate: Bool { model.ledger.exchangeRateHistory.contains { $0.source == .auto } }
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

                if isPinned {
                    Section {
                        Button(hasSyncedRate ? "Unpin & restore live rate" : "Reset to default (\(RateFormat.display(defaultRate)))", role: .destructive) {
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
                    .broConfirmToolbarStyle(enabled: parsedRate != nil)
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
    case confirmRestore(PreparedLedgerRestore)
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
    @ObservationIgnored nonisolated(unsafe) private var stagedRestoreDirectory: URL?

    deinit {
        if let dir = stagedRestoreDirectory {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    func exportFile(name: String, writer: (URL) throws -> Void) {
        perform {
            cleanupExportFile()
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("bro-finance-exports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(name)
            try writer(url)
            exportedFileURL = url
            sheet = .exporter(url)
        }
    }

    func export(_ data: Data, name: String) {
        exportFile(name: name) { url in
            try data.write(to: url, options: .atomic)
        }
    }

    func cleanupExportFile() {
        if let url = exportedFileURL {
            try? FileManager.default.removeItem(at: url)
            exportedFileURL = nil
        }
    }

    func cleanupPendingRestore() {
        if let dir = stagedRestoreDirectory {
            try? FileManager.default.removeItem(at: dir)
            stagedRestoreDirectory = nil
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

    func handleImport(_ result: Result<URL, any Error>) {
        sheet = nil
        cleanupPendingRestore()
        switch result {
        case .success(let stagedFileURL):
            defer {
                try? FileManager.default.removeItem(at: stagedFileURL.deletingLastPathComponent())
            }
            do {
                let prepared = try LedgerBackup.prepareRestore(from: stagedFileURL)
                stagedRestoreDirectory = prepared.stagingDirectory
                presentDeferred(.confirmRestore(prepared))
            } catch {
                presentDeferred(.error(error.localizedDescription))
            }
        case .failure(let error):
            presentDeferred(.error(error.localizedDescription))
        }
    }

    func commitRestore(
        _ prepared: PreparedLedgerRestore,
        into model: AppModel,
        autoBackup: AutoBackupSettings
    ) {
        do {
            let auditStore = model.auditLog as? AuditLogStore
            try autoBackup.performDestructive(trigger: .beforeRestore, model: model) {
                try LedgerBackup.applyRestore(
                    prepared,
                    into: model,
                    receiptsRootDirectory: ReceiptFileStore.shared.rootDirectory,
                    auditLogStore: auditStore
                )
            }
            stagedRestoreDirectory = nil
            presentDeferred(.restored(prepared.restoredSummaryMessage()), delayMilliseconds: 250)
        } catch {
            prepared.cleanup()
            stagedRestoreDirectory = nil
            presentDeferred(.error(error.localizedDescription), delayMilliseconds: 250)
        }
    }

    func cancelRestore(_ prepared: PreparedLedgerRestore) {
        prepared.cleanup()
        stagedRestoreDirectory = nil
    }
}

private struct DocumentImportPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (Result<URL, any Error>) -> Void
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
        let onPick: (Result<URL, any Error>) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (Result<URL, any Error>) -> Void, onCancel: @escaping () -> Void) {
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
                let fm = FileManager.default
                let stageDir = fm.temporaryDirectory
                    .appendingPathComponent("bro-finance-picked-\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
                var handedOff = false
                defer {
                    if !handedOff {
                        try? fm.removeItem(at: stageDir)
                    }
                }
                let stagedFileURL = stageDir.appendingPathComponent(
                    url.lastPathComponent.isEmpty ? "backup" : url.lastPathComponent
                )
                var coordinatorError: NSError?
                var copyResult: Result<URL, any Error>?
                NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
                    copyResult = Result {
                        try fm.copyItem(at: coordinatedURL, to: stagedFileURL)
                        return stagedFileURL
                    }
                }
                if let coordinatorError {
                    throw coordinatorError
                }
                guard let copyResult else {
                    throw LedgerBackupError.unreadable
                }
                let finalURL = try copyResult.get()
                handedOff = true
                onPick(.success(finalURL))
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
            NavigationLink("Auto Backups") { AutoBackupsView() }
                .accessibilityIdentifier("settings.autoBackups")
            NavigationLink("Audit Log") { AuditLogView() }
                .accessibilityIdentifier("settings.auditLog")
            Button("Export Backup") {
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                backup.exportFile(name: LedgerBackup.backupFilename()) { destinationURL in
                    try LedgerBackup.exportZIP(
                        model.ledger,
                        receiptsRootDirectory: ReceiptFileStore.shared.rootDirectory,
                        to: destinationURL,
                        auditLogData: model.auditLog?.snapshotBytes(),
                        appVersion: version
                    )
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
            Text("Exports include unmasked amounts. Keep these files private. Backups export as ZIP bundles with receipts and audit history; restore accepts ZIP, JSON, or Money Manager (.mmbak) backups.")
        }
        .listRowBackground(Color.financeCard)
    }
}

private struct BackupPresentations: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AutoBackupSettings.self) private var autoBackup
    @Bindable var backup: BackupController

    func body(content: Content) -> some View {
        content
            .sheet(item: $backup.sheet, onDismiss: {
                backup.cleanupExportFile()
            }) { sheet in
                switch sheet {
                case .importer:
                    DocumentImportPicker(
                        contentTypes: [
                            .zip,
                            .json,
                            .plainText,
                            .data,
                            UTType(filenameExtension: "mmbak") ?? .data,
                            .item
                        ],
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
                case .confirmRestore(let prepared):
                    Button("Restore", role: .destructive) {
                        backup.commitRestore(prepared, into: model, autoBackup: autoBackup)
                    }
                    Button("Cancel", role: .cancel) {
                        backup.cancelRestore(prepared)
                    }
                case .restored:
                    Button("OK", role: .cancel) {}
                case .confirmClear:
                    Button("Clear transactions", role: .destructive) {
                        backup.perform {
                            try autoBackup.performDestructive(trigger: .beforeClear, model: model) {
                                try model.clearTransactions()
                                ReceiptFileStore.shared.deleteAllReceipts()
                            }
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
                            try autoBackup.performDestructive(trigger: .beforeReset, model: model) {
                                try model.resetLedger(AppModel.freshLedger(currency: model.currencyCode))
                                ReceiptFileStore.shared.deleteAllReceipts()
                            }
                        }
                    }
                    Button("Reset & delete auto-backups", role: .destructive) {
                        backup.perform {
                            try model.resetLedger(AppModel.freshLedger(currency: model.currencyCode))
                            ReceiptFileStore.shared.deleteAllReceipts()
                            try autoBackup.makeStore().deleteAllSnapshots(includePinnedMigration: false)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                case .error:
                    Button("OK", role: .cancel) {}
                }
            } message: { current in
                switch current {
                case .confirmRestore(let prepared):
                    Text("\(prepared.confirmationMessage()) A safety snapshot of your current ledger (excluding receipt photos) will be saved to Auto Backups first.")
                case .restored(let summary):
                    Text(summary)
                case .confirmClear:
                    Text("Delete all transactions, receipts, splits, repayments, savings goal allocations and movements, and investment valuations. Active savings goals, accounts, opening balances, schedules, categories and settings will stay. A safety snapshot (excluding receipt photos) will be saved to Auto Backups first.")
                case .confirmResetStep1:
                    Text("This will delete all accounts, transactions, schedules, categories and exchange rates. Export a backup first if you want to keep receipt photos.")
                case .confirmResetStep2:
                    Text("Start over with four default accounts in \(model.currencyCode), default categories and month start day 1. Choosing “Reset all data” saves a safety snapshot (excluding receipt photos) first; choose “Reset & delete auto-backups” to wipe local snapshots too.")
                case .error(let message):
                    Text(message)
                }
            }
    }
}
