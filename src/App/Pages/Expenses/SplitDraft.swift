import Domain
import Foundation

struct SplitDraft {
    typealias Mode = Purchase.SplitMethod

    struct Friend: Identifiable {
        let id: UUID
        let name: String
        var amount: String
    }

    private(set) var mode: Mode = .equal
    var friends: [Friend] = []
    var pendingName = ""

    init(purchase: Purchase) {
        guard !purchase.shares.isEmpty else { return }
        if let method = purchase.splitMethod {
            mode = method
        } else {
            let amounts = try? Purchase.equalAmounts(total: purchase.total, count: purchase.shares.count + 1)
            mode = amounts?.dropFirst().elementsEqual(purchase.shares.map(\.amount)) == true ? .equal : .custom
        }
        friends = purchase.shares.map {
            Friend(id: $0.id, name: $0.name, amount: mode == .custom ? MoneyInput.edit($0.amount) : "")
        }
    }

    var people: String {
        switch friends.count {
        case 0: "You"
        case 1: "You + 1 friend"
        default: "You + \(friends.count) friends"
        }
    }

    var name: String { pendingName.trimmingCharacters(in: .whitespacesAndNewlines) }

    var nameError: String? {
        if name.isEmpty { return "Enter a friend’s name." }
        if name.lowercased() == "you" { return "You’re already included." }
        if friends.contains(where: { $0.name.lowercased() == name.lowercased() }) {
            return "That name is already on the bill."
        }
        return nil
    }

    mutating func add() {
        guard nameError == nil else { return }
        friends.append(Friend(id: UUID(), name: name, amount: ""))
        pendingName = ""
    }

    mutating func select(_ mode: Mode, total: Int64) {
        self.mode = mode
        guard mode == .custom,
              let amounts = try? Purchase.equalAmounts(total: total, count: friends.count + 1)
        else { return }
        for (index, amount) in amounts.dropFirst().enumerated() where friends[index].amount.isEmpty {
            friends[index].amount = MoneyInput.edit(amount)
        }
    }

    func applying(to purchase: Purchase) throws -> Purchase {
        guard name.isEmpty else { throw InvalidSplit(nameError ?? "Add or clear the name before finishing.") }
        return try preview(for: purchase)
    }

    func preview(for purchase: Purchase) throws -> Purchase {
        let friendIDs = Set(friends.map(\.id))
        if purchase.repayments.contains(where: { !friendIDs.contains($0.shareID) }) {
            throw InvalidSplit("Undo a friend’s repayments before removing them from the split.")
        }
        let settledByID = Dictionary(
            purchase.shares.map { ($0.id, $0.isSettled) },
            uniquingKeysWith: { first, _ in first }
        )
        var result = purchase
        result.splitMethod = friends.isEmpty ? nil : mode
        switch mode {
        case .equal:
            let amounts = try Purchase.equalAmounts(total: purchase.total, count: friends.count + 1)
            result.shares = zip(friends, amounts.dropFirst()).map { friend, amount in
                Share(id: friend.id, name: friend.name, amount: amount, isSettled: settledByID[friend.id] ?? false)
            }
        case .custom:
            result.shares = try friends.map { friend in
                guard let amount = MoneyInput.parse(friend.amount), amount > 0 else {
                    throw InvalidSplit("Enter a positive amount for \(friend.name).")
                }
                return Share(id: friend.id, name: friend.name, amount: amount, isSettled: settledByID[friend.id] ?? false)
            }
            guard result.personalShare >= 0 else {
                throw InvalidSplit("Your friends’ shares exceed the bill total.")
            }
        }
        return result
    }

    private struct InvalidSplit: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
