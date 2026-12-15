import LocalAuthentication
import SwiftUI

@MainActor @Observable
final class PrivacyLock {
    private let defaults: UserDefaults?
    private var authentication: LAContext?
    var hideBalances: Bool {
        didSet { defaults?.set(hideBalances, forKey: "hideBalances") }
    }
    private(set) var biometricLockEnabled: Bool {
        didSet { defaults?.set(biometricLockEnabled, forKey: "biometricLockEnabled") }
    }
    private(set) var isLocked: Bool
    private(set) var unlockError: String?
    var authenticating: Bool { authentication != nil }

    init() {
        let isolated = ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] != nil
        let preferences: UserDefaults? = isolated ? nil : .standard
        defaults = preferences
        hideBalances = preferences?.bool(forKey: "hideBalances") ?? false
        let enabled = preferences?.bool(forKey: "biometricLockEnabled") ?? false
        biometricLockEnabled = enabled
        isLocked = enabled
    }

    func setLockEnabled(_ enabled: Bool) -> Bool {
        guard !enabled || LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        biometricLockEnabled = enabled
        return true
    }

    func background() {
        authentication?.invalidate()
        authentication = nil
        unlockError = nil
        isLocked = biometricLockEnabled
    }

    func unlock() async {
        guard isLocked, !authenticating else { return }
        let context = LAContext()
        authentication = context
        unlockError = nil
        defer { if authentication === context { authentication = nil } }
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock bro-finance")
            if authentication === context && success { isLocked = false }
        } catch {
            if authentication === context { unlockError = error.localizedDescription }
        }
    }

    func mask(_ formattedAmount: String) -> String {
        hideBalances ? "••••" : formattedAmount
    }

    func accessibilityAmount(_ formattedAmount: String) -> String {
        hideBalances ? "Hidden amount" : formattedAmount
    }

    func amountText(_ formattedAmount: String) -> Text {
        Text(mask(formattedAmount)).accessibilityLabel(Text(accessibilityAmount(formattedAmount)))
    }
}

struct LockedView: View {
    @Environment(PrivacyLock.self) private var privacy

    var body: some View {
        ZStack {
            Color.financeHeroSurface.ignoresSafeArea()
            VStack(spacing: 20) {
                Label("bro-finance is locked", systemImage: "lock.fill").font(.title2.bold())
                if let error = privacy.unlockError { Text(error).multilineTextAlignment(.center) }
                Button("Unlock") { Task { await privacy.unlock() } }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(Color.financeHeroSurface)
                    .disabled(privacy.authenticating)
                    .accessibilityIdentifier("privacy.unlock")
            }
            .padding()
            .foregroundStyle(.white)
        }
    }
}
