import Application
import Domain
import Foundation
import SwiftUI

struct AuditLogView: View {
    private enum FilterKind: String, CaseIterable, Identifiable {
        case all = "All"
        case transactions = "Transactions"
        case accounts = "Accounts"
        case fxAndSettings = "FX & Settings"
        case backups = "Backups"

        var id: String { rawValue }

        func matches(_ entry: AuditEntry) -> Bool {
            switch self {
            case .all:
                return true
            case .transactions:
                return entry.entityKind == "purchase" || entry.entityKind == "schedule" || entry.entityKind == "budget" || entry.entityKind == "goal"
            case .accounts:
                return entry.entityKind == "account"
            case .fxAndSettings:
                return entry.entityKind == "exchangeRate" || entry.entityKind == "settings" || entry.entityKind == "category"
            case .backups:
                return entry.entityKind == "ledger"
            }
        }
    }

    private struct ExportFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.registryTheme) private var theme

    @State private var filter: FilterKind = .all
    @State private var query = ""
    @State private var visibleLimit = 100
    @State private var entries: [AuditEntry] = []
    @State private var exportFile: ExportFile?
    @State private var lastExportedURL: URL?
    @State private var errorMessage: String?

    private var filteredEntries: [AuditEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            guard filter.matches(entry) else { return false }
            guard !trimmed.isEmpty else { return true }
            let summary = entry.displayedSummary(hideBalances: privacy.hideBalances)
            let haystack = "\(entry.action.displayName) \(summary) \(entry.changedFields.joined(separator: " "))"
            return haystack.localizedStandardContains(trimmed)
        }
    }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(FilterKind.allCases) { item in
                            let isSelected = filter == item
                            Button {
                                filter = item
                            } label: {
                                Text(item.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isSelected ? theme.onAccent : .primary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(
                                        isSelected ? Color.financeAccent : Color.financeCard,
                                        in: Capsule()
                                    )
                                    .overlay {
                                        if !isSelected {
                                            Capsule().stroke(theme.border, lineWidth: 1)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityIdentifier("auditLog.filter.\(item.rawValue)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .accessibilityIdentifier("auditLog.filter")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))

            Section {
                if filteredEntries.isEmpty {
                    ContentUnavailableView(
                        entries.isEmpty ? "No audit history yet" : "No matching entries",
                        systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                        description: Text(entries.isEmpty
                            ? "Changes to transactions, accounts, loans, exchange rates and backups will appear here automatically."
                            : "Try another filter or search term.")
                    )
                    .listRowBackground(Color.financeCard)
                } else {
                    ForEach(Array(filteredEntries.prefix(visibleLimit).enumerated()), id: \.element.id) { index, entry in
                        auditRow(entry)
                            .accessibilityIdentifier("auditLog.entry.\(index)")
                            .listRowBackground(Color.financeCard)
                    }
                    if filteredEntries.count > visibleLimit {
                        Button("Load older entries") {
                            visibleLimit += 100
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowBackground(Color.financeCard)
                    }
                }
            } header: {
                Text("Entries (\(filteredEntries.count))")
            } footer: {
                Text("Audit entries are append-only and bundled inside ZIP backups. Amounts hide automatically when “Hide balances” is enabled; exported files include unmasked amounts.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Audit Log")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search history")
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        exportAuditLog()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Export Audit Log")
                    .accessibilityIdentifier("auditLog.export")
                }
            }
        }
        .onAppear { reload() }
        .sheet(item: $exportFile, onDismiss: {
            cleanupExportFile()
        }) { item in
            AuditShareSheet(url: item.url)
        }
        .alert("Couldn’t export audit log", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func auditRow(_ entry: AuditEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.action.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                Spacer(minLength: 8)
                Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(entry.displayedSummary(hideBalances: privacy.hideBalances))
                .font(.subheadline)
                .foregroundStyle(.primary)
            if !entry.changedFields.isEmpty {
                Text(entry.changedFields.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func reload() {
        entries = model.auditLog?.readEntries(limit: nil, entityID: nil) ?? []
    }

    private func cleanupExportFile() {
        if let url = lastExportedURL {
            try? FileManager.default.removeItem(at: url)
            lastExportedURL = nil
        }
    }

    private func exportAuditLog() {
        guard let data = model.auditLog?.snapshotBytes(), !data.isEmpty else { return }
        do {
            cleanupExportFile()
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bro-finance-exports", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("bro-finance-audit-log.jsonl")
            var options: Data.WritingOptions = .atomic
            #if os(iOS) && !targetEnvironment(simulator)
            options.insert(.completeFileProtection)
            #endif
            try data.write(to: url, options: options)
            lastExportedURL = url
            exportFile = ExportFile(url: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AuditShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
