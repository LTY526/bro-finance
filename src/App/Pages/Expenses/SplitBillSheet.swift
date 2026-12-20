import Domain
import Foundation
import SwiftUI

struct SplitBillSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.registryTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var modeAnimation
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

    private var participantsFooter: String? {
        if !purchase.repayments.isEmpty {
            return draft.mode == .custom
                ? "Tap any friend to enter their share. You pay the rest. Friends with recorded repayments can’t be removed until undone."
                : "Friends with recorded repayments can’t be removed until their repayments are undone."
        } else if draft.mode == .custom {
            return "Tap a friend’s row to enter their exact share. You pay the remainder."
        }
        return nil
    }

    var body: some View {
        let preview = Result { try draft.preview(for: purchase) }
        let bill = try? preview.get()
        let canDone = bill != nil && draft.name.isEmpty

        NavigationStack {
            VStack(spacing: 0) {
                EditorialSheetHeader(
                    title: "Split bill",
                    cancelIdentifier: "split.cancel",
                    confirmTitle: "Done",
                    confirmEnabled: canDone,
                    confirmIdentifier: "split.done",
                    onCancel: { dismiss() },
                    onConfirm: {
                        split = draft
                        dismiss()
                    }
                )
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background(Color.financePaper)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                            editorialHero(bill: bill, preview: preview)

                            modeSwitcher

                            participantsCard(bill: bill)
                        }
                        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                        .padding(.top, 4)
                        .padding(.bottom, activeFriendID != nil ? 36 : 20)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .background(Color.financePaper)
                    .safeAreaInset(edge: .bottom, alignment: .trailing) {
                        if focus == .name {
                            KeyboardDismissButton { focus = nil }
                                .glassEffect()
                                .padding(.trailing, 20)
                                .padding(.bottom, styleDebug.keyboardBarGap)
                        }
                    }
                    .onChange(of: activeFriendID) { _, newID in
                        guard let newID else { return }
                        Task { @MainActor in
                            await Task.yield()
                            withAnimation(.snappy(duration: 0.22)) {
                                proxy.scrollTo(newID, anchor: .center)
                            }
                            try? await Task.sleep(for: .milliseconds(220))
                            guard activeFriendID == newID else { return }
                            withAnimation(.snappy(duration: 0.2)) {
                                proxy.scrollTo(newID, anchor: .center)
                            }
                        }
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
            .toolbar(.hidden, for: .navigationBar)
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

    // MARK: - Editorial Hero & Mode Switcher

    private func editorialHero(bill: Purchase?, preview: Result<Purchase, any Error>) -> some View {
        VStack(spacing: 12) {
            Text("\(purchase.title) · \(draft.people)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.financeCard, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(MoneyInput.heroSymbol(for: currency))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(MoneyInput.edit(purchase.total))
                    .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            .accessibilityLabel("Bill total \(model.money(purchase.total, currency: currency))")

            HStack(spacing: 10) {
                EditorialSummaryTile(
                    title: "Your share",
                    value: Text(bill.map { MoneyInput.symbolDisplay($0.personalShare, currency: currency) } ?? "—"),
                    accented: false,
                    accessibilityIdentifier: "split.personal"
                )
                EditorialSummaryTile(
                    title: "Owed to you",
                    value: Text(bill.map { MoneyInput.symbolDisplay($0.outstanding, currency: currency) } ?? "—"),
                    accented: true,
                    accessibilityIdentifier: "split.owed"
                )
            }

            if case .failure(let error) = preview {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                    Text(error.localizedDescription)
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.red)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var modeSwitcher: some View {
        HStack(spacing: 0) {
            ForEach([SplitDraft.Mode.equal, .custom], id: \.self) { mode in
                let selected = draft.mode == mode
                Button {
                    guard draft.mode != mode else { return }
                    TrayHaptics.shared.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        draft.select(mode, total: purchase.total)
                        if mode == .equal {
                            activeFriendID = nil
                        } else {
                            focus = nil
                        }
                    }
                } label: {
                    Text(mode == .equal ? "Equal" : "Custom")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(selected ? theme.onAccent : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if selected {
                                Capsule().fill(Color.financeAccent)
                                    .matchedGeometryEffect(id: "splitMode", in: modeAnimation)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.financeCard, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("split.mode")
    }

    // MARK: - Participants Inset Card

    private func participantsCard(bill: Purchase?) -> some View {
        EditorialCardContainer(
            title: "PARTICIPANTS",
            trailing: draft.people,
            footer: participantsFooter
        ) {
            HStack(spacing: 8) {
                Image(systemName: "person.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(focus == .name ? Color.financeAccent : .secondary)
                TextField("Friend’s name", text: $draft.pendingName)
                    .textContentType(.name)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .name)
                    .submitLabel(.done)
                    .onSubmit(addFriend)
                    .accessibilityIdentifier("split.name")
                Button {
                    TrayHaptics.shared.selection()
                    addFriend()
                } label: {
                    Text("Add")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(draft.nameError == nil ? theme.onAccent : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(draft.nameError == nil ? Color.financeAccent : Color.primary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .disabled(draft.nameError != nil)
                .accessibilityIdentifier("split.add")
            }
            .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
            .padding(.vertical, 9)
            .editorialInsetSubCard(highlighted: focus == .name)

            if !draft.pendingName.isEmpty {
                Text(draft.nameError ?? "Tap Add or clear the name to finish.")
                    .font(.caption)
                    .foregroundStyle(draft.nameError != nil ? .orange : .secondary)
                    .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)
            }

            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                youParticipantRow(bill: bill)

                ForEach(Array(draft.friends.enumerated()), id: \.element.id) { index, friend in
                    let hasRepayments = purchase.repayments.contains { $0.shareID == friend.id }
                    Group {
                        if draft.mode == .custom {
                            customFriendRow(friend: friend, index: index, hasRepayments: hasRepayments)
                        } else {
                            equalFriendRow(friend: friend, index: index, bill: bill, hasRepayments: hasRepayments)
                        }
                    }
                    .id(friend.id)
                }
            }
        }
    }

    private func youParticipantRow(bill: Purchase?) -> some View {
        HStack(spacing: 10) {
            avatarCircle(initial: "Y", accented: true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("You")
                        .font(.body.weight(.semibold))
                    Text("Your share")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Text("Paid bill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(bill.map { MoneyInput.symbolDisplay($0.personalShare, currency: currency) } ?? "—")
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
        .padding(.vertical, 10)
        .editorialInsetSubCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("split.me")
    }

    private func equalFriendRow(friend: SplitDraft.Friend, index: Int, bill: Purchase?, hasRepayments: Bool) -> some View {
        let shareText: String = if let bill, bill.shares.indices.contains(index) {
            MoneyInput.symbolDisplay(bill.shares[index].amount, currency: currency)
        } else {
            "—"
        }
        return HStack(spacing: 10) {
            avatarCircle(initial: String(friend.name.prefix(1)).uppercased(), accented: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                if hasRepayments {
                    Text("Has recorded repayment")
                        .font(.caption2)
                        .foregroundStyle(Color.financeAccent)
                }
            }
            Spacer(minLength: 8)
            Text(shareText)
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
            if !hasRepayments {
                removeFriendButton(friendID: friend.id, name: friend.name)
            }
        }
        .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
        .padding(.vertical, 10)
        .editorialInsetSubCard()
    }

    private func customFriendRow(friend: SplitDraft.Friend, index: Int, hasRepayments: Bool) -> some View {
        let isActive = activeFriendID == friend.id
        let displayAmount = customAmountDisplay(for: friend, isActive: isActive)
        let amountColor = customAmountColor(for: friend, isActive: isActive)

        return HStack(spacing: 10) {
            Button {
                selectFriend(friend.id, playHaptic: true)
            } label: {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    HStack(spacing: 10) {
                        avatarCircle(initial: String(friend.name.prefix(1)).uppercased(), accented: isActive)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(friend.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isActive ? Color.financeAccent : .primary)
                                .lineLimit(1)
                            Text(isActive ? "Editing share" : "Tap to edit")
                                .font(.caption2)
                                .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                        }
                    }
                    if !typeSize.isAccessibilitySize {
                        Spacer(minLength: 8)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(MoneyInput.heroSymbol(for: currency))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(displayAmount)
                            .font(.body.weight(.bold).monospacedDigit())
                            .foregroundStyle(amountColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(friend.name)’s share in \(currency)")
            .accessibilityValue(displayAmount)
            .accessibilityIdentifier("split.amount.\(index)")

            if !hasRepayments {
                removeFriendButton(friendID: friend.id, name: friend.name)
            }
        }
        .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
        .padding(.vertical, 10)
        .editorialInsetSubCard(highlighted: isActive)
    }

    private func removeFriendButton(friendID: UUID, name: String) -> some View {
        Button {
            TrayHaptics.shared.selection()
            withAnimation(.snappy(duration: 0.2)) {
                if activeFriendID == friendID {
                    activeFriendID = nil
                }
                draft.friends.removeAll { $0.id == friendID }
            }
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary.opacity(0.7))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(name)")
    }

    private func avatarCircle(initial: String, accented: Bool) -> some View {
        Text(initial)
            .font(.caption.weight(.bold))
            .foregroundStyle(accented ? Color.financeAccent : .primary)
            .frame(width: 30, height: 30)
            .background(
                Circle().fill(accented ? Color.financeAccent.opacity(0.16) : Color.primary.opacity(0.08))
            )
            .accessibilityHidden(true)
    }

    // MARK: - Custom Split Calculator Helpers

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
