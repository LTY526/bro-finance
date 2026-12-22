import Application
import Domain
import Foundation

public enum LedgerBackupError: LocalizedError, Equatable, Sendable {
    case unsupportedVersion(Int)
    case unreadable
    case invalidLedger(String)
    case invalidArchive(String)
    case archiveSecurityViolation(String)
    case archiveLimitExceeded(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): "Backup version \(version) is not supported."
        case .unreadable: "Choose a readable bro-finance ZIP, JSON, or Money Manager (.mmbak) backup."
        case .invalidLedger(let reason): "Invalid backup: \(reason)"
        case .invalidArchive(let reason): "Invalid backup archive: \(reason)"
        case .archiveSecurityViolation(let reason): "Backup archive rejected: \(reason)"
        case .archiveLimitExceeded(let reason): reason
        }
    }
}

public enum LedgerBackupFormat: String, Sendable, Equatable {
    case zip
    case json
    case mmbak
}

public struct PreparedLedgerRestore: Sendable, Equatable {
    public let format: LedgerBackupFormat
    public let ledger: Ledger
    public let stagingDirectory: URL?
    public let bundledReceiptCount: Int

    public var referencedReceiptCount: Int {
        ledger.purchases.reduce(0) { $0 + $1.receipts.count }
    }

    public var missingReceiptCount: Int {
        max(0, referencedReceiptCount - bundledReceiptCount)
    }

    public init(
        format: LedgerBackupFormat,
        ledger: Ledger,
        stagingDirectory: URL?,
        bundledReceiptCount: Int
    ) {
        self.format = format
        self.ledger = ledger
        self.stagingDirectory = stagingDirectory
        self.bundledReceiptCount = bundledReceiptCount
    }

    /// Removes any temporary staging directory created during restore preparation. Safe to call multiple times.
    public func cleanup() {
        guard let stagingDirectory else { return }
        try? FileManager.default.removeItem(at: stagingDirectory)
    }

    public func confirmationMessage() -> String {
        let counts = Self.entityCountsText(
            ledger: ledger,
            format: format,
            bundledReceiptCount: bundledReceiptCount
        )
        switch format {
        case .zip:
            return "The ZIP backup contains \(counts). It will replace all current ledger data, audit log history and receipt files."
        case .json:
            return "The JSON backup contains \(counts). It will replace all current ledger data without changing existing receipt files."
        case .mmbak:
            return "The Money Manager backup contains \(counts). It will replace all current ledger data without changing existing receipt files."
        }
    }

    public func restoredSummaryMessage() -> String {
        let counts = Self.entityCountsText(
            ledger: ledger,
            format: format,
            bundledReceiptCount: bundledReceiptCount
        )
        return "Restored \(counts)."
    }

    private static func entityCountsText(
        ledger: Ledger,
        format: LedgerBackupFormat,
        bundledReceiptCount: Int
    ) -> String {
        let receiptCount = format == .zip
            ? bundledReceiptCount
            : ledger.purchases.reduce(0) { $0 + $1.receipts.count }
        let receiptLabel = format == .zip
            ? plural(receiptCount, singular: "receipt")
            : plural(receiptCount, singular: "receipt reference")
        let parts = [
            plural(ledger.accounts.count, singular: "account"),
            plural(ledger.purchases.count, singular: "transaction"),
            plural(ledger.savingsGoals.count, singular: "savings goal"),
            plural(ledger.investmentValuations.count, singular: "valuation"),
            plural(ledger.budgets.count, singular: "budget"),
            plural(ledger.schedules.count, singular: "schedule"),
            receiptLabel
        ]
        guard parts.count > 1 else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + (parts.last ?? "")
    }

    private static func plural(_ count: Int, singular: String) -> String {
        "\(count) \(singular)\(count == 1 ? "" : "s")"
    }
}

public struct LedgerBackup: Codable, Sendable {
    private struct Header: Decodable { let schemaVersion: Int }

    public static let currentVersion = 3
    public static let supportedVersions = 1...3
    public static let maxJSONBytes: Int64 = 64 * 1024 * 1024

