import SwiftUI
import Combine
import SwiftData
import KlimaCore

/// Top-level switch between onboarding and the main tab interface, plus global sheets/overlays.
struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Query(filter: #Predicate<TicketEntity> { $0.deletedAt == nil }) private var tickets: [TicketEntity]
    #if !NOACCOUNTS
    @State private var showsAccountSwitch = false
    #endif
    @State private var showsWhatIf = false   // MARK: whatif – klimabilanz://whatif
    /// The scene was in the background since the last activation. A plain .inactive → .active (Control Center,
    /// Notification Center, a system alert, the app switcher, the launch itself) is no return to the app.
    @State private var returnedFromBackground = false

    var body: some View {
        @Bindable var app = app
        #if !APPSTORE
        @Bindable var updates = app.updates
        #endif

        Group {
            #if DEBUG || !APPSTORE
            if let screen = LaunchMode.screenshotScreen {
                ScreenshotRouter(screen: screen)
            } else {
                content
            }
            #else
            content
            #endif
        }
        .appearanceSwitchHost()   // MARK: themes – Farbe, Bewegung, Zahlen switch once Einstellungen has closed
        .environment(\.ambientSkyPaused, isCoveredByAppSheet)
        .animation(MotionPolicy.isStatic ? nil : .smooth(duration: 0.5), value: app.settings.onboardingCompleted)   // MARK: review-themes
        // MARK: global – the placeholder cross-fades in and out (it used to cut). The fade-out is over long before the
        // rows are replaced (LocalDataReplacement waits 0,35 s), so no fading screen reads a deleted model.
        .animation(MotionPolicy.isStatic ? nil : Motion.crossfade, value: app.replacement.isRunning)
        .sheet(item: $app.tripDraft) { draft in
            TripEditorView(draft: draft)
                .viaScreenshotTypeSize()   // MARK: via – addTripViaAX
        }
        #if !APPSTORE
        .sheet(isPresented: $updates.isPresentingSheet) {
            UpdateSheet()
                .interactiveDismissDisabled(app.updates.isRequired)
        }
        #endif
        .sheet(isPresented: $showsWhatIf) { WhatIfSheet() }   // MARK: whatif
        .yearReviewHost()   // MARK: yearreview – the year story's full-screen cover (docs/YEAR_REVIEW.md)
        #if DEBUG || !APPSTORE
        .perfPresentHost()  // MARK: quality – -KBPerfPresent / -KBPerfTour feature screens (perf mode only)
        #endif
        .overlay(alignment: .top) {
            ToastOverlay()
        }
        #if !NOACCOUNTS
        .alert("Anderes Konto angemeldet", isPresented: $showsAccountSwitch, presenting: app.sync.pendingAccountSwitch) { change in
            Button("Daten dieses iPhones übernehmen") {
                Task {
                    await app.sync.mergeLocalDataIntoAccount(context: context, auth: app.auth)
                    Repository(context: context, app: app).refreshWidgets()
                }
            }
            Button(change.unsyncedItemCount > 0 ? "Durch Konto ersetzen (\(change.unsyncedItemCount) ungesichert)" : "Durch Daten des Kontos ersetzen",
                   role: .destructive) {
                Task {
                    // MARK: data – the device's data first; MARK: review-daten – without that copy nothing is replaced, the question comes again
                    guard await AutoBackupService.shared.safetyBackup(.beforeDelete, container: context.container).allowsDestructiveStep else {
                        app.showToast("exclamationmark.triangle.fill", "Nichts ersetzt", "Die Sicherung davor ging nicht – ist der Speicher voll?", haptic: .warning)
                        updateAccountSwitchAlert(afterDismissal: true)
                        return
                    }
                    await app.sync.discardLocalDataAndSync(context: context, auth: app.auth)
                    Repository(context: context, app: app).refreshWidgets()
                }
            }
            Button("Abbrechen – abmelden", role: .cancel) {
                Task { await app.sync.cancelAccountSwitch(auth: app.auth) }
            }
        } message: { change in
            Text(Self.accountSwitchMessage(change))
        }
        .onChange(of: app.sync.pendingAccountSwitch, initial: true) { _, _ in
            updateAccountSwitchAlert(afterDismissal: false)
        }
        .onChange(of: isCoveredByAppSheet) { _, covered in
            if !covered { updateAccountSwitchAlert(afterDismissal: true) }
        }
        #endif
        .onChange(of: tickets.isEmpty, initial: true) { _, isEmpty in
            // Tickets came from the account (reinstall, new iPhone) or from a backup loaded on the welcome page: the setup is done –
            // onboarding would add a second ticket starting today. finish() sets the flag in the same turn as its ticket, so this skips it.
            guard !isEmpty, !app.settings.onboardingCompleted, !LaunchMode.isSandboxed else { return }
            app.settings.onboardingCompleted = true
            app.showToast(AppFlavor.dataLoadedSymbol, "Willkommen zurück", "Deine Daten wurden geladen")
        }
        #if !NOACCOUNTS
        .onChange(of: app.auth.phase) { old, new in
            // Signed in during onboarding (welcome step): fetch the account's data right away (see above).
            guard case .signingIn = old, new == .signedIn, !app.settings.onboardingCompleted, !LaunchMode.isSandboxed else { return }
            Task { await app.sync.sync(context: context, auth: app.auth) }
        }
        #endif
        .preferredColorScheme(app.settings.appearance.colorScheme)
        .tint(Theme.accent)
        .diagnosticsNavigationTracking() // MARK: Diagnostics – breadcrumbs (tab, global sheets)
        .onOpenURL { url in handleDeepLink(url) }
        .onReceive(NotificationCenter.default.publisher(for: QuickLogQueue.didEnqueue).receive(on: RunLoop.main)) { _ in
            handleExternalRequests()
        }
        .rideActivityHost()  // MARK: live
        .tripRecorderHost()  // MARK: tripdetect – the full-screen recording screen ("Fahrt aufzeichnen")
        .autoRulesSheetHost()  // MARK: automation – „Regel ansehen“ from a rule notice opens the rule list
        .timeBalanceLinkHost()  // MARK: timebalance – klimabilanz://timebalance opens the Zeitbilanz in a sheet
        .delayDiaryLinkHost()  // MARK: delaydiary – klimabilanz://delays opens the Verspätungs-Tagebuch in a sheet
        .calendarSettingsHost()  // MARK: calendarsuggestions – klimabilanz://calendar and „Anpassen“ open Kalender-Vorschläge in a sheet
        .featureLinkHost()  // MARK: funktionen – a link to a hidden feature opens its row in Funktionen (docs/FUNCTIONS_HUB.md)
        .task {
            LaunchTrace.mark("root.task")
            #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
            await app.live.start()   // MARK: planner – cached config, connectivity and (with consent) the remote kill switch
            // MARK: follow – a saved "Live verfolgen" comes back (only with consent and not in demo/screenshot runs)
            if !LaunchMode.isSandboxed { LiveFollowTracker.shared.restoreIfNeeded(live: app.live) }
            #endif
            // All Austrian stops + localities (places.bin): built once off the main thread, then every station
            // search (StationIndex façade) covers all ~40.000 stops.
            PlaceIndexLoader.shared.preload()
            let bundled = app.bundled
            PlaceIndexLoader.shared.whenReady { index in bundled.stations.value.attach(places: index) }
            guard !LaunchMode.isSandboxed else { return }
            handleExternalRequests()
            // Nothing below is visible right away: let the first frames and the entrance animations run first.
            try? await Task.sleep(for: .milliseconds(700))
            KBTips.configure()   // MARK: motion – TipKit, once per launch (never in screenshot/perf runs)
            let repo = Repository(context: context, app: app)
            if widgetSnapshotIsStale() { repo.refreshWidgets() }   // date-dependent fields; data changes refresh on save
            app.detection.migrateLegacy(into: repo)   // MARK: tripdetect – open suggestions of the earlier geofence version move into the inbox
            repo.pruneDecidedCandidates()   // MARK: tripdetect – stale proposals and old decisions go, with or without the background detection
            if app.detection.isEnabled {
                repo.configureTripDetection()
                app.detection.requestEvaluation(after: .seconds(1))
            }
            if app.settings.autoUpdateCheck { await app.refreshRemoteContent() }
            #if !NOACCOUNTS
            await Diagnostics.measureAsync("Sync") { await app.sync.sync(context: context, auth: app.auth) }
            #endif
            repo.refreshWidgets()
            await SavedRouteReminders.reconcile(context: context)   // MARK: routes – a route deleted by sync stops reminding
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard !LaunchMode.isSandboxed else { return }
            switch phase {
            case .background:
                returnedFromBackground = true
                AutoBackupService.shared.runIfDue(container: context.container)   // MARK: data – „Tägliche Sicherung“ (docs/DATA_HUB.md §4)
            case .active:
                // MARK: dashboardTicket – an expired pinned ticket year gives way to the running one (checked once a day).
                if TktSelection.releaseStalePin(tickets: tickets, app: app) {
                    Repository(context: context, app: app).refreshWidgets()
                }
                // Cheap, and needed on every activation: quick logs and "Fahrt erfassen" from Control Center / widgets.
                handleExternalRequests()
                #if !NOLIVE
                ExitAlarmService.shared.sceneBecameActive()   // MARK: exitalarm – the clock ran while the app slept
                #endif
                AutoRunner.shared.sceneBecameActive(context: context, app: app)   // MARK: automation – log what iOS delivered, plan again
                Task { await CommuteLogQueue.ingest(context: context, app: app) }   // MARK: commute – Siri's queued „Pendelfahrt erfassen“
                // MARK: routes – reminders of routes that are gone (deleted here or on another device) do not fire
                Task { await SavedRouteReminders.reconcile(context: context) }
                // MARK: ai – the Sunday recap text is written here, in the foreground (docs/LOCAL_AI.md §3)
                if app.settings.weeklySummaryEnabled {
                    let weekTrips = Repository(context: context, app: app).liveTrips().map(\.record)
                    Task { await app.refreshWeeklySummary(trips: weekTrips) }
                }
                #if !NOLIVE
                // MARK: widgets – the station list (offline) and, with consent and at most every 15 min, the live caches
                let favorites = Repository(context: context, app: app).liveFavorites()
                WidgetCacheSync.stationsDidChange(favorites: favorites, homeStationID: app.settings.homeStationID, stations: app.stations)
                Task { await WidgetCacheSync.refreshLive(live: app.live, favorites: favorites, stations: app.stations,
                                                         homeStationID: app.settings.homeStationID) }
                #endif
                guard returnedFromBackground else { return }
                returnedFromBackground = false
                Task { await refreshAfterReturn() }
            default:
                break
            }
        }
        .onAppear { LaunchTrace.mark("root.appear") }
    }

    /// The placeholder while data is replaced, the onboarding, or the tabs.
    @ViewBuilder
    private var content: some View {
        if app.replacement.isRunning {
            // Every local row is being replaced (account data, "Alles löschen"): no screen may still hold one of
            // them – SwiftData traps when a view reads a deleted model (LocalDataReplacement).
            DataReplacementView()
                .transition(.opacity)
        } else if !app.settings.onboardingCompleted || tickets.isEmpty {
            if app.isAccountLoaded {
                OnboardingFlow()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            } else {
                // The welcome step decides once whether you are signed in: wait the moment the Keychain read
                // takes (off the main thread, see AuthService) under the welcome sky.
                AmbientBackground(style: colorScheme == .dark ? .onboarding : .standard, glow: 0.95)
            }
        } else {
            MainTabView()
                .id(app.settings.look.revision)   // MARK: themes – Look & Feel applied: every tab is built again (cross-fade)
                .transition(.opacity)
        }
    }

    /// One of the app-level sheets is up (RootView's own, or Einstellungen / Gipfelbuch, presented by a tab).
    private var isCoveredByAppSheet: Bool {
        app.tripDraft != nil || app.isShowingSettings || app.isShowingAchievements || app.isShowingUpdate
            || app.yearReviewRequest != nil   // MARK: yearreview – the story's cover
    }

    /// Back from the background: remote content, sync, detection regions and – only if something changed – widgets.
    private func refreshAfterReturn() async {
        let catalogVersion = app.catalog.version
        if app.settings.autoUpdateCheck { await app.refreshRemoteContent() }
        #if !NOACCOUNTS
        await Diagnostics.measureAsync("Sync") { await app.sync.sync(context: context, auth: app.auth) }
        #endif
        let repo = Repository(context: context, app: app)
        if app.detection.isEnabled {   // favourites and trips may have changed
            repo.configureTripDetection()
            app.detection.requestEvaluation(after: .seconds(1))   // MARK: tripdetect – a stay may have settled while the app slept
        }
        if app.catalog.version != catalogVersion || widgetSnapshotIsStale() { repo.refreshWidgets() }
    }

    /// The widget snapshot follows every save already; it is out of date only on a new day or after a sync.
    private func widgetSnapshotIsStale() -> Bool {
        guard let snapshot = WidgetSnapshot.load() else { return true }
        if !Calendar.vienna.isDateInToday(snapshot.generatedAt) { return true }
        #if !NOACCOUNTS
        if let lastSync = app.sync.lastSync, lastSync > snapshot.generatedAt { return true }
        #endif
        return false
    }

    #if !NOACCOUNTS
    /// The account-switch decision is a RootView alert, which SwiftUI cannot show over a sheet. Signing in happens in
    /// Einstellungen (a sheet), so that closes first; other sheets are waited for (`isCoveredByAppSheet`).
    private func updateAccountSwitchAlert(afterDismissal: Bool) {
        guard app.sync.pendingAccountSwitch != nil, !LaunchMode.isSandboxed else {
            showsAccountSwitch = false
            return
        }
        guard !showsAccountSwitch else { return }
        if app.isShowingSettings {
            app.isShowingSettings = false   // → onChange(of: isCoveredByAppSheet) comes back here
            return
        }
        guard !isCoveredByAppSheet else { return }
        guard afterDismissal else {
            showsAccountSwitch = true
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))   // the sheet's dismissal animation
            if app.sync.pendingAccountSwitch != nil, !isCoveredByAppSheet { showsAccountSwitch = true }
        }
    }

    private static func accountSwitchMessage(_ change: SyncService.AccountSwitch) -> String {
        let previous = change.previousEmail ?? "einem anderen Konto"
        let current = change.newEmail ?? "einem neuen Konto"
        var text = "Auf diesem iPhone liegen \(change.localItemCount) Einträge von \(previous). Du bist jetzt mit \(current) angemeldet. "
        text += "Sollen sie in dieses Konto übernommen oder durch die Daten des Kontos ersetzt werden?"
        if change.unsyncedItemCount > 0 {
            text += " \(change.unsyncedItemCount) Änderungen wurden noch nicht gesichert und gehen beim Ersetzen verloren."
        }
        return text
    }
    #endif

    /// Pending quick logs (widgets/Siri) and "open add trip" requests from App Intents.
    private func handleExternalRequests() {
        let added = Repository(context: context, app: app).ingestQuickLogs()
        if added > 0 {
            app.showToast("checkmark.circle.fill", added == 1 ? "Fahrt erfasst" : "\(added) Fahrten erfasst", "über Widget oder Siri")
        }
        #if !NOLIVE
        WidgetCacheSync.consumeLiveFollowRequest(app: app)   // MARK: widgets – Live verfolgen on / off from the control
        #endif
        if AppGroup.defaults.bool(forKey: OpenAddTripIntent.pendingKey) {
            AppGroup.defaults.removeObject(forKey: OpenAddTripIntent.pendingKey)
            app.presentAddTripFromOutside()
        }
    }

    /// klimabilanz://add · klimabilanz://add?from=<stationID>&to=<stationID>
    /// klimabilanz://log?favorite=<uuid> · klimabilanz://tab/<overview|trips|stats|ticket|planner> · klimabilanz://update
    /// klimabilanz://plan?from=…&to=…&at=<ISO8601>&arr=0|1 · klimabilanz://board?station=<stationID>   // MARK: planner
    /// klimabilanz://radar – the Zug-Radar   // MARK: widgets
    /// klimabilanz://year[/2026|/ticket] – the year story   // MARK: yearreview
    /// klimabilanz://whatif – „Was wäre wenn?“   // MARK: whatif
    /// klimabilanz://timebalance – „Zeitbilanz“   // MARK: timebalance
    /// klimabilanz://delays – „Verspätungs-Tagebuch“   // MARK: delaydiary
    /// klimabilanz://calendar – „Kalender-Vorschläge“   // MARK: calendarsuggestions
    private func handleDeepLink(_ url: URL) {
        guard url.scheme == AppConfig.urlScheme else { return }
        if url.host() != "delays", DelayDiaryLink.shared.closeForLink() {   // MARK: review-delaydiary – the diary's sheet closes first
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(450)); handleDeepLink(url) }
            return
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        switch url.host() {
        case "add":
            var draft = TripDraft()
            draft.fromStationID = value("from")
            draft.toStationID = value("to")
            app.presentAddTripFromOutside(draft)
        case "log":
            guard let id = value("favorite").flatMap(UUID.init(uuidString:)) else { return }
            let repo = Repository(context: context, app: app)
            if let fav = repo.liveFavorites().first(where: { $0.id == id }) {
                repo.logFavorite(fav)
                app.showToast("checkmark.circle.fill", "Fahrt erfasst", "\(fav.displayTitle) · \(Format.euroPrecise(fav.valuePerLog))")   // MARK: trips · review-themes – cents like the same toast in Fahrten
            }
        case "tab":
            if let tab = AppTab(rawValue: url.lastPathComponent) { app.selectedTab = tab }
        #if !NOLIVE   // without live data these links just open the app
        // MARK: planner – klimabilanz://plan?from=<stationID|name>&to=<stationID|name>&at=<ISO8601>&arr=0|1 · klimabilanz://board?station=<id>
        case "plan":
            guard let link = PlannerLink.parse(url) else { return }   // from + to required; via stops, at, arr
            app.selectedTab = .planner
            app.planner.handleDeepLink(link)
        case "board":
            app.selectedTab = .planner
            if let station = value("station") { app.planner.showBoard(stationID: station) }
        // MARK: widgets – the Zug-Radar (widget and control; PlannerRootView presents it)
        case "radar":
            app.selectedTab = .planner
            app.planner.radarRequested = true
        #endif
        #if !APPSTORE
        case "update":
            Task { await app.updates.checkIfDue(force: true) }
        #endif
        case "whatif":   // MARK: whatif
            showsWhatIf = true
        case "timebalance":   // MARK: timebalance – Was-wäre-wenn and the app-level sheets close first (like klimabilanz://year)
            let closesWhatIf = showsWhatIf
            showsWhatIf = false
            if TimeBalanceRelease.isLive { TimeBalanceLink.shared.open(closing: app, afterSheet: closesWhatIf) }
        case "delays":   // MARK: delaydiary – like klimabilanz://timebalance (Was-wäre-wenn and the app-level sheets close first)
            let closesWhatIf = showsWhatIf
            showsWhatIf = false
            DelayDiaryLink.shared.open(closing: app, afterSheet: closesWhatIf)
        case "calendar":   // MARK: calendarsuggestions – klimabilanz://calendar: Einstellungen › Kalender-Vorschläge (app-level sheets and Was-wäre-wenn close first)
            let closesWhatIf = showsWhatIf
            showsWhatIf = false
            CalendarSuggestionStore.shared.openSettingsFromLink(closing: app, afterSheet: closesWhatIf)
        case "commute":   // MARK: commute – klimabilanz://commute: the card pulses, or the setup opens (docs/COMMUTE.md §1)
            app.selectedTab = .overview
            CommuteModel.shared.openFromLink(closing: app)
        // MARK: yearreview – klimabilanz://year · /2026 · /ticket (Jahresrückblick; also the widget's tap)
        case "year":
            // A cover cannot be presented over the open Was-wäre-wenn sheet (it would stay pending): that closes first.
            let closesWhatIf = showsWhatIf
            showsWhatIf = false
            Task { @MainActor in
                if closesWhatIf { try? await Task.sleep(for: .milliseconds(450)) }
                app.handleYearReviewLink(url)
            }
        default:
            break
        }
    }
}

