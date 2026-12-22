import Domain
import Foundation

public extension LedgerSession {
    func setDefaultShortcutAccount(_ id: UUID?) throws {
        try commit(audit: { _, after, _ in
            let name = id.flatMap { aid in after.accounts.first(where: { $0.id == aid })?.name } ?? "Ask Each Time"
            return AuditEntry(action: .settingsUpdated, entityKind: "settings", summary: "Default shortcut account set to \(name)", changedFields: ["defaultShortcutAccountID"])
        }) { try $0.setDefaultShortcutAccount(id) }
    }

    func setAccountDisplayAtShortcut(_ enabled: Bool, id: UUID) throws {
        try commit(audit: { _, after, _ in
            let name = after.accounts.first(where: { $0.id == id })?.name ?? "Account"
            return AuditEntry(action: .accountUpdated, entityKind: "account", entityID: id, summary: "\(enabled ? "Enabled" : "Disabled") Shortcuts for \(name)", changedFields: ["displayAtShortcut"])
        }) { try $0.setAccountDisplayAtShortcut(enabled, id: id) }
    }
}
