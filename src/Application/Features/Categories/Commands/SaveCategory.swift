import Domain
import Foundation

public extension LedgerSession {
    func addCategoryGroup(_ group: CategoryGroupDefinition) throws {
        try commit { try $0.addCategoryGroup(group) }
    }

    @discardableResult
    func updateCategoryGroup(id: UUID, name: String, icon: String) throws -> CategoryChange {
        try commit { try $0.updateCategoryGroup(id: id, name: name, icon: icon) }
    }

    func addSubcategory(_ name: String, toGroupID id: UUID) throws {
        try commit { try $0.addSubcategory(name, toGroupID: id) }
    }

    @discardableResult
    func renameSubcategory(from old: String, to name: String, inGroupID id: UUID) throws -> CategoryChange {
        try commit { try $0.renameSubcategory(from: old, to: name, inGroupID: id) }
    }

    @discardableResult
    func deleteSubcategory(_ name: String, inGroupID id: UUID, replacement: String? = nil) throws -> CategoryChange {
        try commit { try $0.deleteSubcategory(name, inGroupID: id, replacement: replacement) }
    }

    @discardableResult
    func deleteCategoryGroup(id: UUID, replacement: String? = nil) throws -> CategoryChange {
        try commit { try $0.deleteCategoryGroup(id: id, replacement: replacement) }
    }

    func reorderCategoryGroups(kind: Purchase.Kind, ids: [UUID]) throws {
        try commit { try $0.reorderCategoryGroups(kind: kind, ids: ids) }
    }

    func reorderSubcategories(_ subcategories: [String], inGroupID id: UUID) throws {
        try commit { try $0.reorderSubcategories(subcategories, inGroupID: id) }
    }
}
