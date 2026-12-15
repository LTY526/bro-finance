import Domain
import Foundation

public extension LedgerSession {
    func setDefaultShortcutAccount(_ id: UUID?) throws {
        try commit { try $0.setDefaultShortcutAccount(id) }
    }

    func setAccountDisplayAtShortcut(_ enabled: Bool, id: UUID) throws {
        try commit { try $0.setAccountDisplayAtShortcut(enabled, id: id) }
    }
}
