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
        let groups = CategoryCatalog.groups(for: kind, in: model.ledger)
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
                        Label {
                            LabeledContent(group.name, value: String(group.subcategories.count))
                        } icon: {
                            Image(systemName: group.icon)
                        }
                    }
                    .accessibilityIdentifier("categories.group.\(group.name)")
                }
                .onMove { offsets, destination in
                    var ids = groups.map(\.id)
                    ids.move(fromOffsets: offsets, toOffset: destination)
                    do { try model.reorderCategoryGroups(kind: kind, ids: ids) }
                    catch { errorMessage = error.localizedDescription }
                }
            } footer: {
                Text("Tap a category to manage its subcategories. Use Edit to change the order in the tray.")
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
            List {
                Button { action = .editGroup } label: {
                    Label("Edit name and icon", systemImage: group.icon)
                }
                .listRowBackground(Color.financeCard)

                Section("Subcategories") {
                    Button("Add subcategory", systemImage: "plus") { action = .editChild(nil) }
                        .accessibilityIdentifier("categories.addChild")
                    ForEach(group.subcategories, id: \.self) { child in
                        Button { action = .editChild(child) } label: {
                            HStack {
                                Text(child).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "pencil").foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("categories.child.\(child)")
                        .swipeActions {
                            Button("Delete", role: .destructive) { action = .delete(child) }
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
                        .disabled(model.ledger.categories.count { $0.kind == group.kind } < 2)
                } footer: {
                    Text("Swipe left to delete a subcategory.")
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
                    CategoryDeletion(group: group, child: child, ledger: model.ledger) { replacement in
                        if let child {
                            onChange(try model.deleteSubcategory(child, inGroupID: groupID, replacement: replacement))
                        } else {
                            onChange(try model.deleteCategoryGroup(id: groupID, replacement: replacement))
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
                TextField("Name", text: $name)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("categories.name")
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
                }
            }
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
    @State private var replacement: String
    @State private var errorMessage: String?
    let path: String
    let count: Int
    let scheduleCount: Int
    let choices: [String]
    let delete: (String) throws -> Void

    init(group: CategoryGroupDefinition, child: String?, ledger: Ledger, delete: @escaping (String) throws -> Void) {
        let path = CategoryCatalog.format(parent: group.name, sub: child)
        self.path = path
        count = child == nil
            ? ledger.purchaseCount(usingCategoryPrefix: path, kind: group.kind)
            : ledger.purchaseCount(usingExactCategory: path, kind: group.kind)
        scheduleCount = ledger.schedules.count {
            $0.kind == group.kind && ($0.category == path || (child == nil && $0.category.hasPrefix(path + "/")))
        }
        choices = ledger.categories.filter { $0.kind == group.kind && (child != nil || $0.id != group.id) }
            .flatMap(\.paths).filter { $0 != path }
        _replacement = State(initialValue: child == nil ? choices.first ?? "" : group.name)
        self.delete = delete
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Delete “\(path)”?")
                    if count + scheduleCount > 0 {
                        if count > 0 { LabeledContent("Transactions to move", value: String(count)) }
                        if scheduleCount > 0 { LabeledContent("Schedules to move", value: String(scheduleCount)) }
                        Picker("Move to", selection: $replacement) {
                            ForEach(choices, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                    }
                }
                Button("Delete", role: .destructive) {
                    do {
                        try delete(replacement)
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
            }
            .navigationTitle("Confirm deletion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .categoryError($errorMessage)
        }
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
