import SwiftUI
import SwiftData
import UserNotifications
import KlimaCore

@main
struct KlimaBilanzApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var launch: AppLaunch

    init() {
        LaunchTrace.mark("app.init")
        LaunchTrace.shared.startStallMonitor()
        // MARK: Diagnostics – launch timing starts here (Einstellungen › Diagnose & Stabilität).
        DiagnosticsService.shared.markLaunchStart()
        let launch: AppLaunch
        #if DEBUG || !APPSTORE
        if let screen = LaunchMode.screenshotScreen {
            // Deterministic, isolated state for CI screenshots.
            let settings = AppSettings(defaults: UserDefaults(suiteName: "screenshots") ?? .standard)
            settings.onboardingCompleted = screen != "onboarding"
            settings.hapticsEnabled = false
            settings.autoUpdateCheck = false
            launch = AppLaunch(store: Self.screenshotStore(for: screen)) { AppState(settings: settings) }
        } else if LaunchMode.isPerf {
            // MARK: Diagnostics – CI performance tests: the normal tab interface with in-memory demo data.
            let settings = PerfMode.makeSettings()
            let container = DataSchema.makeInMemoryContainer()
            PerfMode.seed(into: container.mainContext, settings: settings)
            launch = AppLaunch(store: StoreLoader(container: container)) { AppState(settings: settings) }
        } else {
            launch = AppLaunch(store: StoreLoader()) { AppState() }
        }
        #else
        launch = AppLaunch(store: StoreLoader()) { AppState() }
        #endif
        LaunchTrace.mark("app.ready")
        _launch = State(initialValue: launch)
        AppDelegate.launch = launch
        DiagnosticsService.shared.start(mode: LaunchMode.isScreenshot ? .screenshot : (LaunchMode.isPerf ? .perf : .standard))
    }

    var body: some Scene {
        WindowGroup {
            LaunchGate(launch: launch)
        }
    }

    #if DEBUG || !APPSTORE
    /// In-memory demo data – or, for the recovery screens, a fixed phase without any store.
    @MainActor
    private static func screenshotStore(for screen: String) -> StoreLoader {
        switch screen {
        case "storeLocked":
            return StoreLoader(previewPhase: .waitingForUnlock)
        case "storeFailed", "storeRecoveryBackup":   // MARK: data – storeRecoveryBackup: with „Aus Sicherung wiederherstellen“
            return StoreLoader(previewPhase: .failed(.init(kind: .unreadable, detail: "NSCocoaErrorDomain 134110 → NSCocoaErrorDomain 134100",
                                                           backup: URL(filePath: "/tmp/StoreBackups/20261009-174512-fehler"),
                                                           backupFiles: [])))
        default:
            let container = DataSchema.makeInMemoryContainer()
            if screen != "onboarding" { DemoData.seed(into: container.mainContext) }
            return StoreLoader(container: container)
        }
    }
    #endif
}

/// The store plus the app state. The app state is created once the store is open: in a launch before the first unlock
/// after a restart, UserDefaults and the Keychain read as empty too, and settings built from them would show onboarding.
@Observable
@MainActor
final class AppLaunch {
    let store: StoreLoader
    private(set) var app: AppState?
    private let makeAppState: () -> AppState

    init(store: StoreLoader, makeAppState: @escaping () -> AppState) {
        self.store = store
        self.makeAppState = makeAppState
        store.onOpen = { [weak self] container, event in self?.storeDidOpen(container, event) }
        store.start()
    }

    private func storeDidOpen(_ container: ModelContainer, _ event: StoreLoader.OpenEvent) {
        if self.app == nil { BackupSettingsSnapshot.applyPendingIfNeeded() }   // MARK: data – a restore's settings, before the stores read them
        let app = self.app ?? makeAppState()
        self.app = app
        #if !NOACCOUNTS   // MARK: cloud
        app.account.attach(container.mainContext, app: app)
        // The rows are gone from this device: a signed-in account downloads everything again (the pull cursors would otherwise only
        // fetch changes newer than the last sync).
        if event == .startedFresh { app.account.storeWasReset() }
        #endif
    }
}

/// RootView with the open store – or the loading / recovery screen while there is none. Nothing below RootView
/// (widget refresh, quick-log ingest, sync, onboarding) runs before the user's real store is open.
private struct LaunchGate: View {
    let launch: AppLaunch
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let app = launch.app, let container = launch.store.container {
                RootView()
                    .environment(app)
                    .modelContainer(container)
            } else {
                StoreRecoveryView(store: launch.store)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { launch.store.retryIfNeeded() }
        }
    }
}

