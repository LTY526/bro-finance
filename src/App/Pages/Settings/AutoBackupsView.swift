import Application
import Domain
import Foundation
import Infrastructure
import SwiftUI

struct AutoBackupsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AutoBackupSettings.self) private var settings

    @State private var snapshots: [AutoBackupSnapshot] = []
    @State private var pendingRestore: AutoBackupSnapshot?
    @State private var pendingDeletePinned: AutoBackupSnapshot?
    @State private var confirmingDeleteAll = false
    @State private var exportItem: ExportItem?
    @State private var lastExportedURL: URL?
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    private struct ExportItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        List {
            Section {
                Picker("Frequency", selection: Bindable(settings).frequency) {
                    ForEach(AutoBackupFrequency.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .accessibilityIdentifier("settings.autoBackups.frequency")

                Picker("Retention", selection: Bindable(settings).retention) {
                    ForEach(AutoBackupRetention.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .accessibilityIdentifier("settings.autoBackups.retention")

                Toggle("Also mirror to Files", isOn: Bindable(settings).mirrorToFiles)
                    .accessibilityIdentifier("settings.autoBackups.mirrorToFiles")

                Button {
                    createManualBackup()
                } label: {
                    Label("Back up now", systemImage: "arrow.clockwise.icloud")
                }
                .accessibilityIdentifier("autoBackups.backupNow")
            } header: {
                Text("Schedule")
            } footer: {
                Text("Snapshots run automatically on app launch and backgrounding when your ledger changes (excluding receipt photos). Private copies stay inside app storage with iOS Data Protection. Enabling “Also mirror to Files” writes unencrypted JSON copies to Files → On My iPhone → bro-finance/AutoBackups, which are included in iOS device backups.")
            }
            .listRowBackground(Color.financeCard)

            Section {
                if snapshots.isEmpty {
                    ContentUnavailableView(
                        "No snapshots yet",
                        systemImage: "externaldrive.badge.timemachine",
                        description: Text("Tap “Back up now” or keep Daily backups enabled to save local recovery points.")
                    )
                    .listRowBackground(Color.financeCard)
                } else {
                    ForEach(Array(snapshots.enumerated()), id: \.element.id) { index, snapshot in
                        Button {
                            pendingRestore = snapshot
                        } label: {
                            snapshotRow(snapshot)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("autoBackups.snapshot.\(index)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                if snapshot.pinned {
                                    pendingDeletePinned = snapshot
                                } else {
                                    deleteSnapshot(snapshot)
                                }
                            }
                            Button("Export", systemImage: "square.and.arrow.up") {
                                exportSnapshot(snapshot)
                            }
                            .tint(Color.financeAccent)
                        }
                        .listRowBackground(Color.financeCard)
                    }
                }
            } header: {
                Text("Saved Snapshots (\(snapshots.count))")
            } footer: {
                if !snapshots.isEmpty {
                    Text("Tap any snapshot to restore your ledger to that point. Swipe left to export or delete. Pre-destructive safety snapshots and any pre-v0.6.0 migration copy are protected from routine rotation.")
                }
            }

            if snapshots.contains(where: { !$0.pinned }) {
                Section {
                    Button("Delete all auto-backups", role: .destructive) {
                        confirmingDeleteAll = true
                    }
                    .accessibilityIdentifier("autoBackups.deleteAll")
                }
                .listRowBackground(Color.financeCard)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Auto Backups")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reloadSnapshots() }
        .sheet(item: $exportItem, onDismiss: {
            cleanupExportFile()
        }) { item in
            SnapshotShareSheet(url: item.url)
        }
        .alert("Restore this snapshot?", isPresented: Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        ), presenting: pendingRestore) { snapshot in
            Button("Restore", role: .destructive) {
                restoreSnapshot(snapshot)
            }
            .accessibilityIdentifier("autoBackups.restoreConfirm")
            Button("Cancel", role: .cancel) {}
        } message: { snapshot in
            Text("Restore \(snapshot.trigger.displayName) from \(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened)) (\(snapshot.accountCount) accounts, \(snapshot.purchaseCount) transactions)? A “Before restore” safety snapshot of your current ledger will be saved first. Receipt photos are not included in auto-backup snapshots.")
        }
        .alert("Delete permanent migration copy?", isPresented: Binding(
            get: { pendingDeletePinned != nil },
            set: { if !$0 { pendingDeletePinned = nil } }
        ), presenting: pendingDeletePinned) { snapshot in
            Button("Delete permanently", role: .destructive) {
                deleteSnapshot(snapshot)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This is the original v0.5.0 ledger file saved before upgrading to v0.6.0. Once deleted, it cannot be recovered.")
        }
        .alert("Delete all auto-backups?", isPresented: $confirmingDeleteAll) {
            Button("Delete all", role: .destructive) {
                do {
                    try settings.makeStore().deleteAllSnapshots(includePinnedMigration: false)
                    reloadSnapshots()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .accessibilityIdentifier("autoBackups.deleteAllConfirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Delete all scheduled, manual and safety snapshots from this device (and any Files mirror copies). Any pinned pre-v0.6.0 migration copy is kept unless deleted individually.")
        }
        .alert("Snapshot restored", isPresented: Binding(
            get: { statusMessage != nil },
            set: { if !$0 { statusMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(statusMessage ?? "")
        }
        .alert("Couldn’t complete backup action", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func snapshotRow(_ snapshot: AutoBackupSnapshot) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(snapshot.trigger.displayName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    if snapshot.pinned {
                        Text("Pinned")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.financeAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.financeAccent.opacity(0.14), in: Capsule())
                    } else if snapshot.trigger.isSafety {
                        Text("Safety")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }
                Text("\(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(snapshot.accountCount) accounts · \(snapshot.purchaseCount) txns")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(ByteCountFormatter.string(fromByteCount: snapshot.byteSize, countStyle: .file))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    private func reloadSnapshots() {
        snapshots = settings.makeStore().listSnapshots()
    }

    private func createManualBackup() {
        do {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            _ = try settings.makeStore().createSnapshot(
                trigger: .manual,
                ledger: model.ledger,
                retentionCount: settings.retention.rawValue,
                mirrorToFiles: settings.mirrorToFiles,
                appVersion: version
            )
            reloadSnapshots()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreSnapshot(_ snapshot: AutoBackupSnapshot) {
        do {
            let store = settings.makeStore()
            let restored = try store.loadLedger(for: snapshot)
            try settings.performDestructive(trigger: .beforeRestore, model: model) {
                let entry = AuditEntry(
                    action: .backupRestored,
                    entityKind: "ledger",
                    summary: "Restored \(snapshot.trigger.displayName) snapshot (\(restored.accounts.count) accounts, \(restored.purchases.count) transactions)"
                )
                try model.replaceLedger(restored, auditEntry: entry)
            }
            reloadSnapshots()
            statusMessage = "Restored \(restored.accounts.count) accounts and \(restored.purchases.count) transactions."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteSnapshot(_ snapshot: AutoBackupSnapshot) {
        do {
            try settings.makeStore().deleteSnapshot(snapshot)
            reloadSnapshots()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cleanupExportFile() {
        if let url = lastExportedURL {
            try? FileManager.default.removeItem(at: url)
            lastExportedURL = nil
        }
    }

    private func exportSnapshot(_ snapshot: AutoBackupSnapshot) {
        do {
            cleanupExportFile()
            let data = try settings.makeStore().exportData(for: snapshot)
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bro-finance-exports", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(snapshot.filename.hasSuffix(".json") ? snapshot.filename : "\(snapshot.filename).json")
            var options: Data.WritingOptions = .atomic
            #if os(iOS) && !targetEnvironment(simulator)
            options.insert(.completeFileProtection)
            #endif
            try data.write(to: url, options: options)
            lastExportedURL = url
            exportItem = ExportItem(url: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct SnapshotShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
