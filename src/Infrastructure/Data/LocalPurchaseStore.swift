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
        static let currentVersion = 2
        static let supportedVersions = 1...2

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

    public init(url: URL) {
        self.url = url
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
            return Ledger()
        }
        do {
            let ledger = try JSONDecoder().decode(Document.self, from: data).ledger
            try ledger.validate()
            lastRead = data
            return ledger
        } catch is DecodingError {
            throw LedgerFileError.unreadable
        }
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
        try data.write(to: url, options: options)
        lastRead = data
    }
}