    private static let storeOnlyExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "gif"
    ]

    let schemaVersion: Int
    let exportedAt: Date
    let appVersion: String?
    let ledger: Ledger

    private static func validate(_ ledger: Ledger) throws {
        do { try ledger.validate() }
        catch { throw LedgerBackupError.invalidLedger(error.localizedDescription) }
    }

    // MARK: - JSON Export & Parse

    public static func exportJSON(
        _ ledger: Ledger,
        appVersion: String? = nil,
        exportedAt: Date = .now,
        prettyPrinted: Bool = true
    ) throws -> Data {
        try validate(ledger)
        let encoder = JSONEncoder()
        encoder.outputFormatting = prettyPrinted ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        // Foundation's .iso8601 strategy discards subsecond transaction timestamps.
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let seconds = date.timeIntervalSinceReferenceDate.rounded(.down)
            let whole = Date(timeIntervalSinceReferenceDate: seconds)
            let nanos = Int((date.timeIntervalSince(whole) * 1e9).rounded(.down))
            let stamp = String(whole.ISO8601Format().dropLast()) + String(format: ".%09dZ", nanos)
            var container = encoder.singleValueContainer()
            try container.encode(stamp)
        }
        return try encoder.encode(Self(
            schemaVersion: currentVersion,
            exportedAt: exportedAt,
            appVersion: appVersion,
            ledger: ledger
        ))
    }

    public static func parseJSON(_ data: Data) throws -> Ledger {
        guard Int64(data.count) <= maxJSONBytes else {
            throw LedgerBackupError.archiveLimitExceeded("Backup JSON exceeds the maximum allowed size (64 MB).")
        }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else {
            throw LedgerBackupError.unreadable
        }
        guard supportedVersions.contains(header.schemaVersion) else {
            throw LedgerBackupError.unsupportedVersion(header.schemaVersion)
        }
        decoder.dateDecodingStrategy = .custom { decoder in
            let stamp = try decoder.singleValueContainer().decode(String.self)
            if let dot = stamp.firstIndex(of: "."), stamp.hasSuffix("Z") {
                let digits = stamp[stamp.index(after: dot)...].dropLast()
                guard (1...9).contains(digits.count), digits.allSatisfy(\.isNumber),
                      let fraction = Double("0." + digits) else {
                    throw LedgerBackupError.unreadable
                }
                return try Date(String(stamp[..<dot]) + "Z", strategy: .iso8601).addingTimeInterval(fraction)
            }
            return try Date(stamp, strategy: .iso8601)
        }
        guard let backup = try? decoder.decode(Self.self, from: data) else {
            throw LedgerBackupError.unreadable
        }
        var ledger = backup.ledger
        if backup.schemaVersion <= 2 {
            ledger.migrateFromLegacyV2IfNeeded(sourceVersion: backup.schemaVersion)
        }
        try validate(ledger)
        return ledger
    }

    // MARK: - ZIP Bundle Export

    public static func exportZIP(
        _ ledger: Ledger,
        receiptsRootDirectory: URL,
        to destinationURL: URL,
        auditLogData: Data? = nil,
        appVersion: String? = nil,
        exportedAt: Date = .now
    ) throws {
        let jsonData = try exportJSON(ledger, appVersion: appVersion, exportedAt: exportedAt)
        var entries: [ZipWriteEntry] = [
            ZipWriteEntry(
                path: "ledger.json",
                source: .data(jsonData),
                compression: .deflate,
                modifiedAt: exportedAt
            )
        ]
        if let auditLogData, !auditLogData.isEmpty {
            entries.append(ZipWriteEntry(
                path: "audit-log.jsonl",
                source: .data(auditLogData),
                compression: .deflate,
                modifiedAt: exportedAt
            ))
        }

        let resolvedRoot = receiptsRootDirectory.standardizedFileURL
        let rootPrefix = resolvedRoot.path.hasSuffix("/") ? resolvedRoot.path : resolvedRoot.path + "/"
        let fm = FileManager.default

        let uniquePaths = Set(ledger.purchases.flatMap(\.receipts).map(\.relativePath)).sorted()
        for relativePath in uniquePaths {
            guard ReceiptAttachment.isValidRelativePath(relativePath) else { continue }
            let fileURL = resolvedRoot.appendingPathComponent(relativePath, isDirectory: false).standardizedFileURL
            guard fileURL.path.hasPrefix(rootPrefix) else { continue }
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  fm.fileExists(atPath: fileURL.path) else {
                // Gracefully skip receipts deleted externally in Files app.
                continue
            }
            let ext = fileURL.pathExtension.lowercased()
            let compression: ZipCompressionMethod = storeOnlyExtensions.contains(ext) ? .store : .deflate
            entries.append(ZipWriteEntry(
                path: relativePath,
                source: .file(fileURL),
                compression: compression,
                modifiedAt: exportedAt
            ))
        }

        do {
            try ZipArchive.write(entries: entries, to: destinationURL)
        } catch let error as ZipArchiveError {
            throw mapArchiveError(error)
        }
    }

    // MARK: - Staged Restore (Auto-Detect ZIP, SQLite .mmbak, or JSON)

    public static func prepareRestore(
        from fileURL: URL,
        stagingParentDirectory: URL = FileManager.default.temporaryDirectory,
        limits: ZipLimits = .default
    ) throws -> PreparedLedgerRestore {
        let isZIP: Bool
        let isSQLite: Bool
        do {
            isZIP = try ZipArchive.hasZIPMagicBytes(at: fileURL)
            isSQLite = isZIP ? false : try MoneyManagerImporter.hasSQLiteMagicBytes(at: fileURL)
        } catch {
            throw LedgerBackupError.unreadable
        }

        if isZIP {
            return try prepareZIPRestore(
                from: fileURL,
                stagingParentDirectory: stagingParentDirectory,
                limits: limits
            )
        } else if isSQLite {
            let ledger = try MoneyManagerImporter.importBackup(from: fileURL)
            return PreparedLedgerRestore(
                format: .mmbak,
                ledger: ledger,
                stagingDirectory: nil,
                bundledReceiptCount: 0
            )
        } else {
            return try prepareJSONRestore(from: fileURL)
        }
    }

    private static func prepareJSONRestore(from fileURL: URL) throws -> PreparedLedgerRestore {
        if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize),
           Int64(size) > maxJSONBytes {
            throw LedgerBackupError.archiveLimitExceeded("Backup JSON exceeds the maximum allowed size (64 MB).")
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw LedgerBackupError.unreadable
        }
        let ledger = try parseJSON(data)
        return PreparedLedgerRestore(
            format: .json,
            ledger: ledger,
            stagingDirectory: nil,
            bundledReceiptCount: 0
        )
    }

    private static func prepareZIPRestore(
        from fileURL: URL,
        stagingParentDirectory: URL,
        limits: ZipLimits
    ) throws -> PreparedLedgerRestore {
        let fm = FileManager.default
        let stagingDir = stagingParentDirectory
            .appendingPathComponent("bro-finance-restore-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL

        do {
            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let extractedPaths = try ZipArchive.extract(
                from: fileURL,
                to: stagingDir,
                limits: limits,
                disposition: Self.archiveEntryDisposition(path:isDirectory:)
            )

            let ledgerURL = stagingDir.appendingPathComponent("ledger.json", isDirectory: false)
            guard fm.fileExists(atPath: ledgerURL.path) else {
                throw LedgerBackupError.invalidArchive("Backup archive is missing ledger.json.")
            }
            if let size = (try? ledgerURL.resourceValues(forKeys: [.fileSizeKey]).fileSize),
               Int64(size) > maxJSONBytes {
                throw LedgerBackupError.archiveLimitExceeded("Backup ledger.json exceeds the maximum allowed size (64 MB).")
            }

            let ledgerData = try Data(contentsOf: ledgerURL)
            let ledger = try parseJSON(ledgerData)

            let extractedSet = Set(extractedPaths)
            let bundledReceiptCount = ledger.purchases
                .flatMap(\.receipts)
                .filter { extractedSet.contains($0.relativePath) }
                .count

            return PreparedLedgerRestore(
                format: .zip,
                ledger: ledger,
                stagingDirectory: stagingDir,
                bundledReceiptCount: bundledReceiptCount
            )
        } catch let error as LedgerBackupError {
            try? fm.removeItem(at: stagingDir)
            throw error
        } catch let error as ZipArchiveError {
            try? fm.removeItem(at: stagingDir)
            throw mapArchiveError(error)
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw LedgerBackupError.invalidArchive(error.localizedDescription)
        }
    }

    private static func archiveEntryDisposition(path: String, isDirectory: Bool) -> ZipEntryDisposition {
        // Always reject traversal / control characters even inside metadata prefixes.
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\\"),
              !path.contains("\0") else {
            return .reject(path)
        }
        let trimmed = isDirectory ? String(path.dropLast()) : path
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        for component in components {
            if component.isEmpty || component == "." || component == ".." {
                return .reject(path)
            }
        }

        // Safely ignore macOS Finder / Files metadata entries.
        if components.first == "__MACOSX" || components.last == ".DS_Store" {
            return .skip
        }

        if path == "ledger.json" || path == "audit-log.jsonl" {
            return isDirectory ? .reject(path) : .extract
        }

        if isDirectory {
            if components.first == "Receipts" {
                return .extract
            }
            return .reject(path)
        }

        if ReceiptAttachment.isValidRelativePath(path) {
            return .extract
        }
        return .reject(path)
    }

    public static func applyRestore(
        _ prepared: PreparedLedgerRestore,
        into session: LedgerSession,
        receiptsRootDirectory: URL,
        auditLogStore: AuditLogStore? = nil
    ) throws {
        try validate(prepared.ledger)

        switch prepared.format {
        case .json, .mmbak:
            let restoreEntry = AuditEntry(
                action: .backupRestored,
                entityKind: "ledger",
                summary: "Restored \(prepared.format.rawValue.uppercased()) backup (\(prepared.ledger.accounts.count) accounts, \(prepared.ledger.purchases.count) transactions)"
            )
            try session.replaceLedger(prepared.ledger, auditEntry: restoreEntry)
            prepared.cleanup()
        case .zip:
            try applyZIPRestore(
                prepared,
                into: session,
                receiptsRootDirectory: receiptsRootDirectory,
                auditLogStore: auditLogStore
            )
        }
    }

    private static func applyZIPRestore(
        _ prepared: PreparedLedgerRestore,
        into session: LedgerSession,
        receiptsRootDirectory: URL,
        auditLogStore: AuditLogStore? = nil
    ) throws {
        guard let stagingDir = prepared.stagingDirectory else {
            throw LedgerBackupError.invalidArchive("Restore staging directory is missing.")
        }

        let fm = FileManager.default
        guard fm.fileExists(atPath: stagingDir.path) else {
            throw LedgerBackupError.invalidArchive("Restore staging directory is no longer available.")
        }

        let resolvedRoot = receiptsRootDirectory.standardizedFileURL
        try fm.createDirectory(at: resolvedRoot, withIntermediateDirectories: true)

        let liveReceiptsDir = resolvedRoot.appendingPathComponent("Receipts", isDirectory: true)
        let stagedReceiptsDir = stagingDir.appendingPathComponent("Receipts", isDirectory: true)
        let stagedAuditURL = stagingDir.appendingPathComponent("audit-log.jsonl", isDirectory: false)
        let token = UUID().uuidString
        let incomingReceiptsDir = resolvedRoot.appendingPathComponent(".Receipts-incoming-\(token)", isDirectory: true)
        let backupReceiptsDir = resolvedRoot.appendingPathComponent(".Receipts-backup-\(token)", isDirectory: true)

        let hasStagedReceipts = fm.fileExists(atPath: stagedReceiptsDir.path)
        let stagedAuditData: Data? = fm.fileExists(atPath: stagedAuditURL.path) ? (try? Data(contentsOf: stagedAuditURL)) : nil
        let previousAuditData = auditLogStore?.snapshotBytes()
        var movedLiveToBackup = false
        var installedIncoming = false
        var swappedAuditLog = false

        do {
            if hasStagedReceipts {
                try fm.copyItem(at: stagedReceiptsDir, to: incomingReceiptsDir)
            }

            if fm.fileExists(atPath: liveReceiptsDir.path) {
                try fm.moveItem(at: liveReceiptsDir, to: backupReceiptsDir)
                movedLiveToBackup = true
            }

            if hasStagedReceipts {
                try fm.moveItem(at: incomingReceiptsDir, to: liveReceiptsDir)
                installedIncoming = true
            }

            if let auditLogStore {
                try? auditLogStore.rotateBackup(tag: "before-zip-restore")
                try auditLogStore.replaceContents(with: stagedAuditData)
                swappedAuditLog = true
            }

            let restoreEntry = AuditEntry(
                action: .backupRestored,
                entityKind: "ledger",
                summary: "Restored ZIP backup (\(prepared.ledger.accounts.count) accounts, \(prepared.ledger.purchases.count) transactions)"
            )
            try session.replaceLedger(prepared.ledger, auditEntry: restoreEntry)

            // Commit succeeded: remove rollback backup and staging directory.
            if movedLiveToBackup {
                try? fm.removeItem(at: backupReceiptsDir)
            }
            prepared.cleanup()
        } catch {
            // Rollback live Receipts directory and audit log to their exact pre-restore state.
            if swappedAuditLog, let auditLogStore {
                try? auditLogStore.replaceContents(with: previousAuditData)
            }
            if installedIncoming, fm.fileExists(atPath: liveReceiptsDir.path) {
                try? fm.removeItem(at: liveReceiptsDir)
            }
            if movedLiveToBackup, fm.fileExists(atPath: backupReceiptsDir.path) {
                if fm.fileExists(atPath: liveReceiptsDir.path) {
                    try? fm.removeItem(at: liveReceiptsDir)
                }
                try? fm.moveItem(at: backupReceiptsDir, to: liveReceiptsDir)
            }
            if fm.fileExists(atPath: incomingReceiptsDir.path) {
                try? fm.removeItem(at: incomingReceiptsDir)
            }
            throw error
        }
    }

    /// Restores a plain JSON backup payload directly into `session`.
    public static func restore(data: Data, into session: LedgerSession) throws {
        try session.replaceLedger(parseJSON(data))
    }

    /// Auto-detects ZIP, Money Manager (.mmbak), or JSON at `fileURL`, validates, and atomically restores into `session` and `receiptsRootDirectory`.
    @discardableResult
    public static func restore(
        from fileURL: URL,
        into session: LedgerSession,
        receiptsRootDirectory: URL,
        limits: ZipLimits = .default
    ) throws -> PreparedLedgerRestore {
        let prepared = try prepareRestore(from: fileURL, limits: limits)
        do {
            try applyRestore(
                prepared,
                into: session,
                receiptsRootDirectory: receiptsRootDirectory,
                auditLogStore: session.auditLog as? AuditLogStore
            )
            return prepared
        } catch {
            prepared.cleanup()
            throw error
        }
    }

    private static func mapArchiveError(_ error: ZipArchiveError) -> LedgerBackupError {
        switch error {
        case .symlinkNotAllowed(let path):
            .archiveSecurityViolation("Symbolic links are not allowed (\(path)).")
        case .unsafePath(let path):
            .archiveSecurityViolation("Disallowed path in archive (\(path)).")
        case .entryLimitExceeded, .sizeLimitExceeded:
            .archiveLimitExceeded(error.localizedDescription)
        case .duplicateEntry(let path):
            .invalidArchive("Duplicate entry '\(path)'.")
        case .invalidArchive(let reason):
            .invalidArchive(reason)
        case .unsupportedCompression(let method):
            .invalidArchive("Unsupported compression method (\(method)).")
        case .encryptedArchiveUnsupported:
            .invalidArchive("Encrypted ZIP archives are not supported.")
        case .checksumMismatch(let path):
            .invalidArchive("Corrupt entry '\(path)' (checksum mismatch).")
        case .ioError(let reason):
            .invalidArchive(reason)
        }
    }

    // MARK: - Filenames & CSV Export

    private static func day(_ date: Date) -> String {
        date.ISO8601Format(.iso8601.year().month().day())
    }

    public static func backupFilename(date: Date = .now) -> String { "bro-finance-backup-\(day(date)).zip" }
    public static func csvFilename(date: Date = .now) -> String { "bro-finance-transactions-\(day(date)).csv" }

    private static func amount(_ cents: Int64) -> String {
        let magnitude = cents.magnitude
        return (cents < 0 ? "-" : "") + "\(magnitude / 100)." + String(format: "%02d", Int(magnitude % 100))
    }

    private static func escape(_ value: String) -> String {
        guard value.rangeOfCharacter(from: CharacterSet(charactersIn: ",\"\r\n")) != nil else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func exportCSV(_ ledger: Ledger) -> String {
        var csv = "date,kind,title,category,account,currency,amount,original_currency,original_amount,exchange_rate,destination_account,destination_amount,net_cost,tags\r\n"
        let accounts = Dictionary(ledger.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in ledger.purchases.sorted(by: { $0.date > $1.date }) {
            let account = accounts[item.accountID]
            let destination = item.destinationAccountID.flatMap { accounts[$0] }
            let fields: [String] = [
                day(item.date), item.kind.rawValue, item.title, item.category,
                account?.name ?? "", account?.currencyCode ?? ledger.currencyCode, amount(item.total),
                item.originalCurrency ?? "", item.originalTotal.map(amount) ?? "",
                item.exchangeRate.map { String($0) } ?? "",
                destination.map { "\($0.name) (\($0.currencyCode))" } ?? "",
                destination == nil ? "" : amount(item.destinationTotal ?? item.total),
                item.kind == .expense ? amount(item.netCost) : "", item.tags.joined(separator: ";")
            ]
            csv += fields.map(escape).joined(separator: ",") + "\r\n"
        }
        return csv
    }
}