/// Notification handling (foreground banners, the "Erfassen" action of trip suggestions, routing a tap to its tab).
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static var launch: AppLaunch?
    /// nil until the store is open (see AppLaunch).
    @MainActor static var appState: AppState? { launch?.app }
    @MainActor static var container: ModelContainer? { launch?.store.container }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationCategories.registerAll()   // all categories at once (trip suggestions, Live verfolgen)
        #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3: Info.plist does not list the task there, and iOS ends an app that registers an unlisted one
        FollowBackgroundRefresh.register()     // must happen before launch finishes (docs/OEBB_LIVE.md §R8)
        // MARK: exitalarm – saved alarms come back before anything else: a relaunch for a geofence entry (launchOptions .location)
        // must find the engine ready to receive the region event. Nothing is asked here; nothing runs without an armed alarm.
        MainActor.assumeIsolated { ExitAlarmService.shared.restoreIfNeeded() }
        #endif
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // MARK: automation – a rule notice in the open app is a toast (and is checked once more), not a banner
        if let incoming = AutoIncoming(notification) { return await AutoRunner.shared.presentInApp(incoming) }
        // Alarme einsehen (docs/ROUTES_ALARMS.md §2): a notice shown in the app goes into the on-device history.
        let notice = NoticeHistoryStore.notice(from: notification)
        await MainActor.run { NoticeHistoryStore.record(notice) }
        return [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let category = response.notification.request.content.categoryIdentifier
        let identifier = response.notification.request.identifier
        let action = response.actionIdentifier
        await MainActor.run {
            #if !NOLIVE
            // "Nicht mehr verfolgen" works even when the store is not open yet: it only ends the follow.
            if category == NotificationCategories.followNotice, action == NotificationCategories.followStop {
                LiveFollowTracker.shared.stop()
                return
            }
            // MARK: exitalarm – "Quittieren" and "5 Min später" work without the store; a tap on the notice shows the full-screen moment.
            if category == NotificationCategories.exitAlarm {
                ExitAlarmService.shared.handleNotification(action: action, userInfo: response.notification.request.content.userInfo)
                ExitAlarmWindow.shared.update()
                return
            }
            #endif
            // A response right after the first unlock can arrive before the scene retried opening the store.
            AppDelegate.launch?.store.retryIfNeeded()
            guard let app = AppDelegate.appState, AppDelegate.container != nil else { return }
            if let incoming = AutoIncoming(response.notification) {   // MARK: automation – Fahrt erfassen, Regel ansehen, Kurzbefehl
                AutoRunner.shared.handleResponse(incoming, action: action, app: app)
                return
            }
            #if !NOLIVE
            if category == NotificationCategories.followNotice {
                switch action {
                case NotificationCategories.followLog:
                    app.presentAddTripFromOutside()        // "Fahrt erfassen"
                default:
                    app.selectedTab = .planner             // "Details öffnen" and a tap on the notice
                    if action == NotificationCategories.followDetails { LiveFollowTracker.shared.requestDetail() }
                }
                return
            }
            #endif
            if category == TripDetectionService.notificationCategory {
                app.selectedTab = .overview   // MARK: tripdetect – the inbox "Fahrten-Vorschläge" is on the Übersicht
                return
            }
            guard action == UNNotificationDefaultActionIdentifier else { return }
            if identifier.hasPrefix("renewal.") || identifier.hasPrefix(AlarmIdentifier.objectionPrefix)
                || identifier.hasPrefix(AlarmIdentifier.letterPrefix) {   // MARK: ticketletters – the deadline reminders of a letter
                app.selectedTab = .ticket            // "Morgen läuft dein Ticket ab", "Dein Verlängerungsbrief kommt bald"
            } else if identifier.hasPrefix(AlarmIdentifier.routePrefix) {
                #if NOLIVE
                app.selectedTab = .overview          // "Abfahrt in 10 Min" of a saved route: where one tap logs the ride
                #else
                app.selectedTab = .planner           // MARK: routes – "Abfahrt in 10 Min" of a saved route: the planner
                #endif
            } else if identifier == "weekly.summary" || identifier.hasPrefix("breakeven.") {
                app.selectedTab = .overview          // "Deine Woche mit den Öffis", "… hat sich rentiert"
            }
        }
    }
}
