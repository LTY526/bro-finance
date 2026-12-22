import Application
import Domain
import Foundation
import Infrastructure
import Observation

enum FXAutoSyncFrequency: String, CaseIterable, Identifiable, Sendable {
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

@MainActor
@Observable
final class FXSyncSettings {
    static let shared = FXSyncSettings()

    private let defaults: UserDefaults?
    private let frequencyKey = "fxAutoSyncFrequency"
    private let lastSyncedAtKey = "fxLastSyncedAt"

    var frequency: FXAutoSyncFrequency {
        didSet {
            defaults?.set(frequency.rawValue, forKey: frequencyKey)
        }
    }

    var lastSyncedAt: Date? {
        didSet {
            if let lastSyncedAt {
                defaults?.set(lastSyncedAt.timeIntervalSince1970, forKey: lastSyncedAtKey)
            } else {
                defaults?.removeObject(forKey: lastSyncedAtKey)
            }
        }
    }

    var isSyncing = false
    var lastSyncError: String?

    init(defaults: UserDefaults? = AppSessionRegistry.isRunningTests ? nil : .standard) {
        self.defaults = defaults
        let raw = defaults?.string(forKey: frequencyKey)
        // V6-D07: default to Off so zero outbound network requests occur until enabled.
        self.frequency = raw.flatMap(FXAutoSyncFrequency.init(rawValue:)) ?? .off
        if let defaults, defaults.object(forKey: lastSyncedAtKey) != nil {
            self.lastSyncedAt = Date(timeIntervalSince1970: defaults.double(forKey: lastSyncedAtKey))
        } else {
            self.lastSyncedAt = nil
        }
    }

    func isDue(now: Date = .now, isRunningTests: Bool = AppSessionRegistry.isRunningTests) -> Bool {
        guard !isRunningTests, let interval = frequency.intervalSeconds else { return false }
        guard let lastSyncedAt else { return true }
        return now.timeIntervalSince(lastSyncedAt) >= interval
    }

    func syncNow(
        into model: AppModel,
        urlSession: URLSession? = nil,
        now: Date = .now
    ) async {
        guard !isSyncing else { return }
        isSyncing = true
        lastSyncError = nil
        defer { isSyncing = false }
        do {
            _ = try await FXRateSyncService.sync(into: model, urlSession: urlSession, now: now)
            lastSyncedAt = now
        } catch {
            lastSyncError = error.localizedDescription
        }
    }

    func syncIfDue(
        into model: AppModel,
        urlSession: URLSession? = nil,
        now: Date = .now,
        isRunningTests: Bool = AppSessionRegistry.isRunningTests
    ) async {
        guard !isSyncing, isDue(now: now, isRunningTests: isRunningTests) else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            _ = try await FXRateSyncService.sync(into: model, urlSession: urlSession, now: now)
            lastSyncedAt = now
            lastSyncError = nil
        } catch {
            // Scheduled sync fails silently when offline or unavailable.
        }
    }
}
