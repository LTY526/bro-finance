import Application
import Domain
import Foundation

public final class AuditLogStore: AuditLogStoreProtocol, @unchecked Sendable {
    private static let processLock = NSLock()
    private static let maxBackupRotations = 5

    private let url: URL
    private let canAccessProtectedData: @Sendable () -> Bool

    public var fileURL: URL? { url }

    public init(
        url: URL,
        canAccessProtectedData: @escaping @Sendable () -> Bool = { true }
    ) {
        self.url = url
        self.canAccessProtectedData = canAccessProtectedData
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let seconds = date.timeIntervalSinceReferenceDate.rounded(.down)
            let whole = Date(timeIntervalSinceReferenceDate: seconds)
            let nanos = Int((date.timeIntervalSince(whole) * 1e9).rounded(.down))
            let stamp = String(whole.ISO8601Format().dropLast()) + String(format: ".%09dZ", nanos)
            var container = encoder.singleValueContainer()
            try container.encode(stamp)
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let stamp = try decoder.singleValueContainer().decode(String.self)
            if let dot = stamp.firstIndex(of: "."), stamp.hasSuffix("Z") {
                let digits = stamp[stamp.index(after: dot)...].dropLast()
                guard (1...9).contains(digits.count), digits.allSatisfy(\.isNumber),
                      let fraction = Double("0." + digits) else {
                    throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid timestamp"))
                }
                return try Date(String(stamp[..<dot]) + "Z", strategy: .iso8601).addingTimeInterval(fraction)
            }
            return try Date(stamp, strategy: .iso8601)
        }
        return decoder
    }

    public func append(_ entry: AuditEntry) throws {
        guard canAccessProtectedData() else { return }
        var line = try Self.makeEncoder().encode(entry)
        line.append(0x0A) // '\n'
        try Self.processLock.withLock {
            let fm = FileManager.default
            let dir = url.deletingLastPathComponent()
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: url.path) {
                var options: Data.WritingOptions = .atomic
                #if os(iOS) && !targetEnvironment(simulator)
                options.insert(.completeFileProtection)
                #endif
                try line.write(to: url, options: options)
                return
            }
            // Never cache a FileHandle so ZIP swaps or rotations never write to a stale descriptor.
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        }
    }

    public func readEntries(limit: Int?, entityID: UUID?) -> [AuditEntry] {
        guard canAccessProtectedData() else { return [] }
        let rawData: Data? = Self.processLock.withLock {
            try? Data(contentsOf: url)
        }
        guard let rawData, !rawData.isEmpty else { return [] }
        let decoder = Self.makeDecoder()
        let lines = rawData.split(separator: 0x0A, omittingEmptySubsequences: true)
        let entityNeedle = entityID.map { Data($0.uuidString.utf8) }
        var results: [AuditEntry] = []
        // Scan newest-first, pre-filtering raw bytes before JSON decoding when scoped to an entity.
        for slice in lines.reversed() {
            if let entityNeedle, slice.range(of: entityNeedle) == nil {
                continue
            }
            guard let entry = try? decoder.decode(AuditEntry.self, from: Data(slice)) else {
                continue
            }
            if let entityID, entry.entityID != entityID {
                continue
            }
            results.append(entry)
            if let limit, results.count >= limit {
                break
            }
        }
        return results
    }

    public func snapshotBytes() -> Data? {
        guard canAccessProtectedData() else { return nil }
        return Self.processLock.withLock {
            try? Data(contentsOf: url)
        }
    }

    @discardableResult
    public func rotateBackup(tag: String) throws -> URL? {
        guard canAccessProtectedData() else { return nil }
        let safeTag = tag.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let stamp = Self.fileStamp()
        let unique = String(UUID().uuidString.prefix(6)).lowercased()
        let backupName = "audit-log.\(stamp)-\(safeTag.isEmpty ? "backup" : safeTag)-\(unique).jsonl.bak"
        return try Self.processLock.withLock {
            let fm = FileManager.default
            guard fm.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  !data.isEmpty else {
                return nil
            }
            let dir = url.deletingLastPathComponent()
            let dest = dir.appendingPathComponent(backupName, isDirectory: false)
            var options: Data.WritingOptions = .atomic
            #if os(iOS) && !targetEnvironment(simulator)
            options.insert(.completeFileProtection)
            #endif
            try data.write(to: dest, options: options)
            Self.pruneRotatedBackups(in: dir)
            return dest
        }
    }

    public func reset(withInitialEntry entry: AuditEntry?) throws {
        guard canAccessProtectedData() else { return }
        var payload = Data()
        if let entry {
            payload = try Self.makeEncoder().encode(entry)
            payload.append(0x0A)
        }
        try Self.processLock.withLock {
            let fm = FileManager.default
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var options: Data.WritingOptions = .atomic
            #if os(iOS) && !targetEnvironment(simulator)
            options.insert(.completeFileProtection)
            #endif
            try payload.write(to: url, options: options)
        }
    }

    public func replaceContents(with data: Data?) throws {
        guard canAccessProtectedData() else { return }
        try Self.processLock.withLock {
            let fm = FileManager.default
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data, !data.isEmpty {
                var options: Data.WritingOptions = .atomic
                #if os(iOS) && !targetEnvironment(simulator)
                options.insert(.completeFileProtection)
                #endif
                try data.write(to: url, options: options)
            } else if fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
            }
        }
    }

    private static func fileStamp() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: .now)
    }

    private static func pruneRotatedBackups(in directory: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let backups = items.filter {
            $0.lastPathComponent.hasPrefix("audit-log.") && $0.lastPathComponent.hasSuffix(".jsonl.bak")
        }.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate > rDate
        }
        if backups.count > maxBackupRotations {
            for obsolete in backups.dropFirst(maxBackupRotations) {
                try? fm.removeItem(at: obsolete)
            }
        }
    }
}
