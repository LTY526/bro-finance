import Domain
import Foundation

public protocol AuditLogStoreProtocol: Sendable {
    var fileURL: URL? { get }
    func append(_ entry: AuditEntry) throws
    func readEntries(limit: Int?, entityID: UUID?) -> [AuditEntry]
    func snapshotBytes() -> Data?
    @discardableResult
    func rotateBackup(tag: String) throws -> URL?
    func reset(withInitialEntry entry: AuditEntry?) throws
}

public extension AuditLogStoreProtocol {
    func readEntries(limit: Int? = nil, entityID: UUID? = nil) -> [AuditEntry] {
        readEntries(limit: limit, entityID: entityID)
    }
}
