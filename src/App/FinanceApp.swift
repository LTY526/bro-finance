import Domain
import SwiftUI

@main
struct FinanceApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var privacy: PrivacyLock
    @State private var launch: Result<AppModel, Error>
    @State private var styleDebug = StyleDebugStore.shared
    @State private var appearance = AppearanceStore.shared
    @State private var fxSync = FXSyncSettings.shared
    @State private var autoBackup = AutoBackupSettings.shared

    init() {
        let lock = PrivacyLock()
        _privacy = State(initialValue: lock)
        AppSessionRegistry.register(privacy: lock)
        _launch = State(initialValue: Result { try AppModel.open() })
        BroFinanceShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if privacy.isLocked {
                    LockedView()
                } else {
                    content
                }
            }
            .environment(privacy)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    if !privacy.isLocked, case .success(let model) = launch {
                        autoBackup.runInBackground(ledger: model.ledger)
                    }
                    privacy.background()
                }
            }
            .environment(styleDebug)
            .environment(appearance)
            .environment(fxSync)
            .environment(autoBackup)
            .preferredColorScheme(appearance.mode.colorScheme)
            .registryTheme(.finance(appearance: appearance, styleDebug: styleDebug))
            .tint(appearance.resolvedAccent(styleDebug: styleDebug))
        }
    }

    @ViewBuilder private var content: some View {
        switch launch {
        case .success(let model):
            AppShell()
                .modifier(ScheduleLifecycle(model: model))
                .environment(model)
        case .failure(let error):
            ContentUnavailableView {
                Label("Couldn’t open your ledger", systemImage: "lock.doc")
            } description: {
                Text(error.localizedDescription)
            } actions: {
                Button("Try again") { launch = Result { try AppModel.open() } }
                    .buttonStyle(.registry)
            }
            .padding()
        }
    }
}

extension EnvironmentValues {
    @Entry var scheduleToday: Date = .now
}

private struct ScheduleLifecycle: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.calendar) private var calendar
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AutoBackupSettings.self) private var autoBackup
    @Environment(FXSyncSettings.self) private var fxSync
    @State private var today = Date.now
    @State private var errorMessage: String?
    let model: AppModel

    private struct ReminderState: Equatable {
        let schedules: [RecurringSchedule]
        let hideBalances: Bool
        let today: Date
    }

    func body(content: Content) -> some View {
        let ledger = model.ledger
        let autoDue = Set(ledger.schedules.filter {
            $0.autoPost && $0.isActive && calendar.startOfDay(for: $0.nextDueDate) <= today
        }.map(\.id))
        content
            .environment(\.scheduleToday, today)
            .onChange(of: scenePhase, initial: true) {
                if scenePhase == .active { refresh() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
            .onChange(of: autoDue) { old, new in
                if !new.isSubset(of: old) { postDue() }
            }
            .task(id: ReminderState(schedules: ledger.schedules, hideBalances: privacy.hideBalances, today: today)) {
                do {
                    try await ScheduleReminderService.synchronize(ledger: ledger, hideBalances: privacy.hideBalances,
                                                                 calendar: calendar)
                } catch {
                    if !Task.isCancelled { errorMessage = error.localizedDescription }
                }
            }
            .alert("Couldn’t update schedules", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
    }

    private func refresh() {
        today = .now
        do {
            try model.reload()
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        postDue()
        autoBackup.runScheduledIfDue(ledger: model.ledger)
        Task { await fxSync.syncIfDue(into: model) }
    }

    private func postDue() {
        do { try model.processAutoPostSchedules(asOf: today, calendar: calendar) }
        catch { errorMessage = error.localizedDescription }
    }
}
