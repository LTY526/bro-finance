import Foundation
import Testing
import UIKit
@testable import BroFinance

@Suite struct BroTabBarCollapseTests {
    // MARK: - BroScrollDeltaTracker

    @Test func scrollDeltaTrackerIgnoresNonScrollableAndNonFiniteContent() {
        var tracker = BroScrollDeltaTracker()

        #expect(tracker.update(offsetY: 0, scrollableRange: 0, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 50, scrollableRange: 0, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 50, scrollableRange: -20, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: .nan, scrollableRange: 400, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 50, scrollableRange: .infinity, isUserScrolling: true) == nil)
    }

    @Test func scrollDeltaTrackerAppliesPlusMinus20PtHysteresisAndDirectionReversal() {
        var tracker = BroScrollDeltaTracker()
        let range: CGFloat = 600

        // Establish anchor outside top zone.
        #expect(tracker.update(offsetY: 40, scrollableRange: range, isUserScrolling: true) == nil)
        // Downward delta <= 20pt does not collapse.
        #expect(tracker.update(offsetY: 50, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 60, scrollableRange: range, isUserScrolling: true) == nil)
        // Crossing > 20pt collapses.
        #expect(tracker.update(offsetY: 61, scrollableRange: range, isUserScrolling: true) == true)

        // Small downward drift followed by upward reversal resets accumulated delta cleanly.
        #expect(tracker.update(offsetY: 75, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 65, scrollableRange: range, isUserScrolling: true) == nil) // -10
        #expect(tracker.update(offsetY: 55, scrollableRange: range, isUserScrolling: true) == nil) // -20
        #expect(tracker.update(offsetY: 54, scrollableRange: range, isUserScrolling: true) == false) // -21 -> expand
    }

    @Test func scrollDeltaTrackerGuardsTopPullToRefreshSnapBackAndAutoExpandsAtTop() {
        var tracker = BroScrollDeltaTracker()
        let range: CGFloat = 600

        // Pull-to-refresh negative offsets and snap-back to 0 must never collapse.
        #expect(tracker.update(offsetY: 0, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: -45, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: -15, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 0, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 4, scrollableRange: range, isUserScrolling: true) == nil)
        // Moving to 18pt after clamping anchor at 0 is +18pt (still below 20pt threshold).
        #expect(tracker.update(offsetY: 18, scrollableRange: range, isUserScrolling: true) == nil)
        // Moving to 25pt crosses > 20pt -> collapses.
        #expect(tracker.update(offsetY: 25, scrollableRange: range, isUserScrolling: true) == true)

        // Returning to the top zone (<= 4pt) while minimized emits expand once.
        #expect(tracker.update(offsetY: 4, scrollableRange: range, isUserScrolling: true) == false)
        #expect(tracker.update(offsetY: 0, scrollableRange: range, isUserScrolling: true) == nil)
    }

    @Test func scrollDeltaTrackerGuardsBottomRubberBandBounce() {
        var tracker = BroScrollDeltaTracker()
        let range: CGFloat = 400

        // Collapse normally well above the bottom edge.
        #expect(tracker.update(offsetY: 50, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 90, scrollableRange: range, isUserScrolling: true) == true)

        // Scroll into bottom rubber-band tolerance (>= range - 2) and overscroll past range,
        // then bounce back to range. None of those bounces should emit expand.
        #expect(tracker.update(offsetY: 398, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 440, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 410, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 399, scrollableRange: range, isUserScrolling: true) == nil)
    }

    @Test func scrollDeltaTrackerIgnoresNonUserProgrammaticScrollsAndSyncsAnchor() {
        var tracker = BroScrollDeltaTracker()
        let range: CGFloat = 800

        // Large programmatic scroll should not trigger collapse, and should re-anchor.
        #expect(tracker.update(offsetY: 10, scrollableRange: range, isUserScrolling: false) == nil)
        #expect(tracker.update(offsetY: 300, scrollableRange: range, isUserScrolling: false) == nil)

        // Next user scroll measures delta from the synced 300pt anchor.
        #expect(tracker.update(offsetY: 315, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 325, scrollableRange: range, isUserScrolling: true) == true)

        // Programmatic scroll upward should not emit expand, and re-anchors at 100.
        #expect(tracker.update(offsetY: 100, scrollableRange: range, isUserScrolling: false) == nil)
        #expect(tracker.update(offsetY: 85, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 75, scrollableRange: range, isUserScrolling: true) == false)
    }

