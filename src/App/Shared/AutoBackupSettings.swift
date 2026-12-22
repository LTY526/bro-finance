import Application
import Domain
import Foundation
import Infrastructure
import Observation
import UIKit

enum AutoBackupFrequency: String, CaseIterable, Identifiable, Sendable {
    case off
    case daily
    case weekly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: "Off"
        case .daily: "Daily"
        case .weekly: "Weekly"
        }
    }

    var intervalSeconds: TimeInterval? {
        switch self {
        case .off: nil
        case .daily: 24 * 60 * 60
        case .weekly: 7 * 24 * 60 * 60
        }
    }
}

enum AutoBackupRetention: Int, CaseIterable, Identifiable, Sendable {
    case last7 = 7
    case last14 = 14
    case last30 = 30

    var id: Int { rawValue }

    var displayName: String {
        "Last \(rawValue)"
    }
}

@MainActor
@Observable
final class AutoBackupSettings {
    static let shared = AutoBackupSettings()

    private let defaults: UserDefaults
    private let frequencyKey = "autoBackupFrequency"
    private let retentionKey = "autoBackupRetention"
    private let mirrorToFilesKey = "autoBackupMirrorToFiles"
    private let lastBackupAtKey = "autoBackupLastScheduledAt"

    var frequency: AutoBackupFrequency {
        didSet { defaults.set(frequency.rawValue, forKey: frequencyKey) }
    }

    var retention: AutoBackupRetention {
        didSet { defaults.set(retention.rawValue, forKey: retentionKey) }
    }

    var mirrorToFiles: Bool {
        didSet { defaults.set(mirrorToFiles, forKey: mirrorToFilesKey) }
    }

    var lastScheduledBackupAt: Date? {
        didSet {
            if let lastScheduledBackupAt {
                defaults.set(lastScheduledBackupAt.timeIntervalSince1970, forKey: lastBackupAtKey)
            } else {
                defaults.removeObject(forKey: lastBackupAtKey)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let rawFreq = defaults.string(forKey: frequencyKey)
        self.frequency = rawFreq.flatMap(AutoBackupFrequency.init(rawValue:)) ?? .daily
        let rawRet = defaults.integer(forKey: retentionKey)
        self.retention = AutoBackupRetention(rawValue: rawRet) ?? .last14
        self.mirrorToFiles = defaults.bool(forKey: mirrorToFilesKey)
        if defaults.object(forKey: lastBackupAtKey) != nil {
            self.lastScheduledBackupAt = Date(timeIntervalSince1970: defaults.double(forKey: lastBackupAtKey))
        } else {
            self.lastScheduledBackupAt = nil
        }
    }

    static func defaultPrivateDirectoryURL() -> URL {
        if let runID = ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] {
            let id = UUID(uuidString: runID) ?? UUID()
            return URL.temporaryDirectory.appending(path: "\(id)-AutoBackups", directoryHint: .isDirectory)
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return URL.temporaryDirectory.appending(path: "xctest-AutoBackups", directoryHint: .isDirectory)
        }
        return URL.applicationSupportDirectory.appending(path: "AutoBackups", directoryHint: .isDirectory)
    }

    static func defaultMirrorDirectoryURL() -> URL {
        if let runID = ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] {
            let id = UUID(uuidString: runID) ?? UUID()
            return URL.temporaryDirectory.appending(path: "\(id)-FilesAutoBackups", directoryHint: .isDirectory)
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return URL.temporaryDirectory.appending(path: "xctest-FilesAutoBackups", directoryHint: .isDirectory)
        }
        return URL.documentsDirectory.appending(path: "AutoBackups", directoryHint: .isDirectory)
    }

    func makeStore() -> AutoBackupStore {
        let preV3 = LocalPurchaseStore(url: AppSessionRegistry.ledgerURL).preV3BackupURL
        return AutoBackupStore(
            directoryURL: Self.defaultPrivateDirectoryURL(),
            mirrorDirectoryURL: Self.defaultMirrorDirectoryURL(),
            preV3BackupURL: preV3,
            canAccessProtectedData: {
                if Thread.isMainThread {
                    return MainActor.assumeIsolated { UIApplication.shared.isProtectedDataAvailable }
                }
                return DispatchQueue.main.sync {
                    MainActor.assumeIsolated { UIApplication.shared.isProtectedDataAvailable }
                }
            }
        )
    }

    func isDue(now: Date = .now, isRunningTests: Bool = AppSessionRegistry.isRunningTests) -> Bool {
        guard !isRunningTests, let interval = frequency.intervalSeconds else { return false }
        guard let lastScheduledBackupAt else { return true }
        return now.timeIntervalSince(lastScheduledBackupAt) >= interval
    }

    func runScheduledIfDue(
        ledger: Ledger,
        now: Date = .now,
        isRunningTests: Bool = AppSessionRegistry.isRunningTests
    ) {
        guard isDue(now: now, isRunningTests: isRunningTests) else { return }
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let store = makeStore()
        do {
            _ = try store.createScheduledSnapshotIfChanged(
                ledger: ledger,
                retentionCount: retention.rawValue,
                mirrorToFiles: mirrorToFiles,
                appVersion: version,
                now: now
            )
            lastScheduledBackupAt = now
        } catch {
            // Scheduled backup is best-effort and never interrupts app usage.
        }
    }

    func runInBackground(ledger: Ledger) {
        guard isDue() else { return }
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        var taskID: UIBackgroundTaskIdentifier = .invalid
        taskID = UIApplication.shared.beginBackgroundTask(withName: "AutoBackup") {
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
        defer {
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
        runScheduledIfDue(ledger: ledger)
    }

    /// Fail-closed pre-destructive wrapper: writes a labeled safety snapshot first and aborts
    /// the destructive operation if the safety snapshot cannot be written.
    func performDestructive(
        trigger: AutoBackupTrigger,
        model: AppModel,
        operation: () throws -> Void
    ) throws {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let store = makeStore()
        _ = try store.createSnapshot(
            trigger: trigger,
            ledger: model.ledger,
            retentionCount: retention.rawValue,
            mirrorToFiles: mirrorToFiles,
            appVersion: version
        )
        try? model.auditLog?.rotateBackup(tag: trigger.rawValue)
        try operation()
    }
}