/// The main interface: Liquid Glass tab bar; the last tab is the search-role „Fahrplan“ (docs/OEBB_LIVE.md §E1) – where the build
/// has live data.
struct MainTabView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        // MARK: planner – `Tab(role: .search)` with the planner's own search field (bottom of the tab bar on iOS 26).
        @Bindable var app = app
        TabView(selection: $app.selectedTab) {
            Tab(AppTab.overview.title, systemImage: AppTab.overview.symbol, value: AppTab.overview) {
                DashboardView()
            }
            Tab(AppTab.trips.title, systemImage: AppTab.trips.symbol, value: AppTab.trips) {
                TripsView()
            }
            Tab(AppTab.stats.title, systemImage: AppTab.stats.symbol, value: AppTab.stats) {
                StatisticsView()
            }
            Tab(AppTab.ticket.title, systemImage: AppTab.ticket.symbol, value: AppTab.ticket) {
                TicketView()
            }
            #if !NOLIVE
            Tab(AppTab.planner.title, systemImage: AppTab.planner.symbol, value: AppTab.planner,
                role: PlannerModel.navigationStyle == .searchTab ? .search : nil) {
                PlannerRootView()
            }
            #endif
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        #if !NOLIVE
        .plannerTabSearch()   // MARK: planner
        // MARK: scotty – „Live verfolgen“: the active trip above the tab bar (shown only while a follow runs)
        .liveFollowAccessory(LiveFollowTracker.shared)   // MARK: review-uebersicht – no empty glass capsule while nothing is followed
        #endif
    }
}