    @Test func scrollDeltaTrackerResetClearsAnchorAndState() {
        var tracker = BroScrollDeltaTracker()
        let range: CGFloat = 500

        #expect(tracker.update(offsetY: 30, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 60, scrollableRange: range, isUserScrolling: true) == true)

        tracker.reset(anchorOffsetY: 100)
        // After reset, returning to top does not emit false because lastEmittedMinimized was cleared.
        #expect(tracker.update(offsetY: 0, scrollableRange: range, isUserScrolling: true) == nil)

        tracker.reset(anchorOffsetY: 100)
        #expect(tracker.update(offsetY: 115, scrollableRange: range, isUserScrolling: true) == nil)
        #expect(tracker.update(offsetY: 121, scrollableRange: range, isUserScrolling: true) == true)
    }

    // MARK: - BroTabBarCollapseState

    @Test @MainActor func collapseStateEnforcesActiveScrollOwnerGating() {
        let state = BroTabBarCollapseState()
        let homeOwner = UUID()
        let detailOwner = UUID()

        #expect(state.isMinimized == false)
        #expect(state.activeScrollOwnerID == nil)

        // Mutations without an active owner are ignored.
        state.setMinimized(true, ownerID: homeOwner)
        #expect(state.isMinimized == false)

        // Activate Home; only Home can mutate.
        state.activateScrollOwner(homeOwner)
        state.setMinimized(true, ownerID: detailOwner)
        #expect(state.isMinimized == false)

        state.setMinimized(true, ownerID: homeOwner)
        #expect(state.isMinimized == true)

        // Push detail screen: detail becomes active owner; Home callbacks are ignored.
        state.activateScrollOwner(detailOwner)
        state.setMinimized(false, ownerID: homeOwner)
        #expect(state.isMinimized == true)

        // Deactivating non-active owner does not clear the active owner.
        state.deactivateScrollOwner(homeOwner)
        #expect(state.activeScrollOwnerID == detailOwner)

        // Active owner can mutate and expand() always resets to false.
        state.setMinimized(false, ownerID: detailOwner)
        #expect(state.isMinimized == false)
        state.setMinimized(true, ownerID: detailOwner)
        #expect(state.isMinimized == true)
        state.expand()
        #expect(state.isMinimized == false)

        state.deactivateScrollOwner(detailOwner)
        #expect(state.activeScrollOwnerID == nil)
    }

    @Test @MainActor func collapseStateTracksNativeObserverRegistrationLifecycle() {
        let state = BroTabBarCollapseState()
        var displayLinkActive = false

        #expect(state.hasNativeTabBarObserver == false)
        #expect(state.isDisplayLinkActive == false)

        let firstToken = state.registerNativeTabBarObserver(
            onSync: {},
            isDisplayLinkActive: { displayLinkActive }
        )
        #expect(state.hasNativeTabBarObserver == true)
        #expect(state.isDisplayLinkActive == false)

        displayLinkActive = true
        #expect(state.isDisplayLinkActive == true)

        // Unregistering with an unknown token does not clear the active observer.
        state.unregisterNativeTabBarObserver(UUID())
        #expect(state.hasNativeTabBarObserver == true)

        // Re-registering replaces the token; unregistering the stale token is a no-op.
        let secondToken = state.registerNativeTabBarObserver(
            onSync: {},
            isDisplayLinkActive: { false }
        )
        state.unregisterNativeTabBarObserver(firstToken)
        #expect(state.hasNativeTabBarObserver == true)
        #expect(state.isDisplayLinkActive == false)

        state.unregisterNativeTabBarObserver(secondToken)
        #expect(state.hasNativeTabBarObserver == false)
        #expect(state.isDisplayLinkActive == false)
    }

