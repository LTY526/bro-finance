import Domain
import Foundation
import SwiftUI

struct SplitBillSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding private var split: SplitDraft
    @State private var draft: SplitDraft
    @State private var activeFriendID: UUID?
    @State private var calculator = CalculatorEngine()
    @FocusState private var focus: Field?
    let purchase: Purchase
    private var currency: String { model.accountCurrency(purchase.accountID) }

    private enum Field: Hashable {
        case name
    }

    init(purchase: Purchase, split: Binding<SplitDraft>) {
        self.purchase = purchase
        _split = split
        _draft = State(initialValue: split.wrappedValue)
    }

    private var activeFriendIndex: Int? {
        guard let activeFriendID else { return nil }
        return draft.friends.firstIndex(where: { $0.id == activeFriendID })
    }

    private var activeFriend: SplitDraft.Friend? {
        guard let index = activeFriendIndex else { return nil }
        return draft.friends[index]
    }

    private var calculatorBinding: Binding<CalculatorEngine> {
        Binding(
            get: { calculator },
            set: { newValue in
                calculator = newValue
                syncActiveFriendAmount(from: newValue)
            }
        )
    }

    var body: some View {
        let preview = Result { try draft.preview(for: purchase) }
        let bill = try? preview.get()
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Section {
                        LabeledContent("Bill total", value: model.money(purchase.total, currency: currency))
                            .font(.headline)
                        Picker("Split method", selection: Binding(
                            get: { draft.mode },
                            set: { newMode in
                                draft.select(newMode, total: purchase.total)
                                if newMode == .equal {
                                    withAnimation(.snappy(duration: 0.2)) {
                                        activeFriendID = nil
                                    }
                                } else {
                                    focus = nil
                                }
                            }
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
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        if !draft.pendingName.isEmpty {
                            Text(draft.nameError ?? "Tap Add or clear the name to finish.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent("You", value: bill.map { model.money($0.personalShare, currency: currency) } ?? "—")
                            .accessibilityIdentifier("split.me")
                        ForEach(Array(draft.friends.enumerated()), id: \.element.id) { index, friend in
                            let friendID = friend.id
                            let hasRepayments = purchase.repayments.contains { $0.shareID == friendID }
                            Group {
                                if draft.mode == .custom {
                                    customFriendRow(friend: friend, index: index)
                                } else if let bill, bill.shares.indices.contains(index) {
                                    LabeledContent(friend.name, value: model.money(bill.shares[index].amount, currency: currency))
                                } else {
                                    LabeledContent(friend.name, value: "—")
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if !hasRepayments {
                                    Button("Remove", systemImage: "trash", role: .destructive) {
                                        if activeFriendID == friendID {
                                            activeFriendID = nil
                                        }
                                        draft.friends.removeAll { $0.id == friendID }
                                    }
                                }
                            }
                        }
                    } header: {
                        Text(draft.people).textCase(nil)
                    } footer: {
                        if !purchase.repayments.isEmpty {
                            Text(draft.mode == .custom
                                 ? "Enter each friend’s share. You pay the rest. Friends with recorded repayments can’t be removed until their repayments are undone."
                                 : "Friends with recorded repayments can’t be removed until their repayments are undone.")
                        } else if draft.mode == .custom {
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
                .safeAreaInset(edge: .bottom, alignment: .trailing) {
                    if focus == .name {
                        KeyboardDismissButton { focus = nil }
                            .glassEffect()
                            .padding(.trailing, 20)
                            .padding(.bottom, styleDebug.keyboardBarGap)
                    }
                }

                if draft.mode == .custom, let activeFriend {
                    CalculatorTrayView(
                        title: "\(activeFriend.name)’s share",
                        calculator: calculatorBinding,
                        canStepPrevious: canStepFriend(-1),
                        canStepNext: canStepFriend(1),
                        identifierPrefix: "split.tray",
                        onPrevious: { stepFriend(-1) },
                        onNext: { stepFriend(1) },
                        onClose: closeCalculatorTray,
                        onConfirm: confirmActiveFriend
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .background(Color.financePaper)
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
            .onChange(of: focus) { _, newFocus in
                if newFocus == .name {
                    withAnimation(.snappy(duration: 0.2)) {
                        activeFriendID = nil
                    }
                }
            }
        }
        .withStyleDebugOverlay()
        .interactiveDismissDisabled()
    }

    private func customFriendRow(friend: SplitDraft.Friend, index: Int) -> some View {
        let isActive = activeFriendID == friend.id
        let displayAmount = customAmountDisplay(for: friend, isActive: isActive)
        let amountColor = customAmountColor(for: friend, isActive: isActive)

        return Button {
            selectFriend(friend.id, playHaptic: true)
        } label: {
            VStack(spacing: 0) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(friend.name)
                        .font(.system(size: styleDebug.fieldLabelSize, weight: .medium))
                        .foregroundStyle(isActive ? Color.financeAccent : .primary)
                    if !typeSize.isAccessibilitySize {
                        Spacer(minLength: 8)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(currency)
                            .font(.system(size: max(12, styleDebug.fieldLabelSize - 2), weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(displayAmount)
                            .font(.system(size: styleDebug.amountValueSize, weight: .semibold).monospacedDigit())
                            .foregroundStyle(amountColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .padding(.vertical, 4)

                if isActive {
                    Rectangle()
                        .fill(Color.financeAccent)
                        .frame(height: 2)
                        .padding(.top, 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(friend.name)’s share in \(currency)")
        .accessibilityValue(displayAmount)
        .accessibilityIdentifier("split.amount.\(index)")
    }

    private func customAmountDisplay(for friend: SplitDraft.Friend, isActive: Bool) -> String {
        if isActive {
            return calculator.displayText
        }
        if let cents = MoneyInput.parse(friend.amount), cents > 0 {
            return MoneyInput.edit(cents)
        }
        return "0.00"
    }

    private func customAmountColor(for friend: SplitDraft.Friend, isActive: Bool) -> Color {
        if isActive {
            if calculator.isEmpty { return .secondary }
            return calculator.evaluatedCents == nil ? .red : Color.financeAccent
        }
        if friend.amount.isEmpty { return .secondary }
        guard let cents = MoneyInput.parse(friend.amount), cents > 0 else { return .red }
        return .primary
    }

    private func selectFriend(_ friendID: UUID, playHaptic: Bool) {
        guard let friend = draft.friends.first(where: { $0.id == friendID }) else { return }
        if playHaptic {
            TrayHaptics.shared.selection()
        }
        TrayHaptics.shared.prepare()
        focus = nil
        calculator = CalculatorEngine(initialCents: MoneyInput.parse(friend.amount))
        withAnimation(.snappy(duration: 0.2)) {
            activeFriendID = friendID
        }
    }

    private func syncActiveFriendAmount(from engine: CalculatorEngine) {
        guard let index = activeFriendIndex else { return }
        if let cents = engine.evaluatedCents {
            draft.friends[index].amount = MoneyInput.edit(cents)
        } else if engine.isEmpty {
            draft.friends[index].amount = ""
        } else {
            draft.friends[index].amount = "0.00"
        }
    }

    private func canStepFriend(_ delta: Int) -> Bool {
        guard let index = activeFriendIndex else { return false }
        return draft.friends.indices.contains(index + delta)
    }

    private func stepFriend(_ delta: Int) {
        guard let index = activeFriendIndex else { return }
        calculator.press(.equals)
        syncActiveFriendAmount(from: calculator)
        let targetIndex = index + delta
        guard draft.friends.indices.contains(targetIndex) else { return }
        selectFriend(draft.friends[targetIndex].id, playHaptic: false)
    }

    private func closeCalculatorTray() {
        calculator.press(.equals)
        syncActiveFriendAmount(from: calculator)
        withAnimation(.snappy(duration: 0.2)) {
            activeFriendID = nil
        }
    }

    private func confirmActiveFriend() {
        if let index = activeFriendIndex, index + 1 < draft.friends.count {
            selectFriend(draft.friends[index + 1].id, playHaptic: false)
        } else {
            withAnimation(.snappy(duration: 0.2)) {
                activeFriendID = nil
            }
        }
    }

    private func addFriend() {
        guard draft.nameError == nil else { return }
        draft.add()
        if draft.mode == .custom, let added = draft.friends.last {
            focus = nil
            selectFriend(added.id, playHaptic: false)
        } else {
            focus = .name
        }
    }
}
