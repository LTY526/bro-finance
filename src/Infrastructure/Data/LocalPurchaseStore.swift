import Application
import Domain
import Foundation

public enum LedgerFileError: LocalizedError, Equatable {
    case unsupportedVersion(Int)
    case unreadable
    case changed

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): "This version of bro-finance cannot open ledger format \(version)."
        case .unreadable: "The ledger could not be read. Your original file is unchanged."
        case .changed: "The ledger changed on disk. Reopen the app before saving."
        }
    }
}

public final class LocalPurchaseStore: PurchaseStore {
    private struct Document: Codable {
        static let currentVersion = 3
        static let supportedVersions = 1...3

        let version: Int
        let ledger: Ledger

        init(_ ledger: Ledger) {
            version = Self.currentVersion
            self.ledger = ledger
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            version = try fields.decode(Int.self, forKey: .version)
            guard Self.supportedVersions.contains(version) else {
                throw LedgerFileError.unsupportedVersion(version)
            }
            ledger = try fields.decode(Ledger.self, forKey: .ledger)
        }
    }

    private let url: URL
    private var lastRead: Data?
    private var lastReadVersion: Int?

    public init(url: URL) {
        self.url = url
    }

    /// Permanent pre-v3 raw copy sibling URL (e.g. `ledger.pre-v3.json` beside `ledger.json`).
    public var preV3BackupURL: URL {
        let stem = url.deletingPathExtension().lastPathComponent
        return url.deletingLastPathComponent().appendingPathComponent("\(stem).pre-v3.json")
    }

    public static func decodeDocument(_ data: Data, upgradeDate: Date = .now) throws -> (ledger: Ledger, version: Int) {
        do {
            let document = try JSONDecoder().decode(Document.self, from: data)
            var ledger = document.ledger
            if document.version <= 2 {
                ledger.migrateFromLegacyV2IfNeeded(sourceVersion: document.version, upgradeDate: upgradeDate)
            }
            try ledger.validate()
            return (ledger, document.version)
        } catch let error as LedgerFileError {
            throw error
        } catch is DecodingError {
            throw LedgerFileError.unreadable
        }
    }

    private func contents() throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    public func load() throws -> Ledger {
        guard let data = try contents() else {
            lastRead = nil
            lastReadVersion = nil
            return Ledger()
        }
        let decoded = try Self.decodeDocument(data)
        lastRead = data
        lastReadVersion = decoded.version
        return decoded.ledger
    }

    public func save(_ ledger: Ledger) throws {
        try ledger.validate()
        guard try contents() == lastRead else { throw LedgerFileError.changed }
        let data = try JSONEncoder().encode(Document(ledger))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var options: Data.WritingOptions = .atomic
        #if os(iOS) && !targetEnvironment(simulator)
        options.insert(.completeFileProtection)
        #endif
        if let sourceVersion = lastReadVersion,
           sourceVersion <= 2,
           let previousBytes = lastRead,
           !FileManager.default.fileExists(atPath: preV3BackupURL.path) {
            try previousBytes.write(to: preV3BackupURL, options: options)
        }
        try data.write(to: url, options: options)
        lastRead = data
        lastReadVersion = Document.currentVersion
    }
}
