import Application
import CryptoKit
import Domain
import Foundation

public enum AutoBackupTrigger: String, Codable, Sendable, CaseIterable {
    case scheduled
    case manual
    case beforeRestore
    case beforeClear
    case beforeReset
    case beforeMigration

    public var displayName: String {
        switch self {
        case .scheduled: "Auto backup"
        case .manual: "Manual snapshot"
        case .beforeRestore: "Before restore"
        case .beforeClear: "Before clear"
        case .beforeReset: "Before reset"
        case .beforeMigration: "Before v0.6.0 migration"
        }
    }

    public var isSafety: Bool {
        switch self {
        case .beforeRestore, .beforeClear, .beforeReset, .beforeMigration: true
        case .scheduled, .manual: false
        }
    }
}

public enum AutoBackupFormat: String, Codable, Sendable {
    case backupJSON
    case rawDocument
}

public struct AutoBackupSnapshot: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let trigger: AutoBackupTrigger
    public let format: AutoBackupFormat
    public let pinned: Bool
    public let sha256: String
    public let accountCount: Int
    public let purchaseCount: Int
    public let byteSize: Int64
    public let filename: String

    public init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        trigger: AutoBackupTrigger,
        format: AutoBackupFormat = .backupJSON,
        pinned: Bool = false,
        sha256: String,
        accountCount: Int,
        purchaseCount: Int,
        byteSize: Int64,
        filename: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.trigger = trigger
        self.format = format
        self.pinned = pinned
        self.sha256 = sha256
        self.accountCount = accountCount
        self.purchaseCount = purchaseCount
        self.byteSize = byteSize
        self.filename = filename
    }
}

public enum AutoBackupError: LocalizedError, Equatable, Sendable {
    case protectedDataUnavailable
    case snapshotMissing

    public var errorDescription: String? {
        switch self {
        case .protectedDataUnavailable:
            "Unlock your iPhone before running this operation so a safety backup can be saved first."
        case .snapshotMissing:
            "This backup snapshot is no longer available on disk."
        }
    }
}

public final class AutoBackupStore: @unchecked Sendable {
    private static let storeLock = NSLock()
    private static let safetyRingLimit = 5
    private static let preV3SyntheticID = UUID(uuid: (
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00,
        0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x06
    ))

    private let directoryURL: URL
    private let mirrorDirectoryURL: URL?
    private let preV3BackupURL: URL?
    private let canAccessProtectedData: @Sendable () -> Bool
    private var cachedPreV3: (size: Int, modifiedAt: Date, snapshot: AutoBackupSnapshot)?

    private var manifestURL: URL {
        directoryURL.appendingPathComponent("manifest.json", isDirectory: false)
    }

    public init(
        directoryURL: URL,
        mirrorDirectoryURL: URL? = nil,
        preV3BackupURL: URL? = nil,
        canAccessProtectedData: @escaping @Sendable () -> Bool = { true }
    ) {
        self.directoryURL = directoryURL
        self.mirrorDirectoryURL = mirrorDirectoryURL
        self.preV3BackupURL = preV3BackupURL
        self.canAccessProtectedData = canAccessProtectedData
    }

