import Application
import Domain
import SwiftUI

struct CategoryManagerView: View {
    @Environment(AppModel.self) private var model
    @State private var kind: Purchase.Kind
    @State private var adding = false
    @State private var errorMessage: String?
    private let onChange: (CategoryChange) -> Void

    init(kind: Purchase.Kind = .expense, onChange: @escaping (CategoryChange) -> Void = { _ in }) {
        _kind = State(initialValue: kind)
        self.onChange = onChange
    }

    var body: some View {
        let groups = CategoryCatalog.groups(for: kind, in: model.ledger, includeDisabled: true)
        let enabledCount = groups.count { !$0.isDisabled }
        List {
            Picker("Type", selection: $kind) {
                Text("Expense").tag(Purchase.Kind.expense)
                Text("Income").tag(Purchase.Kind.income)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
                Button("Add category", systemImage: "plus") { adding = true }
                ForEach(groups) { group in
                    NavigationLink {
                        CategoryDetail(groupID: group.id, onChange: onChange)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: group.icon)
                                .foregroundStyle(group.isDisabled ? Color.secondary : Color.financeAccent)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(group.name)
                                .foregroundStyle(group.isDisabled ? .secondary : .primary)
                            Spacer()
                            if group.isDisabled {
                                Text("Hidden")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.14), in: Capsule())
                            } else {
                                Text(String(group.enabledSubcategories.count))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("categories.group.\(group.name)")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if group.isDisabled || enabledCount > 1 {
                            Button(group.isDisabled ? "Enable" : "Hide",
                                   systemImage: group.isDisabled ? "eye" : "eye.slash") {
                                do {
                                    try model.setCategoryGroupDisabled(!group.isDisabled, id: group.id)
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                            .tint(group.isDisabled ? Color.financeAccent : .orange)
                        }
                    }
                }
                .onMove { offsets, destination in
                    var ids = groups.map(\.id)
                    ids.move(fromOffsets: offsets, toOffset: destination)
                    do { try model.reorderCategoryGroups(kind: kind, ids: ids) }
                    catch { errorMessage = error.localizedDescription }
                }
            } footer: {
                Text("Swipe left to hide a category from the entry tray while keeping past history intact. Tap a category to manage its subcategories.")
            }
            .listRowBackground(Color.financeCard)
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented: $adding) {
            CategoryNameEditor(title: "New category", icon: "tag.fill") { name, icon in
                try model.addCategoryGroup(.init(kind: kind, name: name, icon: icon))
            }
        }
        .categoryError($errorMessage)
    }
}