#if DEBUG || !APPSTORE   // the CI scenes (LaunchMode)
/// Routes CI screenshot launches (`-KBScreenshot <screen>`) to the right UI state.
struct ScreenshotRouter: View {
    let screen: String
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context

    var body: some View {
        content
            .onAppear { LaunchTrace.mark("screen.appear") }
            .task {
                switch screen {
                case "addTrip", "addTripCategory", "addTripLive", "editorLive": // MARK: tripmeta – addTripCategory; live – addTripLive; planner – editorLive (live price + badge)
                    var draft = TripDraft()
                    draft.fromName = "St. Anton am Arlberg"
                    draft.toName = "Innsbruck Hbf"
                    draft.fromStationID = app.stations.station(named: "St. Anton am Arlberg")?.id
                    draft.toStationID = app.stations.station(named: "Innsbruck Hbf")?.id
                    draft.isRoundTrip = true
                    try? await Task.sleep(for: .milliseconds(600))
                    app.presentAddTrip(draft)
                case "addTripVia", "addTripViaAX": // MARK: via – editor with two via stops and the price (AX5: largest text)
                    var draft = TripDraft()
                    let stations = app.stations
                    let from = stations.station(named: "Innsbruck Hbf"), to = stations.station(named: "Bregenz")
                    draft.fromStationID = from?.id
                    draft.toStationID = to?.id
                    draft.fromName = from?.name ?? "Innsbruck Hbf"
                    draft.toName = to?.name ?? "Bregenz"
                    draft.via = ["Landeck-Zams", "Feldkirch"].compactMap { stations.station(named: $0).map(TripVia.init) }
                    try? await Task.sleep(for: .milliseconds(600))
                    app.presentAddTrip(draft)
                #if !APPSTORE
                case "update":
                    try? await Task.sleep(for: .milliseconds(600))
                    app.updates.presentSample()
                #endif
                case "tripEdit": // MARK: trips – "Fahrt bearbeiten": a trip without tariff data keeps its saved price
                    try? await Task.sleep(for: .milliseconds(600))
                    let trips = Repository(context: context, app: app).liveTrips()
                    if let trip = trips.first(where: { $0.fromStationID == nil || $0.toStationID == nil }) ?? trips.first {
                        TripListActions(app: app, context: context).edit(trip)
                    }
                case "tripEditFare": // MARK: trips – an own price that looks off: the plausibility callout in the price card
                    try? await Task.sleep(for: .milliseconds(600))
                    let trip = TripScreenshotSeeds.implausibleFareTrip(context: context, app: app)
                    TripListActions(app: app, context: context).edit(trip)
                default:
                    break
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch screen {
        // MARK: Diagnostics
        case "diagnostics":
            NavigationStack { SetDiagnosticsPage() }
        case "onboarding":
            OnboardingFlow()
        // MARK: settings – the onboarding steps after the welcome page (the habits step with the demo commute)
        case "onboardingTicket", "onboardingValidity", "onboardingHabits", "onboardingReminders", "onboardingDone":
            OnboardingFlow(screenshotStep: OnboardingFlow.screenshotStep(for: screen))
        case "replacingData": // MARK: global – the placeholder while local data is replaced (RootView)
            DataReplacementView()
        case "trips":
            MainTabView().onAppear { app.selectedTab = .trips }
        case "stats", "statsCategories", "statsHonest": // MARK: tripmeta – statsCategories, statsHonest
            MainTabView().onAppear { app.selectedTab = .stats }
        case "ticket", "ticketBottom", "ticketBack": // MARK: dashboardTicket – ticketBottom (scrolled to the end), ticketBack (pass turned over)
            MainTabView().onAppear { app.selectedTab = .ticket }
        case "tripEdit", "tripEditFare": // MARK: trips
            MainTabView().onAppear { app.selectedTab = .trips }
        case "tripsJourney", "journeyDetail", "addTripJourney", "favoritesCombo": // MARK: trips – a demo journey for these launches
            TripScreenshotJourneyHost(screen: screen)
        case "tripDetail":
            NavigationStack {
                if let trip = Repository(context: context, app: app).liveTrips().first {
                    TripDetailView(trip: trip)
                }
            }
        case "tripDetailVia", "tripDetailViaAX": // MARK: via – the newest demo trip with via stops (AX5: largest text)
            NavigationStack {
                if let trip = Repository(context: context, app: app).liveTrips().first(where: { !$0.viaRaw.isEmpty }) {
                    TripDetailView(trip: trip)
                }
            }
            .viaScreenshotTypeSize()
        case "favoriteEdit": // MARK: tripmeta
            NavigationStack { FavoritesManagerView() }
        case "achievements":
            NavigationStack { AchievementsView() }
        case "achievementDetail": // MARK: stats – Gipfelbuch with the detail sheet of its highest medal open
            NavigationStack { AchievementsView(opensDetailForScreenshot: true) }
        case "settings":
            NavigationStack { SettingsView() }
        // MARK: polish-settings – lower parts of the long settings list
        case "settings2", "settings3", "settingsEnd":
            NavigationStack { SettingsView(screenshotScreen: screen) }
        // MARK: settings – Daten with "Demo-Daten entfernen" (the seeded sample year counts as "Demo ansehen")
        case "settingsDemo":
            NavigationStack { SettingsView(screenshotScreen: screen) }
                .task { DemoDataStore.markAllRowsAsDemo(in: context) }
        // MARK: settings – Manuell aktualisieren: nothing loaded, 62 % loaded, verified file ready to share
        #if !APPSTORE
        case let manualScreen where ManualUpdateScreenshotHost.screens.contains(manualScreen):
            ManualUpdateScreenshotHost(screen: manualScreen)
        #endif
        // MARK: settings – the Settings sheet from the dashboard with its toast mirror (kept up for the capture)
        case "settingsToast":
            MainTabView()
                .task {
                    app.selectedTab = .overview
                    try? await Task.sleep(for: .milliseconds(500))
                    app.isShowingSettings = true
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(900))
                        if app.toast == nil {
                            app.showToast("trash.fill", "Favorit gelöscht", "Arbeit", actionTitle: "Rückgängig") {}
                        }
                    }
                }
        // MARK: benefits
        case "benefits", "benefitsHistory", "benefitCatalog", "benefitEditor":
            NavigationStack { PerkBenefitsView() }
                .sheet(isPresented: .constant(screen == "benefitCatalog" || screen == "benefitEditor")) {
                    if screen == "benefitCatalog" {
                        PerkCatalogSheet()
                    } else if let partner = PerkCatalogStore.shared.partner(id: "cat") {
                        NavigationStack { PerkEditorView(mode: .new(partner)) {} }
                    }
                }
        case "passengerRights", "passengerRightsChecklist":
            NavigationStack { PerkPassengerRightsView() }
        case "benefitCard":
            NavigationStack { PerkEntryPreview() }
        case "benefitSettings":
            NavigationStack { PerkSettingsPreview() }
        case "widgets":
            NavigationStack { WidgetGalleryView() }
        // MARK: polish-widgets – lower part of the widget gallery (large + quick log; lock screen + guide)
        case "widgets2":
            NavigationStack { WidgetGalleryView(screenshotSection: .large) }
        case "widgets3":
            NavigationStack { WidgetGalleryView(screenshotSection: .lock) }
        // MARK: widgets – Siri & Kurzbefehle + guide; a favourite tapped in the try-out (checkmark, rolled figures)
        case "widgets4":
            NavigationStack { WidgetGalleryView(screenshotSection: .siri) }
        case "widgetsTryOut":
            NavigationStack { WidgetGalleryView(screenshotSection: .large, screenshotTriesFavorite: true) }
        // MARK: review-widgets – Kontrollzentrum (both controls) and Siri's answer to a favourite quick log
        case "widgetsControls":
            NavigationStack { WidgetGalleryView(screenshotSection: .controls) }
        case "widgetsSiriLog":
            NavigationStack { WidgetGalleryView(screenshotSection: .siri, screenshotSiriPhrase: .favorite) }
        // MARK: work
        case "car", "carDetails", "carSettings", "carSettingsDetails", "carCard", "work", "workDetails", "workSelf",
             "workAssign", "workContribution", "workPDF", "workLogbookPDF":
            WorkScreenshotHost(screen: screen)
        // MARK: ai – on-device assistant: Settings › KI (available, unavailable), Suche in Worten, Warum lohnt sich mein Ticket (demo, no model call)
        case let aiScreen where AIScreenshotHost.screens.contains(aiScreen):
            AIScreenshotHost(screen: aiScreen)
        case let siriScreen where SiriScreenshotHost.screens.contains(siriScreen):   // MARK: siri – Fragen an KlimaBilanz (demo year, no network)
            SiriScreenshotHost(screen: siriScreen)
        #if !NOLIVE
        // MARK: map – the Scotty-style map with every layer on, zoomed to Wien (demo data, no network)
        case "mapLayers":
            RadarView(preset: .layers)
        // MARK: trainsearch – Züge suchen: the field with suggestions, and the runs of RJX 66 (demo data, no network)
        case let trainScreen where TrainSearchScreenshotHost.screens.contains(trainScreen):
            TrainSearchScreenshotHost(screen: trainScreen)
        // MARK: radarheat – the Pünktlichkeit layer: the map, the open panel, a cell, the panel at AX5 (demo trains, no network)
        case let heatScreen where RadarHeatScreenshotHost.screens.contains(heatScreen):
            RadarHeatScreenshotHost(screen: heatScreen)
        // MARK: radarcockpit – the Cockpit-Ansicht: following, from above, free, at AX5, ended, lost (a synthetic train on a synthetic route, no network)
        case let cockpitScreen where CockpitScreenshotHost.screens.contains(cockpitScreen):
            CockpitScreenshotHost(screen: cockpitScreen)
        // MARK: radartime – the Zeitreise: the scrubber at +45 minutes, playing, loading, at AX5 (synthetic trains, no network)
        case let timeScreen where RadarTimeScreenshotHost.screens.contains(timeScreen):
            RadarTimeScreenshotHost(screen: timeScreen)
        // MARK: radar2-radarmodes – Bus, Bim and U-Bahn on the radar: Wien, the zoom hint, the legend, the crowded view, AX5 (synthetic city fleets, no network)
        case let modesScreen where RadarModesScreenshotHost.screens.contains(modesScreen):
            RadarModesScreenshotHost(screen: modesScreen)
        // MARK: radar2-radartrail – Spuren: the Westbahn with two trails, Wien with „Alle“, the note, the trip sheet's delay line, the setting, AX5 (synthetic, no network)
        case let trailScreen where RadarTrailScreenshotHost.screens.contains(trailScreen):
            RadarTrailScreenshotHost(screen: trailScreen)
        case let mineScreen where RadarMineScreenshotHost.screens.contains(mineScreen):   // MARK: radar2-radarmine
            RadarMineScreenshotHost(screen: mineScreen)
        // MARK: scotty – Zug-Radar, Störungen, Live verfolgen (demo data, no network)
        case let scottyScreen where ScottyScreenshotHost.screens.contains(scottyScreen):
            ScottyScreenshotHost(screen: scottyScreen)
        #endif
        // MARK: widgets – the widget track at widget sizes (DEBUG preview: same views, demo data, no network)
        #if DEBUG
        case let widgetScreen where WidgetPreviewHost.screens.contains(widgetScreen):
            WidgetPreviewHost(screen: widgetScreen)
        // MARK: smartwidgets – Gesperrt & privat, every lock-screen family, the Apple Watch Smart Stack, the relevance scores
        case let smartScreen where SmartWidgetsScreenshotHost.screens.contains(smartScreen):
            SmartWidgetsScreenshotHost(screen: smartScreen)
        #endif
        case "liveActivityPreview":  // MARK: live
            NavigationStack { RideActivityPreviewView() }
        #if !NOLIVE
        case let followScreen where FollowScreenshotHost.screens.contains(followScreen):  // MARK: follow – Live verfolgen states, Live Activity, notice settings
            FollowScreenshotHost(screen: followScreen)
        #endif
        case "dashboardLive":  // MARK: live
            MainTabView().onAppear { RideActivityController.shared.showScreenshotRide(context: context, app: app) }
        // MARK: icons – Einstellungen › Darstellung › App-Symbol
        case "appIcon":
            NavigationStack { AppIconPickerView() }
        case "appIconSunrise":
            NavigationStack { AppIconPickerView(screenshotChoice: .sonnenaufgang) }
        // MARK: review-icons – accessibility text size: caption + stage (top) and the one-column icon list (bottom)
        case "appIconAX", "appIconAXList":
            NavigationStack {
                AppIconPickerView(screenshotChoice: .gletscher, screenshotAnchor: screen == "appIconAXList" ? .bottom : nil)
            }
            .dynamicTypeSize(.accessibility3)
        case "hero":
            DesignSystemPreview()
        #if !NOLIVE
        // MARK: planner – the Fahrplan with the demo timetable (PlannerScreenshotScene)
        // MARK: review-departures – the trip sheet of the first demo board row; the board at the largest text size (AX5)
        case "departuresTrip":
            DeparturesTripScreenshot()
        case "departuresAX5":
            PlannerScreenshotScene(screen: "departures").dynamicTypeSize(.accessibility5)
        case let plannerScreen where PlannerScreenshotScene.screens.contains(plannerScreen):
            PlannerScreenshotScene(screen: plannerScreen)
        #endif
        case "motionGallery", "motionGallery2", "motionGallery3", "motionCelebration": // MARK: motion – DEBUG builds only
            #if DEBUG
            if screen == "motionCelebration" {
                BreakEvenCelebration(ticketName: "KlimaTicket Ö Klassik", profit: 412) {}
                    .background { AmbientBackground() }
            } else {
                MotionGalleryView(initialSection: screen == "motionGallery2" ? .controls : (screen == "motionGallery3" ? .celebrate : .top))
            }
            #else
            MainTabView()
            #endif
        case "stationSearch":
            // All-stops search QA: waits for the place index, then searches like a user typing.
            ScreenshotStationSearch(query: "warth am arlberg dorf")
        case "stationSearchBus":
            ScreenshotStationSearch(query: "lech post")
        // MARK: stops – the picker with the SYNTHETIC demo logo pack (DEBUG), the stop details
        case "stationSearchLogos":
            ScreenshotStationSearch(query: "warth am arlberg dorf", demoLogos: true)
        case let stop where stop.hasPrefix("stopDetail"):
            ScreenshotStopDetail(screen: stop)
        // MARK: reports
        case let reportScreen where RepScreenshotHost.screens.contains(reportScreen):
            RepScreenshotHost(screen: reportScreen)
        // MARK: yearreview – the year story: pages 1–8, the share page, the empty state and AX5 (demo data, no network)
        case let yearScreen where YearReviewScreenshotHost.screens.contains(yearScreen):
            YearReviewScreenshotHost(screen: yearScreen)
        // MARK: map
        case _ where screen.hasPrefix("map"):
            AtlasScreenshotScene(screen: screen)
        // MARK: advisor
        case "advisor", "advisorRenewal", "advisorCancel", "advisorCancelChart", "advisorExtras", "advisorFamily",
             "advisorJob", "ticketEdit", "ticketAdvisor":
            AdvScreenshotHost(screen: screen)
        // MARK: tarifstand – the price notice on the Ticket tab, its details and the Tarifstand row (injected clock, no network)
        case let tarifScreen where TarifstandScreenshotHost.screens.contains(tarifScreen):
            TarifstandScreenshotHost(screen: tarifScreen)
        // MARK: whatif – „Was wäre wenn?“: real data, assumptions, empty, extreme, AX5 (demo data, no network)
        case let whatIfScreen where WhatIfScreenshotHost.screens.contains(whatIfScreen):
            WhatIfScreenshotHost(screen: whatIfScreen)
        // MARK: ticketletters – Widerspruchsbrief, Kündigungsschreiben and Raten-Übersicht (demo data, no network)
        case let lettersScreen where TicketLettersScreenshotHost.screens.contains(lettersScreen):
            TicketLettersScreenshotHost(screen: lettersScreen)
        // MARK: routes – „Meine Routen“ (list, detail, editor) and „Alarme“ (list, history), demo data, no network
        case let routesScreen where RoutesScreenshotHost.screens.contains(routesScreen):
            RoutesScreenshotHost(screen: routesScreen)
        case let alarmsScreen where AlarmsScreenshotHost.screens.contains(alarmsScreen):
            AlarmsScreenshotHost(screen: alarmsScreen)
        #if !NOLIVE
        // MARK: exitalarm – „Aussteige-Wecker“: sheet, location explanation, armed, approaching, fired, passed, settings (demo, no network)
        case let exitAlarmScreen where ExitAlarmScreenshotHost.screens.contains(exitAlarmScreen):
            ExitAlarmScreenshotHost(screen: exitAlarmScreen)
        #endif
        // MARK: themes – Look & Feel: the screen, the palettes, the options, AX5, tabs in other palettes (demo data, no network)
        case let themeScreen where AppearanceScreenshotHost.screens.contains(themeScreen):
            AppearanceScreenshotHost(screen: themeScreen)
        // MARK: tripdetect – Fahrten-Vorschläge, Fahrt aufzeichnen, Erklärung, Einstellungen, Protokoll (synthetic data, no alert)
        case let detectScreen where TripDetectScreenshotHost.screens.contains(detectScreen):
            TripDetectScreenshotHost(screen: detectScreen)
        // MARK: commute – Pendel-Modus: invitation, live, delayed, cancelled, without consent, compact, AX5, settings (pinned clock, no network)
        case let commuteScreen where CommuteScreenshotHost.screens.contains(commuteScreen):
            CommuteScreenshotHost(screen: commuteScreen)
        // MARK: automatik – Automatik: list, editor, Testlauf, log, budget, AX5 (pinned clock, synthetic rules, no notification, no network)
        case let autoScreen where AutoScreenshotHost.screens.contains(autoScreen):
            AutoScreenshotHost(screen: autoScreen)
        // MARK: timebalance – Zeitbilanz: ticket year, month, empty, delays, AX5, the Statistik card, the editor's „Dauer“ (demo data, no network)
        case let balanceScreen where TimeBalanceScreenshotHost.screens.contains(balanceScreen):
            TimeBalanceScreenshotHost(screen: balanceScreen)
        case let delayScreen where DelayDiaryScreenshotHost.screens.contains(delayScreen):   // MARK: delaydiary – the diary, its sheets, the row and the card (demo data, no network)
            DelayDiaryScreenshotHost(screen: delayScreen)
        // MARK: calendarsuggestions – Kalender-Vorschläge: cards, follow-up, settings in every permission state, AX5 (fake calendar, no alert)
        case let calendarScreen where CalendarScreenshotHost.screens.contains(calendarScreen):
            CalendarScreenshotHost(screen: calendarScreen)
        // MARK: funktionen – Funktionen: the hub, Offline-Modus, Datenschutz with counters, a dependency, AX5, the planner offline, a link (demo, no network)
        case let featuresScreen where FeaturesScreenshotHost.screens.contains(featuresScreen):
            FeaturesScreenshotHost(screen: featuresScreen)
        // MARK: data – Daten & Sicherung: hub, Exportieren, Sicherungen, the restore preview, the banner at AX5, the round trip (demo files, no network)
        case let dataScreen where DataHubScreenshotHost.screens.contains(dataScreen):
            DataHubScreenshotHost(screen: dataScreen)
        #if !NOLIVE
        // MARK: radar2-anschluss – Anschluss-Wächter: every state, the alternatives, the accessory badge, AX5 (synthetic, no network)
        case let guardScreen where GuardScreenshotHost.screens.contains(guardScreen):
            GuardScreenshotHost(screen: guardScreen)
        #endif
        case let dashScreen where DashLayoutScreenshotHost.screens.contains(dashScreen):   // MARK: uebersicht – Übersicht nach Maß: editor, figures, goals, Ruhig, AX5 (demo data)
            DashLayoutScreenshotHost(screen: dashScreen)
        default:
            MainTabView().onAppear { app.selectedTab = .overview }
        }
    }
}

