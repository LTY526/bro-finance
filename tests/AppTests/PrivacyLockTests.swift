import Testing
@testable import BroFinance

@MainActor @Test func privacyMasksVisibleAndSpokenAmountsWithoutLeakingAcrossLaunches() {
    let privacy = PrivacyLock()
    #expect(!privacy.hideBalances)
    #expect(!privacy.biometricLockEnabled)
    privacy.background()
    #expect(!privacy.isLocked)
    let value = "-$25.50"
    #expect(privacy.mask(value) == value)
    #expect(privacy.accessibilityAmount(value) == value)
    privacy.hideBalances = true
    #expect(privacy.mask(value) == "••••")
    #expect(privacy.accessibilityAmount(value) == "Hidden amount")
    #expect(!PrivacyLock().hideBalances)
}
