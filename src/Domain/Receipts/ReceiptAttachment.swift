import Foundation

public struct ReceiptAttachment: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public var relativePath: String
    public var fileName: String
    public var mimeType: String
    public var byteSize: Int64
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        relativePath: String,
        fileName: String,
        mimeType: String,
        byteSize: Int64,
        createdAt: Date = .now
    ) {
        self.id = id
        self.relativePath = relativePath
        self.fileName = fileName
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.createdAt = createdAt
    }

    public var contentType: String { mimeType }

    public var isPDF: Bool {
        mimeType.lowercased() == "application/pdf"
            || fileName.lowercased().hasSuffix(".pdf")
            || relativePath.lowercased().hasSuffix(".pdf")
    }

    /// Returns a `"YYYY / MM"` grouping label parsed from `Receipts/YYYY/MM/...`,
    /// falling back to `createdAt` in the given calendar when the path uses another layout.
    public func monthSectionKey(calendar: Calendar = .current) -> String {
        let components = relativePath.split(separator: "/")
        if components.count >= 4,
           components[0] == "Receipts",
           components[1].count == 4, components[1].allSatisfy(\.isNumber),
           components[2].count == 2, components[2].allSatisfy(\.isNumber) {
            return "\(components[1]) / \(components[2])"
        }
        let year = calendar.component(.year, from: createdAt)
        let month = calendar.component(.month, from: createdAt)
        return String(format: "%04d / %02d", year, month)
    }

    public static func isValidRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.hasSuffix("/"),
              !path.contains("\\"),
              !path.contains("\0"),
              path.hasPrefix("Receipts/") else {
            return false
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count >= 2, components.first == "Receipts" else {
            return false
        }
        for component in components {
            if component.isEmpty || component == "." || component == ".." {
                return false
            }
        }
        return true
    }

    func validate(ids: inout Set<UUID>) throws {
        guard ids.insert(id).inserted else {
            throw LedgerError.invalid("Each receipt attachment must have a unique ID.")
        }
        guard Self.isValidRelativePath(relativePath) else {
            throw LedgerError.invalid("Receipt path must stay inside Receipts/ without relative traversal.")
        }
        let cleanName = fileName.trimmed
        guard !cleanName.isEmpty,
              !cleanName.contains("/"),
              !cleanName.contains("\\"),
              !cleanName.contains("\0"),
              cleanName != ".",
              cleanName != ".." else {
            throw LedgerError.invalid("Receipt file name must be a valid non-empty filename.")
        }
        guard !mimeType.trimmed.isEmpty else {
            throw LedgerError.invalid("Receipt content type must not be empty.")
        }
        guard byteSize >= 0 else {
            throw LedgerError.invalid("Receipt size must not be negative.")
        }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Receipt creation date must be valid.")
        }
    }
}