    @Test @MainActor func collapseStateNativeObserverTakesPrecedenceOverScrollDeltaMutations() {
        let state = BroTabBarCollapseState()
        let homeOwner = UUID()
        let otherOwner = UUID()
        var syncCallCount = 0
        var expandCallCount = 0

        state.activateScrollOwner(homeOwner)
        let token = state.registerNativeTabBarObserver(
            onSync: { syncCallCount += 1 },
            onExpand: { expandCallCount += 1 }
        )

        // Native observer marks tab bar collapsed.
        state.syncFromNativeTabBar(isCollapsed: true)
        #expect(state.isMinimized == true)

        // Scroll-delta mutation from active owner delegates to native sync instead of overriding collapsed state.
        state.setMinimized(false, ownerID: homeOwner)
        #expect(state.isMinimized == true)
        #expect(syncCallCount == 1)

        // Non-active owner is still ignored and does not trigger native sync.
        state.setMinimized(false, ownerID: otherOwner)
        #expect(state.isMinimized == true)
        #expect(syncCallCount == 1)

        // expand() delegates to native expand handler when registered.
        state.expand()
        #expect(state.isMinimized == true)
        #expect(expandCallCount == 1)

        // When onExpand is omitted, expand() falls back to onSync.
        let syncOnlyToken = state.registerNativeTabBarObserver(onSync: { syncCallCount += 1 })
        state.expand()
        #expect(state.isMinimized == true)
        #expect(syncCallCount == 2)

        // Once native observer is unregistered, scroll-delta and expand mutations resume direct updates.
        state.unregisterNativeTabBarObserver(token) // stale token ignored
        #expect(state.hasNativeTabBarObserver == true)
        state.unregisterNativeTabBarObserver(syncOnlyToken)
        #expect(state.hasNativeTabBarObserver == false)

        state.setMinimized(false, ownerID: homeOwner)
        #expect(state.isMinimized == false)
    }

    @Test @MainActor func collapseStateSyncFromNativeTabBarUpdatesStateDirectly() {
        let state = BroTabBarCollapseState()

        #expect(state.isMinimized == false)

        state.syncFromNativeTabBar(isCollapsed: true)
        #expect(state.isMinimized == true)

        // Idempotent repeated collapse update.
        state.syncFromNativeTabBar(isCollapsed: true)
        #expect(state.isMinimized == true)

        state.syncFromNativeTabBar(isCollapsed: false)
        #expect(state.isMinimized == false)
    }

    // MARK: - BroLayoutMetrics.minimizedFabBottomPadding

    @Test func minimizedFabBottomPaddingClampsAcrossSafeAreaInsets() {
        #expect(BroLayoutMetrics.fabSize == 48)
        #expect(BroLayoutMetrics.fabTrailingPadding == 28)
        #expect(BroLayoutMetrics.fabBottomPadding == 16)
        #expect(BroLayoutMetrics.fabMinimizedBottomFloor == 12)
        #expect(BroLayoutMetrics.fabMinimizedTargetOffset == 55)

        let floor = BroLayoutMetrics.fabMinimizedBottomFloor
        let targetOffset = BroLayoutMetrics.fabMinimizedTargetOffset

        // Face ID iPhone (e.g., iPhone 18 Pro safeAreaBottom = 83): hits -targetOffset (-55).
        let faceID = BroLayoutMetrics.minimizedFabBottomPadding(safeAreaBottom: 83)
        #expect(faceID == -targetOffset)
        #expect(faceID == -55)

        // Compact / 0pt home-indicator iPhone (safeAreaBottom = 49): clamped to floor - 49 (-37).
        let compact = BroLayoutMetrics.minimizedFabBottomPadding(safeAreaBottom: 49)
        #expect(compact == floor - 49)
        #expect(compact == -37)

        // Zero safe-area bottom inset: keeps FAB at +floor (12pt) above bottom edge.
        let zeroInset = BroLayoutMetrics.minimizedFabBottomPadding(safeAreaBottom: 0)
        #expect(zeroInset == floor)
        #expect(zeroInset == 12)

        // Exact clamp boundary (floor + targetOffset = 67): equals -targetOffset.
        let boundary = BroLayoutMetrics.minimizedFabBottomPadding(safeAreaBottom: floor + targetOffset)
        #expect(boundary == -targetOffset)
        #expect(boundary == -55)
    }

    // MARK: - BroLayoutMetrics.minimizedFabVerticalOffset