    /// Computes a deterministic SHA-256 hex digest of user-authored ledger state
    /// (excluding `exchangeRateHistory` and backup export timestamps so FX-only refreshes do not churn slots).
    public static func contentHash(for ledger: Ledger) throws -> String {
        let stripped = ledger.strippingExchangeRateHistory()
        let data = try LedgerBackup.exportJSON(
            stripped,
            appVersion: nil,
            exportedAt: Date(timeIntervalSince1970: 0),
            prettyPrinted: false
        )
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func dataHash(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func writeOptions() -> Data.WritingOptions {
        var options: Data.WritingOptions = .atomic
        #if os(iOS) && !targetEnvironment(simulator)
        options.insert(.completeFileProtection)
        #endif
        return options
    }

    public func listSnapshots() -> [AutoBackupSnapshot] {
        guard canAccessProtectedData() else { return [] }
        return Self.storeLock.withLock {
            var items = readManifestLocked()
            if let preV3 = makePreV3SyntheticSnapshotLocked() {
                items.append(preV3)
            }
            return items.sorted { $0.createdAt > $1.createdAt }
        }
    }

    @discardableResult
    public func createScheduledSnapshotIfChanged(
        ledger: Ledger,
        retentionCount: Int,
        mirrorToFiles: Bool = false,
        appVersion: String? = nil,
        now: Date = .now
    ) throws -> AutoBackupSnapshot? {
        guard canAccessProtectedData() else { return nil }
        let hash = try Self.contentHash(for: ledger)
        let payload = try LedgerBackup.exportJSON(ledger, appVersion: appVersion, exportedAt: now, prettyPrinted: false)

        return try Self.storeLock.withLock {
            var manifest = readManifestLocked()
            if let latest = manifest.sorted(by: { $0.createdAt > $1.createdAt }).first(where: { !$0.trigger.isSafety }),
               latest.sha256 == hash,
               FileManager.default.fileExists(atPath: fileURL(for: latest).path) {
                return nil
            }
            let snapshot = try writeSnapshotLocked(
                payload: payload,
                hash: hash,
                ledger: ledger,
                trigger: .scheduled,
                pinned: false,
                mirrorToFiles: mirrorToFiles,
                now: now
            )
            manifest.append(snapshot)
            manifest = pruneLocked(manifest, retentionCount: max(1, retentionCount), mirrorToFiles: mirrorToFiles)
            try writeManifestLocked(manifest)
            return snapshot
        }
    }

    @discardableResult
    public func createSnapshot(
        trigger: AutoBackupTrigger,
        ledger: Ledger,
        retentionCount: Int = 14,
        mirrorToFiles: Bool = false,
        appVersion: String? = nil,
        now: Date = .now
    ) throws -> AutoBackupSnapshot {
        guard canAccessProtectedData() else {
            throw AutoBackupError.protectedDataUnavailable
        }
        let hash = try Self.contentHash(for: ledger)
        let payload = try LedgerBackup.exportJSON(ledger, appVersion: appVersion, exportedAt: now, prettyPrinted: false)

        return try Self.storeLock.withLock {
            var manifest = readManifestLocked()
            let snapshot = try writeSnapshotLocked(
                payload: payload,
                hash: hash,
                ledger: ledger,
                trigger: trigger,
                pinned: trigger == .beforeMigration,
                mirrorToFiles: mirrorToFiles,
                now: now
            )
            manifest.append(snapshot)
            manifest = pruneLocked(manifest, retentionCount: max(1, retentionCount), mirrorToFiles: mirrorToFiles)
            try writeManifestLocked(manifest)
            return snapshot
        }
    }

    public func loadLedger(for snapshot: AutoBackupSnapshot) throws -> Ledger {
        guard canAccessProtectedData() else {
            throw AutoBackupError.protectedDataUnavailable
        }
        let data: Data = try Self.storeLock.withLock {
            let url = fileURL(for: snapshot)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw AutoBackupError.snapshotMissing
            }
            return try Data(contentsOf: url)
        }
        switch snapshot.format {
        case .backupJSON:
            return try LedgerBackup.parseJSON(data)
        case .rawDocument:
            return try LocalPurchaseStore.decodeDocument(data).ledger
        }
    }

    public func fileURL(for snapshot: AutoBackupSnapshot) -> URL {
        if snapshot.format == .rawDocument, let preV3BackupURL, snapshot.id == Self.preV3SyntheticID {
            return preV3BackupURL
        }
        return directoryURL.appendingPathComponent(snapshot.filename, isDirectory: false)
    }

    public func exportData(for snapshot: AutoBackupSnapshot) throws -> Data {
        let ledger = try loadLedger(for: snapshot)
        return try LedgerBackup.exportJSON(ledger, exportedAt: snapshot.createdAt, prettyPrinted: true)
    }

    public func deleteSnapshot(_ snapshot: AutoBackupSnapshot) throws {
        guard canAccessProtectedData() else {
            throw AutoBackupError.protectedDataUnavailable
        }
        try Self.storeLock.withLock {
            let fm = FileManager.default
            if snapshot.id == Self.preV3SyntheticID, let preV3BackupURL {
                if fm.fileExists(atPath: preV3BackupURL.path) {
                    try fm.removeItem(at: preV3BackupURL)
                }
                return
            }
            var manifest = readManifestLocked()
            manifest.removeAll { $0.id == snapshot.id }
            try? fm.removeItem(at: directoryURL.appendingPathComponent(snapshot.filename, isDirectory: false))
            if let mirrorDir = mirrorDirectoryURL {
                try? fm.removeItem(at: mirrorDir.appendingPathComponent(snapshot.filename, isDirectory: false))
            }
            try writeManifestLocked(manifest)
        }
    }

    public func deleteAllSnapshots(includePinnedMigration: Bool = false) throws {
        guard canAccessProtectedData() else {
            throw AutoBackupError.protectedDataUnavailable
        }
        try Self.storeLock.withLock {
            let fm = FileManager.default
            let manifest = readManifestLocked()
            var kept: [AutoBackupSnapshot] = []
            for item in manifest {
                if item.pinned && !includePinnedMigration {
                    kept.append(item)
                    continue
                }
                try? fm.removeItem(at: directoryURL.appendingPathComponent(item.filename, isDirectory: false))
                if let mirrorDir = mirrorDirectoryURL {
                    try? fm.removeItem(at: mirrorDir.appendingPathComponent(item.filename, isDirectory: false))
                }
            }
            if includePinnedMigration, let preV3BackupURL, fm.fileExists(atPath: preV3BackupURL.path) {
                try? fm.removeItem(at: preV3BackupURL)
            }
            try writeManifestLocked(kept)
        }
    }

    // MARK: - Private Locked Helpers

    private func writeSnapshotLocked(
        payload: Data,
        hash: String,
        ledger: Ledger,
        trigger: AutoBackupTrigger,
        pinned: Bool,
        mirrorToFiles: Bool,
        now: Date
    ) throws -> AutoBackupSnapshot {
        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let id = UUID()
        let stamp = Self.filenameStamp(now)
        let filename = "bro-finance-\(trigger.rawValue)-\(stamp)-\(id.uuidString.prefix(6).lowercased()).json"
        let dest = directoryURL.appendingPathComponent(filename, isDirectory: false)
        try payload.write(to: dest, options: Self.writeOptions())

        if mirrorToFiles, let mirrorDir = mirrorDirectoryURL {
            // Best-effort Files mirror: external deletions/errors never break private snapshots.
            if (try? fm.createDirectory(at: mirrorDir, withIntermediateDirectories: true)) != nil {
                let mirrorFile = mirrorDir.appendingPathComponent(filename, isDirectory: false)
                try? payload.write(to: mirrorFile, options: .atomic)
            }
        }

        return AutoBackupSnapshot(
            id: id,
            createdAt: now,
            trigger: trigger,
            format: .backupJSON,
            pinned: pinned,
            sha256: hash,
            accountCount: ledger.accounts.count,
            purchaseCount: ledger.purchases.count,
            byteSize: Int64(payload.count),
            filename: filename
        )
    }

    private func pruneLocked(
        _ manifest: [AutoBackupSnapshot],
        retentionCount: Int,
        mirrorToFiles: Bool
    ) -> [AutoBackupSnapshot] {
        let fm = FileManager.default
        let pinned = manifest.filter(\.pinned)
        let safety = manifest.filter { !$0.pinned && $0.trigger.isSafety }.sorted { $0.createdAt > $1.createdAt }
        let regular = manifest.filter { !$0.pinned && !$0.trigger.isSafety }.sorted { $0.createdAt > $1.createdAt }

        let keepSafety = Array(safety.prefix(Self.safetyRingLimit))
        let dropSafety = Array(safety.dropFirst(Self.safetyRingLimit))
        let keepRegular = Array(regular.prefix(retentionCount))
        let dropRegular = Array(regular.dropFirst(retentionCount))

        for dropped in dropSafety + dropRegular {
            try? fm.removeItem(at: directoryURL.appendingPathComponent(dropped.filename, isDirectory: false))
            if let mirrorDir = mirrorDirectoryURL {
                try? fm.removeItem(at: mirrorDir.appendingPathComponent(dropped.filename, isDirectory: false))
            }
        }
        _ = mirrorToFiles
        return (pinned + keepSafety + keepRegular).sorted { $0.createdAt > $1.createdAt }
    }

    private func readManifestLocked() -> [AutoBackupSnapshot] {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: manifestURL),
              let items = try? JSONDecoder().decode([AutoBackupSnapshot].self, from: data) else {
            return []
        }
        return items.filter { fm.fileExists(atPath: directoryURL.appendingPathComponent($0.filename).path) }
    }