/// CI screenshot: the station picker once the complete place index is attached.
private struct ScreenshotStationSearch: View {
    let query: String
    var demoLogos = false   // MARK: stops
    @State private var isReady = false

    var body: some View {
        NavigationStack {
            if isReady {
                StationPickerView(title: "Von", initialQuery: query) { _ in }
            } else {
                ProgressView()
            }
        }
        .task {
            #if DEBUG && !APPSTORE
            if demoLogos { LogoPackStore.shared.installDemoPack() }   // MARK: stops – solid-colour „DEMO“ logos
            #endif
            _ = try? await PlaceIndexLoader.shared.load()
            isReady = true
        }
    }
}

/// MARK: stops – CI screenshots of the stop detail: `stopDetailWarth`, `…StAnton`, `…Floridsdorf`, `…Lech`,
/// `stopDetailFacilities` (Innsbruck Hbf), with the suffixes `Mid` / `End` / `Lines` / `Facilities` (scrolled) and
/// `Logos` (the synthetic demo pack, DEBUG only).
private struct ScreenshotStopDetail: View {
    let screen: String
    @State private var placeID: String?

    var body: some View {
        NavigationStack {
            if let placeID {
                StopDetailView(placeID: placeID)
            } else {
                ProgressView()
            }
        }
        .task {
            #if DEBUG && !APPSTORE
            if screen.contains("Logos") { LogoPackStore.shared.installDemoPack() }
            #endif
            guard let index = try? await PlaceIndexLoader.shared.load() else { return }
            if screen.contains("StAnton") { placeID = "at:47:1222" }
            else if screen.contains("Floridsdorf") { placeID = "at:49:334" }
            else if screen.hasPrefix("stopDetailFacilities") { placeID = "at:47:1187" }   // Innsbruck Hbf: facilities
            else if screen == "stopDetailDepartures" { placeID = "at:47:1187" }   // MARK: commute – Innsbruck Hbf: the demo board fits it
            else if screen.contains("Lech") {
                placeID = index.search("lech am arlberg post", context: .planner, limit: 10)
                    .first { $0.kind == .stop && $0.state == "V" }?.id ?? "at:48:344"
            } else { placeID = "at:48:344" }
        }
    }
}

