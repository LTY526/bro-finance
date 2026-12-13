import Domain
import Foundation
import SwiftUI

struct SplitBillSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding private var split: SplitDraft
    @State private var draft: SplitDraft
    @State private var removing: SplitDraft.Friend?
    @FocusState private var focus: Field?
    let purchase: Purchase

    private enum Field: Hashable {
        case name
        case amount(UUID)
    }

    init(purchase: Purchase, split: Binding<SplitDraft>) {
        self.purchase = purchase
        _split = split
        _draft = State(initialValue: split.wrappedValue)
    }

    var body: some View {
        let preview = Result { try draft.preview(for: purchase) }
        let bill = try? preview.get()
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Bill total", value: model.money(purchase.total))
                        .font(.headline)
                    Picker("Split method", selection: Binding(
                        get: { draft.mode },
                        set: { draft.select($0, total: purchase.total) }
                    )) {
                        Text("Equal").tag(SplitDraft.Mode.equal)
                        Text("Custom").tag(SplitDraft.Mode.custom)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("split.mode")
                }
                .listRowBackground(Color.financeCard)

                Section {
                    HStack {
                        TextField("Friend’s name", text: $draft.pendingName)
                            .textContentType(.name)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .name)
                            .submitLabel(.done)
                            .onSubmit(addFriend)
                            .accessibilityIdentifier("split.name")
                        Button("Add", action: addFriend)
                            .buttonStyle(.registry)
                            .disabled(draft.nameError != nil)
                            .accessibilityIdentifier("split.add")
                    }
                    if !draft.pendingName.isEmpty {
                        Text(draft.nameError ?? "Tap Add or clear the name to finish.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("You", value: bill.map { model.money($0.personalShare) } ?? "—")
                        .accessibilityIdentifier("split.me")
                    ForEach($draft.friends.enumerated(), id: \.element.wrappedValue.id) { index, $friend in
                        HStack {
                            if draft.mode == .custom {
                                let layout = typeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading))
                                    : AnyLayout(HStackLayout())
                                layout {
                                    Text(friend.name)
                                    TextField("0", text: $friend.amount)
                                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                                        .keyboardType(.decimalPad)
                                        .focused($focus, equals: .amount(friend.id))
                                        .accessibilityLabel("\(friend.name)’s share in \(model.currencyCode)")
                                        .accessibilityIdentifier("split.amount.\(index)")
                                }
                            } else if let bill, bill.shares.indices.contains(index) {
                                LabeledContent(friend.name, value: model.money(bill.shares[index].amount))
                            } else {
                                LabeledContent(friend.name, value: "—")
                            }
                            Button("Remove \(friend.name)", systemImage: "minus.circle", role: .destructive) {
                                removing = friend
                            }
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text(draft.people).textCase(nil)
                } footer: {
                    if draft.mode == .custom {
                        Text("Enter each friend’s share. You pay the rest.")
                    }
                }
                .listRowBackground(Color.financeCard)

                Section {
                    switch preview {
                    case .success(let bill):
                        SplitTotals(purchase: bill, prefix: "split")
                    case .failure(let error):
                        Text(error.localizedDescription).foregroundStyle(.red)
                    }
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Split this bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("split.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        split = draft
                        dismiss()
                    }
                    .disabled(bill == nil || !draft.name.isEmpty)
                    .accessibilityIdentifier("split.done")
                }
            }
            .safeAreaInset(edge: .bottom, alignment: .trailing) {
                if focus != nil {
                    KeyboardDismissButton { focus = nil }
                        .glassEffect()
                        .padding(.trailing, 20)
                }
            }
            .confirmationDialog("Remove this friend?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), presenting: removing) { friend in
                Button("Remove \(friend.name)", role: .destructive) {
                    draft.friends.removeAll { $0.id == friend.id }
                }
            }
        }
    }

    private func addFriend() {
        guard draft.nameError == nil else { return }
        draft.add()
        focus = draft.mode == .custom ? draft.friends.last.map { .amount($0.id) } : .name
    }
}