    private func writeManifestLocked(_ manifest: [AutoBackupSnapshot]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: manifestURL, options: Self.writeOptions())
    }

    private func makePreV3SyntheticSnapshotLocked() -> AutoBackupSnapshot? {
        guard let preV3BackupURL,
              FileManager.default.fileExists(atPath: preV3BackupURL.path) else {
            cachedPreV3 = nil
            return nil
        }
        let values = try? preV3BackupURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = values?.fileSize ?? -1
        let modified = values?.contentModificationDate ?? .distantPast
        if let cached = cachedPreV3, cached.size == size, cached.modifiedAt == modified {
            return cached.snapshot
        }
        guard let data = try? Data(contentsOf: preV3BackupURL),
              let decoded = try? LocalPurchaseStore.decodeDocument(data) else {
            cachedPreV3 = nil
            return nil
        }
        let snapshot = AutoBackupSnapshot(
            id: Self.preV3SyntheticID,
            createdAt: modified == .distantPast ? .now : modified,
            trigger: .beforeMigration,
            format: .rawDocument,
            pinned: true,
            sha256: Self.dataHash(data),
            accountCount: decoded.ledger.accounts.count,
            purchaseCount: decoded.ledger.purchases.count,
            byteSize: Int64(data.count),
            filename: preV3BackupURL.lastPathComponent
        )
        cachedPreV3 = (size: data.count, modifiedAt: modified, snapshot: snapshot)
        return snapshot
    }

    private static func filenameStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