    @Test func minimizedFabVerticalOffsetMatchesExpandedMinusMinimizedBottomPadding() {
        let floor = BroLayoutMetrics.fabMinimizedBottomFloor
        let targetOffset = BroLayoutMetrics.fabMinimizedTargetOffset

        // Face ID iPhone (e.g., iPhone 18 Pro safeAreaBottom = 83): 16 - (-55) = 71pt downward offset.
        #expect(BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: 83) == 71)

        // Compact / 0pt home-indicator iPhone (safeAreaBottom = 49): 16 - (-37) = 53pt downward offset.
        #expect(BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: 49) == 53)

        // Zero safe-area bottom inset: 16 - 12 = 4pt downward offset (keeps FAB 12pt above bottom edge).
        #expect(BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: 0) == 4)

        // Exact clamp boundary (floor + targetOffset = 67): 16 - (-55) = 71pt.
        #expect(BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: floor + targetOffset) == 71)
    }

    // MARK: - BroTabBarTapObserverController

    @Test @MainActor func tabBarTapObserverDoesNotDuplicateRecognizersAndDetachesCleanly() {
        let tabBar = UITabBar()
        let unrelated = UITapGestureRecognizer()
        tabBar.addGestureRecognizer(unrelated)

        let first = BroTabBarTapObserverController()
        let second = BroTabBarTapObserverController()

        first.attach(to: tabBar)
        first.attach(to: tabBar)
        second.attach(to: tabBar)

        let broRecognizers = (tabBar.gestureRecognizers ?? []).compactMap { $0 as? BroTabBarTapGestureRecognizer }
        #expect(broRecognizers.count == 1)

        let attached = broRecognizers[0]
        #expect(attached.cancelsTouchesInView == false)
        #expect(attached.delaysTouchesBegan == false)
        #expect(attached.delaysTouchesEnded == false)
        #expect(first.gestureRecognizer(attached, shouldRecognizeSimultaneouslyWith: unrelated) == true)

        // Detaching second (which did not attach) leaves first's recognizer intact.
        second.detach()
        let afterSecondDetach = (tabBar.gestureRecognizers ?? []).compactMap { $0 as? BroTabBarTapGestureRecognizer }
        #expect(afterSecondDetach.count == 1)

        // Detaching first removes only its recognizer and preserves unrelated recognizers.
        first.detach()
        let afterFirstDetach = (tabBar.gestureRecognizers ?? []).compactMap { $0 as? BroTabBarTapGestureRecognizer }
        #expect(afterFirstDetach.isEmpty)
        #expect(tabBar.gestureRecognizers?.contains(where: { $0 === unrelated }) == true)
    }

    @Test @MainActor func tabBarTapObserverFindsNestedTabBarController() {
        let root = UIViewController()
        let nav = UINavigationController()
        let tabController = UITabBarController()

        root.addChild(nav)
        nav.didMove(toParent: root)
        nav.setViewControllers([tabController], animated: false)

        #expect(BroTabBarTapObserverController.findTabBarController(from: root) === tabController)
        #expect(BroTabBarTapObserverController.findTabBarController(from: UIViewController()) == nil)
    }

    @Test @MainActor func tabBarTapObserverBindsNativeStateAndDetachesPanAndTapRecognizers() {
        let state = BroTabBarCollapseState()
        let tabController = UITabBarController()
        let observer = BroTabBarTapObserverController()

        #expect(BroTabBarTapObserverController.nativeCollapsedState(for: tabController.tabBar) == nil)
        #expect(state.hasNativeTabBarObserver == false)

        observer.bind(collapseState: state)
        #expect(state.hasNativeTabBarObserver == false)

        observer.attach(to: tabController)
        observer.attach(to: tabController)
        #expect(state.hasNativeTabBarObserver == true)

        let tapRecognizers = (tabController.tabBar.gestureRecognizers ?? []).compactMap { $0 as? BroTabBarTapGestureRecognizer }
        let panRecognizers = (tabController.view.gestureRecognizers ?? []).compactMap { $0 as? BroTabBarScrollPanGestureRecognizer }
        #expect(tapRecognizers.count == 1)
        #expect(panRecognizers.count == 1)

        observer.detach()
        #expect(state.hasNativeTabBarObserver == false)
        #expect(state.isDisplayLinkActive == false)
        let remainingTaps = (tabController.tabBar.gestureRecognizers ?? []).compactMap { $0 as? BroTabBarTapGestureRecognizer }
        let remainingPans = (tabController.view.gestureRecognizers ?? []).compactMap { $0 as? BroTabBarScrollPanGestureRecognizer }
        #expect(remainingTaps.isEmpty)
        #expect(remainingPans.isEmpty)
    }
}