private struct CategoryDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let groupID: UUID
    let onChange: (CategoryChange) -> Void

    private enum Action: Identifiable {
        case editGroup, editChild(String?), delete(String?)
        var id: String { String(describing: self) }
    }

    @State private var action: Action?
    @State private var errorMessage: String?

    var body: some View {
        if let group = model.ledger.categories.first(where: { $0.id == groupID }) {
            let enabledOfKind = model.ledger.categories.count { $0.kind == group.kind && !$0.isDisabled }
            let canDisableOrDelete = group.isDisabled || enabledOfKind > 1
            List {
                Section {
                    Button { action = .editGroup } label: {
                        Label("Edit name and icon", systemImage: group.icon)
                    }
                    Toggle("Show in entry tray", isOn: Binding(
                        get: { !group.isDisabled },
                        set: { enabled in
                            do {
                                try model.setCategoryGroupDisabled(!enabled, id: groupID)
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    ))
                    .disabled(!canDisableOrDelete)
                    .accessibilityIdentifier("categories.enabledToggle")
                } footer: {
                    Text(group.isDisabled
                        ? "Hidden from new transactions. Existing transactions keep this category."
                        : "Turn off to hide this category from the picker without affecting history.")
                }
                .listRowBackground(Color.financeCard)

                Section("Subcategories") {
                    Button("Add subcategory", systemImage: "plus") { action = .editChild(nil) }
                        .accessibilityIdentifier("categories.addChild")
                    ForEach(group.subcategories, id: \.self) { child in
                        let isChildDisabled = group.isSubcategoryDisabled(child)
                        Button { action = .editChild(child) } label: {
                            HStack {
                                Text(child)
                                    .foregroundStyle(isChildDisabled ? .secondary : .primary)
                                Spacer()
                                if isChildDisabled {
                                    Text("Hidden")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                }
                                Image(systemName: "pencil")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("categories.child.\(child)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", role: .destructive) { action = .delete(child) }
                            Button(isChildDisabled ? "Enable" : "Hide",
                                   systemImage: isChildDisabled ? "eye" : "eye.slash") {
                                do {
                                    try model.setSubcategoryDisabled(!isChildDisabled, name: child, inGroupID: groupID)
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                            .tint(isChildDisabled ? Color.financeAccent : .orange)
                        }
                    }
                    .onMove { offsets, destination in
                        var reordered = group.subcategories
                        reordered.move(fromOffsets: offsets, toOffset: destination)
                        do { try model.reorderSubcategories(reordered, inGroupID: groupID) }
                        catch { errorMessage = error.localizedDescription }
                    }
                }
                .listRowBackground(Color.financeCard)

                Section {
                    Button("Delete category", role: .destructive) { action = .delete(nil) }
                        .disabled(!canDisableOrDelete)
                } footer: {
                    Text("Swipe left to hide or delete a subcategory. Deleting keeps historical transaction labels intact unless you choose to reassign them.")
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle(group.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if group.subcategories.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                }
            }
            .categoryError($errorMessage)
            .sheet(item: $action) { action in
                switch action {
                case .editGroup:
                    CategoryNameEditor(title: "Edit category", name: group.name, icon: group.icon) { name, icon in
                        onChange(try model.updateCategoryGroup(id: groupID, name: name, icon: icon))
                    }
                case .editChild(let old):
                    CategoryNameEditor(title: old == nil ? "New subcategory" : "Rename subcategory",
                                       name: old ?? "") { name, _ in
                        if let old {
                            onChange(try model.renameSubcategory(from: old, to: name, inGroupID: groupID))
                        } else {
                            try model.addSubcategory(name, toGroupID: groupID)
                        }
                    }
                case .delete(let child):
                    CategoryDeletion(group: group, child: child, ledger: model.ledger) { replacement, keepHistory in
                        if let child {
                            onChange(try model.deleteSubcategory(child, inGroupID: groupID, replacement: replacement, keepHistory: keepHistory))
                        } else {
                            onChange(try model.deleteCategoryGroup(id: groupID, replacement: replacement, keepHistory: keepHistory))
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

private struct CategoryNameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String
    @State private var errorMessage: String?
    let title: String
    let showsIcons: Bool
    let save: (String, String) throws -> Void

    init(title: String, name: String = "", icon: String? = nil, save: @escaping (String, String) throws -> Void) {
        self.title = title
        self.showsIcons = icon != nil
        _name = State(initialValue: name)
        _icon = State(initialValue: icon ?? "")
        self.save = save
    }

    private static let symbols = Array(Set(CategoryGroupDefinition.defaultGroups.map(\.icon) + [
        "tag.fill", "bag.fill", "airplane", "pawprint.fill", "book.fill", "graduationcap.fill",
        "cart.fill", "cup.and.saucer.fill", "bicycle", "bus.fill", "tram.fill", "fuelpump.fill",
        "bolt.fill", "briefcase.fill", "wrench.fill", "gamecontroller.fill", "music.note", "leaf.fill",
        "dumbbell.fill", "cross.case.fill", "creditcard.fill", "camera.fill", "globe", "sun.max.fill"
    ])).sorted()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("categories.name")
                }
                .listRowBackground(Color.financeCard)
                if showsIcons {
                    Section("Icon") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                            ForEach(Self.symbols, id: \.self) { symbol in
                                Button { icon = symbol } label: {
                                    Image(systemName: symbol)
                                        .frame(width: 44, height: 44)
                                        .background(icon == symbol ? Color.financeAccent.opacity(0.16) : .clear, in: Circle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(symbol)
                                .accessibilityAddTraits(icon == symbol ? .isSelected : [])
                            }
                        }
                    }
                    .listRowBackground(Color.financeCard)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try save(name, icon)
                            dismiss()
                        } catch { errorMessage = error.localizedDescription }
                    }
                    .accessibilityIdentifier("categories.save")
                }
            }
            .categoryError($errorMessage)
        }
        .tint(Color.financeAccent)
    }
}

private struct CategoryDeletion: View {
    @Environment(\.dismiss) private var dismiss
    @State private var keepHistory = true
    @State private var replacement: String
    @State private var errorMessage: String?
    let path: String
    let count: Int
    let scheduleCount: Int
    let choices: [String]
    let delete: (String?, Bool) throws -> Void

    init(group: CategoryGroupDefinition, child: String?, ledger: Ledger, delete: @escaping (String?, Bool) throws -> Void) {
        let path = CategoryCatalog.format(parent: group.name, sub: child)
        self.path = path
        count = child == nil
            ? ledger.purchaseCount(usingCategoryPrefix: path, kind: group.kind)
            : ledger.purchaseCount(usingExactCategory: path, kind: group.kind)
        scheduleCount = ledger.schedules.count {
            $0.kind == group.kind && ($0.category == path || (child == nil && $0.category.hasPrefix(path + "/")))
        }
        choices = ledger.categories
            .filter { $0.kind == group.kind && !$0.isDisabled && (child != nil || $0.id != group.id) }
            .flatMap { candidate in
                [candidate.name] + candidate.enabledSubcategories.map { candidate.name + "/" + $0 }
            }
            .filter { $0 != path }
        let defaultReplacement = (child != nil && choices.contains(group.name))
            ? group.name
            : (choices.first ?? "")
        _replacement = State(initialValue: defaultReplacement)
        self.delete = delete
    }

    var body: some View {
        NavigationStack {
            Form {
                if count > 0 || scheduleCount > 0 {
                    Section {
                        Toggle("Keep label on past transactions", isOn: $keepHistory)
                            .accessibilityIdentifier("categories.keepHistory")
                        if !keepHistory {
                            Picker("Move to", selection: $replacement) {
                                ForEach(choices, id: \.self) { Text($0).tag($0) }
                            }
                            .accessibilityIdentifier("categories.replacement")
                        }
                    } footer: {
                        Text(summaryText)
                    }
                    .listRowBackground(Color.financeCard)
                } else {
                    Section {
                        Text("No transactions use \(path).")
                    }
                    .listRowBackground(Color.financeCard)
                }

                Section {
                    Button("Delete \(path)", role: .destructive) {
                        do {
                            try delete(keepHistory ? nil : replacement, keepHistory)
                            dismiss()
                        } catch { errorMessage = error.localizedDescription }
                    }
                    .disabled(!keepHistory && (count > 0 || scheduleCount > 0) && replacement.isEmpty)
                    .accessibilityIdentifier("categories.confirmDelete")
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle("Delete category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .categoryError($errorMessage)
        }
        .tint(Color.financeAccent)
    }

    private var summaryText: String {
        let items = [
            count > 0 ? "\(count) transaction\(count == 1 ? "" : "s")" : nil,
            scheduleCount > 0 ? "\(scheduleCount) schedule\(scheduleCount == 1 ? "" : "s")" : nil
        ].compactMap { $0 }.joined(separator: " and ")
        let isSingular = (count == 1 && scheduleCount == 0) || (count == 0 && scheduleCount == 1)
        if keepHistory {
            return "\(items) \(isSingular ? "currently uses" : "currently use") \(path). \(isSingular ? "It" : "They") will keep \(isSingular ? "its" : "their") original category label, and \(path) will be removed from the picker."
        }
        return "\(items) using \(path) will be reassigned to \(replacement)."
    }
}

private extension View {
    func categoryError(_ message: Binding<String?>) -> some View {
        alert("Couldn’t update categories", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(message.wrappedValue ?? "") }
    }
}