/// Design-system QA screen (CI screenshot "hero"): hero, cards, rows and the ticket card with demo data.
struct DesignSystemPreview: View {
    @Environment(AppState.self) private var app
    @Query(filter: #Predicate<TicketEntity> { $0.deletedAt == nil }) private var tickets: [TicketEntity]
    @Query(filter: #Predicate<TripEntity> { $0.deletedAt == nil }, sort: \TripEntity.date, order: .reverse) private var trips: [TripEntity]

    var body: some View {
        ScrollView {
            if let ticket = tickets.first {
                let snap = Analytics.make(ticket: ticket, trips: trips, catalog: app.catalog)
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    Kicker(text: Format.weekdayDayMonth(Date()))
                    Text("Übersicht").font(.largeTitle.bold())
                    AmortizationHero(snapshot: snap, chartHeight: 220)
                    HStack(spacing: Theme.Spacing.s) {
                        StatTile(value: "\(snap.summary.tripCount)", label: "Fahrten", symbol: "tram.fill")
                        StatTile(value: Format.number(snap.summary.co2SavedKg), unit: "kg", label: "CO₂ gespart", symbol: "leaf.fill", color: Theme.pine)
                    }
                    GlassCard(padding: Theme.Spacing.m) {
                        VStack(spacing: 0) {
                            ForEach(trips.prefix(3)) { TripRow(trip: $0) }
                        }
                    }
                    TicketCard(title: ticket.name, subtitle: "Klassik · Gültig in ganz Österreich", holder: ticket.holderName,
                               validFrom: ticket.startDate, validUntil: ticket.endDate, ticketNumber: ticket.ticketNumber,
                               theme: .twilight, roll: 0.3, pitch: 0.1, hasPhoto: true,
                               amortizedFraction: snap.summary.amortizedFraction,
                               valueText: "\(Format.euro(snap.summary.totalValue)) von \(Format.euro(ticket.price))",
                               onOriginal: {})
                }
                .padding(.horizontal, Theme.Spacing.screen)
                .padding(.top, 60)
                .padding(.bottom, 40)
            }
        }
        .ambientBackground()
    }
}
#endif
