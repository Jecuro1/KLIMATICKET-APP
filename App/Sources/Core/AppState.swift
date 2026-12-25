import SwiftUI
import SwiftData
import KlimaCore

enum AppTab: String, Hashable, CaseIterable {
    case overview, trips, stats, ticket
    #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3: without live data there are four tabs
    // MARK: planner – the iOS 26 search-role tab is „Fahrplan“; „Fahrt erfassen“ moved into the toolbars.
    case planner
    #endif

    var title: String {
        switch self {
        case .overview: "Übersicht"
        case .trips: "Fahrten"
        case .stats: "Statistik"
        case .ticket: "Ticket"
        #if !NOLIVE
        case .planner: "Fahrplan"
        #endif
        }
    }

    var symbol: String {
        switch self {
        case .overview: "mountain.2"
        case .trips: "tram.fill"
        case .stats: "chart.bar.fill"
        case .ticket: "ticket.fill"
        #if !NOLIVE
        case .planner: "magnifyingglass"
        #endif
        }
    }
}

/// Lightweight transient banner ("Fahrt gespeichert · +€ 22,80").
struct Toast: Identifiable, Equatable {
    let id = UUID()
    var symbol: String
    var title: String
    var subtitle: String?
    // MARK: trips – optional action button ("Rückgängig"); toasts compare by id (closures are not Equatable).
    var actionTitle: String? = nil
    var action: (@MainActor () -> Void)? = nil
    // MARK: trips – the one haptic of the action the toast confirms (docs/MOTION.md §6); nil = silent.
    var haptic: Haptic? = .success

    static func == (lhs: Toast, rhs: Toast) -> Bool { lhs.id == rhs.id }

    // MARK: trips – "… gelöscht" warns, a failure ("exclamationmark…") errs, everything else confirms.
    static func defaultHaptic(for symbol: String) -> Haptic {
        if symbol.hasPrefix("trash") { return .warning }
        if symbol.hasPrefix("exclamationmark") || symbol.hasPrefix("xmark") { return .error }
        return .success
    }
}

/// Prefill for the add-trip sheet (from favourites, widgets, intents, deep links, or "nochmal fahren").
struct TripDraft: Identifiable, Equatable {
    var id = UUID()
    var fromStationID: String?
    var toStationID: String?
    var fromName: String = ""
    var toName: String = ""
    var mode: TransportMode = .train
    var date: Date = Date()
    var isRoundTrip: Bool = false
    /// When editing an existing trip.
    var editingTripID: UUID?
    // MARK: dashboardTicket
    /// Template favourite („Bearbeiten & erfassen“): the editor applies it like its own favourites row – incl. the stored
    /// fare as fallback when no estimate exists (custom places) and its category.
    var favorite: FavoriteRouteEntity?
    /// Via stations in travel order (docs/VIA.md).  // MARK: via
    var via: [TripVia] = []
}

/// Global app state & services, injected via `.environment(appState)`.
@Observable
@MainActor
final class AppState {
    let config = AppConfig.shared
    /// Bundled reference data (stations.json, the exact ÖBB price table). Built on a background thread that starts in
    /// `init`, so nothing of it runs before the first frame; reading waits only for whatever is left of that build.
    @ObservationIgnored let bundled: BundledData
    var stations: StationIndex { bundled.stations.value }
    // MARK: tarifstand – the table in use is the bundled one or a newer, validated pack (docs/TARIFF_FRESHNESS.md).
    @ObservationIgnored let relationsHolder: RelationsHolder
    @ObservationIgnored let relationPacks: RelationPackService
    var relations: RelationPriceTable { relationsHolder.current }
    private(set) var catalog: TariffCatalog
    let settings: AppSettings
    #if !NOACCOUNTS   // the rest of the app asks through AppFlavor.swift
    // MARK: cloud – the account (docs/CLOUD_SUPABASE.md §10). `auth` and `sync` spoke to a server that never existed: nothing starts them any
    // more, they go as soon as no screen mentions them.
    let account: any AccountModel
    let auth: AuthService
    let sync: SyncService
    #endif
    /// Every local row is being replaced or deleted (RootView shows a placeholder).
    let replacement = LocalDataReplacement()
    #if !APPSTORE   // the rest of the app asks through AppFlavor.swift
    let updates: UpdateService
    #endif
    let tariffs: TariffService
    let notifications: NotificationService
    let detection: TripDetectionService
    #if !NOLIVE
    // MARK: planner – live data (consent, kill switch, services) and the Fahrplan model.
    let live: LiveDataService
    let planner: PlannerModel
    #endif
    /// The on-device assistant (docs/LOCAL_AI.md): asked only in the foreground, rule-based fallbacks everywhere.
    let assistant: LocalAssistant

    // Navigation / presentation
    var selectedTab: AppTab = .overview
    var tripDraft: TripDraft?
    var toast: Toast?
    var isShowingSettings = false
    var isShowingAchievements = false
    var celebrateBreakEven = false
    // MARK: yearreview – the year story (docs/YEAR_REVIEW.md): set by the cards, the deep link and the widget, presented by RootView.
    var yearReviewRequest: YearReviewRequest?

    @ObservationIgnored private var remoteRefresh: Task<Void, Never>?
    @ObservationIgnored private var pendingOutsideDraft: TripDraft?
    /// Counts `refreshWeeklySummary` calls (MARK: ai): a call still waiting when a newer one starts writes nothing.
    @ObservationIgnored private var weeklySummaryRun = 0

    init(settings: AppSettings? = nil) {
        let bundled = BundledData()
        bundled.preload()
        self.bundled = bundled
        // MARK: tarifstand – the cached relation pack is read (and checked again) in the background, behind the bundled table.
        let relationPacks = RelationPackService()
        let relationsHolder = RelationsHolder(bundled: bundled.relations) { relationPacks.loadInstalledTable(reference: $0) }
        relationsHolder.preload()
        self.relationPacks = relationPacks
        self.relationsHolder = relationsHolder
        self.settings = settings ?? AppSettings()
        let tariffs = TariffService()
        self.tariffs = tariffs
        let initialCatalog = tariffs.currentCatalog()
        self.catalog = initialCatalog
        #if !NOACCOUNTS
        self.account = AccountModels.make(config: AppConfig.shared, replacement: replacement)   // MARK: cloud
        self.auth = AuthService(config: AppConfig.shared)
        self.sync = SyncService(config: AppConfig.shared, replacement: replacement)
        #endif
        #if !APPSTORE
        self.updates = UpdateService(config: AppConfig.shared)
        #endif
        self.notifications = NotificationService()
        self.detection = TripDetectionService()
        let appSettings = self.settings
        #if !NOLIVE
        // MARK: planner – nothing is built or requested here: the live stack is created on first use and only talks to the
        // network with the user's consent (LiveDataService).
        let live = LiveDataService(appConfig: AppConfig.shared, settings: appSettings, catalog: initialCatalog,
                                   stations: { bundled.stations.value }, relations: { relationsHolder.current })   // MARK: tarifstand
        self.live = live
        self.planner = PlannerModel(live: live, stations: { bundled.stations.value }, settings: appSettings)
        #endif
        self.assistant = LocalAssistant(settings: appSettings)   // MARK: ai
        LaunchTrace.mark("state.services")
        // MARK: tripdetect – location events relaunch the app in the background, without UI: so the detection resolves the station
        // index (with the complete place database), the price table and the open store on demand (docs/TRIP_DETECTION.md §3).
        detection.stationIndexProvider = { await bundled.indexWithPlaces() }
        detection.relationProvider = { [weak self] in
            let table = self?.relations ?? .empty
            return { a, b in table.price(from: a, to: b) != nil }
        }
        detection.repositoryProvider = { [weak self] in
            guard let self, let container = AppDelegate.container else { return nil }
            return Repository(context: container.mainContext, app: self)
        }
        #if !NOLIVE
        detection.liveProvider = { [weak self] in self?.live }
        #endif
        // MARK: tripdetect – a recording that ends by itself (forgotten, 12 hours, location permission taken away) may end with the screen
        // closed and the app in the background: it files its proposal in the inbox like a stopped one. (Touching `TripRecorder.shared`
        // here also ends a "Aufzeichnung läuft" Live Activity that a killed process left behind, at every launch.)
        TripRecorder.shared.autoStopHandler = { [weak self] proposal in
            guard let self, let container = AppDelegate.container else { return nil }
            return Repository(context: container.mainContext, app: self).insertRecordingCandidate(proposal)
        }
        #if !NOLIVE
        PlannerIntentHost.app = self   // MARK: planner – Siri and Shortcuts answer from this state
        #endif
    }

    var estimator: FareEstimator { FareEstimator(catalog: catalog, relations: relations) }

    /// The Sunday notification's text is written here, when the app becomes active, never in the background (docs/LOCAL_AI.md §3).
    func refreshWeeklySummary(trips: [TripRecord]) async {
        guard settings.weeklySummaryEnabled else { return }
        weeklySummaryRun &+= 1
        let run = weeklySummaryRun
        let facts = WeeklyRecapFacts.make(trips: trips, now: Date())
        let checking = assistant.isChecking
        let recap = await assistant.weeklyRecap(facts)
        guard mayWriteWeeklySummary(run) else { return }
        await notifications.setWeeklySummary(enabled: true, body: recap.text)
        // MARK: ai – at a cold start the system has not answered yet, so the text above came from the rules. Once it answers
        // with a ready model the model writes it, as an earlier launch did – only while the app is still in the foreground.
        guard checking, recap.source == .rules else { return }
        await assistant.probeFinished()
        guard mayWriteWeeklySummary(run), UIApplication.shared.applicationState == .active else { return }
        let worded = await assistant.weeklyRecap(facts)
        guard mayWriteWeeklySummary(run), worded.source == .model else { return }
        await notifications.setWeeklySummary(enabled: true, body: worded.text)
    }

    /// After a wait (launch probe, model call) only the newest activation writes, and only while the recap is still on:
    /// a recap switched off meanwhile is not scheduled again, and an older activation's trips never overwrite a newer one's.
    private func mayWriteWeeklySummary(_ run: Int) -> Bool {
        run == weeklySummaryRun && settings.weeklySummaryEnabled
    }

    func reloadCatalog() {
        catalog = tariffs.currentCatalog()
        #if !NOLIVE
        let catalog = self.catalog
        Task { await live.catalogDidChange(catalog) }   // MARK: planner
        #endif
    }

    /// Called once at launch and when returning to foreground. Concurrent calls share one pass (no duplicate downloads).
    func refreshRemoteContent() async {
        if let running = remoteRefresh {
            await running.value
            return
        }
        let task = Task { @MainActor in
            defer { self.remoteRefresh = nil }
            if await self.tariffs.refreshIfNeeded(manifestHint: self.updateManifest) { self.reloadCatalog() }
            await self.refreshRelationPack(force: false)   // MARK: tarifstand – at most once per 24 h, only when newer
            #if !APPSTORE
            await self.updates.checkIfDue(force: false)
            #endif
            #if !NOLIVE
            await self.live.refreshConfigIfDue(manifest: self.updateManifest)   // MARK: planner
            #endif
        }
        remoteRefresh = task
        await task.value
    }

    /// `actionTitle`/`action` add a button (e.g. "Rückgängig"); such a toast stays 5 s instead of 2.6 s.  // MARK: trips
    /// `haptic`: the action's one haptic, played by the toast (nil → by kind, see `Toast.defaultHaptic`).  // MARK: trips
    func showToast(_ symbol: String, _ title: String, _ subtitle: String? = nil,
                   actionTitle: String? = nil, haptic: Haptic? = nil, action: (@MainActor () -> Void)? = nil) {
        // A failed save was just reported: the caller's "Fahrt gespeichert" right after the write must not replace it.
        if let failedAt = saveFailureReportedAt, Date().timeIntervalSince(failedAt) < 1.5 { return }
        // MARK: global – motion tokens (cross-fade under Reduce Motion, none in screenshots).
        withMotion(Motion.bouncy) {
            toast = Toast(symbol: symbol, title: title, subtitle: subtitle, actionTitle: actionTitle, action: action,
                          haptic: haptic ?? Toast.defaultHaptic(for: symbol))   // MARK: trips
        }
        let id = toast?.id
        let seconds: Double = action == nil ? 2.6 : 5
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if toast?.id == id { withMotion(Motion.smooth) { toast = nil } }
        }
    }

    /// Called by Repository when SwiftData could not save. Toasts requested in the next 1.5 s (the caller's success
    /// toast right after the write, also after an `await`) are dropped so they cannot cover the failure.
    func reportSaveFailure() {
        saveFailureReportedAt = nil
        showToast("exclamationmark.triangle.fill", "Speichern fehlgeschlagen", "Noch nicht gesichert – wird erneut versucht")
        saveFailureReportedAt = Date()
    }

    @ObservationIgnored private var saveFailureReportedAt: Date?

    func presentAddTrip(_ draft: TripDraft = TripDraft()) { tripDraft = draft }

    /// "Fahrt erfassen" from outside the current screen (Control Center, Action button, Siri, widget link): RootView
    /// presents the editor, which SwiftUI cannot do while another sheet is up – so the app-level sheets (Einstellungen,
    /// Gipfelbuch, an optional update) are closed first and the editor follows once they are gone. An editor that is
    /// already open keeps its (unsaved) input, and a required update is never covered.
    func presentAddTripFromOutside(_ draft: TripDraft = TripDraft()) {
        guard tripDraft == nil, pendingOutsideDraft == nil else { return }
        if isShowingRequiredUpdate { return }
        guard isShowingSettings || isShowingAchievements || isShowingUpdate else {
            tripDraft = draft
            return
        }
        pendingOutsideDraft = draft
        isShowingSettings = false
        isShowingAchievements = false
        closeUpdateSheet()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))   // the sheet's dismissal (same delay as FavoritesManagerView)
            if self.tripDraft == nil, let pending = self.pendingOutsideDraft { self.tripDraft = pending }
            self.pendingOutsideDraft = nil
        }
    }
}

/// Bundled reference data, built once on a background thread (JSON decode + search normalisation of ~1.500 stations,
/// zlib inflate of the price table) instead of in `App.init` before the first frame.
final class BundledData: Sendable {
    let stations = Preloaded<StationIndex> { BundledData.loadStations() }
    let relations = Preloaded<RelationPriceTable> { BundledData.loadRelations() }

    /// Starts both builds in the background (called first thing at launch).
    func preload() {
        stations.preload()
        relations.preload()
    }

    /// A station by id – also any stop of the full place index (bus stops, …). Without UI (a background launch for a
    /// region event) nobody attached that index yet: then it is built and attached here. Never blocks the caller.
    func station(id: String) async -> Station? {
        let index = await stations.load()
        if let station = index.station(id: id) { return station }
        guard index.places == nil, let places = try? await PlaceIndexLoader.shared.load() else { return nil }
        index.attach(places: places)
        return index.station(id: id)
    }

    /// The station index with the complete place database attached – built here when a background launch has no UI yet.
    /// MARK: tripdetect – the detector matches places against every stop, not only the bundled stations.
    func indexWithPlaces() async -> StationIndex {
        let index = await stations.load()
        if index.places == nil, let places = try? await PlaceIndexLoader.shared.load() { index.attach(places: places) }
        return index
    }

    /// Exact ÖBB prices: relations-points.json + raw-DEFLATE compressed relations.bin (UInt16 triples).
    static func loadRelations() -> RelationPriceTable {
        guard let pointsURL = Bundle.main.url(forResource: "relations-points", withExtension: "json"),
              let binURL = Bundle.main.url(forResource: "relations", withExtension: "bin"),
              let pointsData = try? Data(contentsOf: pointsURL),
              let meta = try? JSONDecoder().decode(RelationPriceTable.PointsFile.self, from: pointsData),
              let packed = try? Data(contentsOf: binURL),
              let raw = try? (packed as NSData).decompressed(using: .zlib) as Data else {
            return .empty
        }
        defer { LaunchTrace.mark("relations.built") }
        return RelationPriceTable(validFrom: meta.validFrom, source: meta.source,
                                  pointIDs: meta.points.map(\.stationID), triples: raw, version: meta.version ?? 1)   // MARK: tarifstand
    }

    static func loadStations() -> StationIndex {
        guard let url = Bundle.main.url(forResource: "stations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let index = try? StationIndex(jsonData: data) else {
            return StationIndex(stations: [])
        }
        LaunchTrace.mark("stations.built")
        return index
    }
}

/// A value built once, on a background thread when `preload()` ran first. `value` never builds twice: a reader that
/// arrives during the build waits for it (the build keeps running at `userInitiated`), one that arrives first builds it.
final class Preloaded<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?
    private var build: (@Sendable () -> Value)?

    init(_ build: @escaping @Sendable () -> Value) {
        self.build = build
    }

    /// Starts the build in the background (no-op when it is already built or running).
    func preload(priority: TaskPriority = .userInitiated) {
        Task.detached(priority: priority) { _ = self.value }
    }

    /// The value; waits for a running build.
    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        if let stored { return stored }
        guard let build else { preconditionFailure("Preloaded: neither a value nor a builder") }
        let built = build()
        stored = built
        self.build = nil
        return built
    }

    /// The value without blocking the calling thread (the wait happens in the background).
    func load() async -> Value {
        if let ready = peek { return ready }
        return await Task.detached(priority: .userInitiated) { self.value }.value
    }

    /// The value if it is built (never waits).
    var peek: Value? {
        guard lock.try() else { return nil }
        defer { lock.unlock() }
        return stored
    }
}

/// User preferences backed by UserDefaults (observable).
@Observable
@MainActor
final class AppSettings {
    private let defaults: UserDefaults

    var onboardingCompleted: Bool { didSet { defaults.set(onboardingCompleted, forKey: "onboardingCompleted") } }
    var defaultDiscount: FareDiscount { didSet { defaults.set(defaultDiscount.rawValue, forKey: "defaultDiscount") } }
    var defaultTravelClass: TravelClass { didSet { defaults.set(defaultTravelClass.rawValue, forKey: "defaultTravelClass") } }
    var homeStationID: String? { didSet { defaults.set(homeStationID, forKey: "homeStationID") } }
    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    // MARK: themes – Look & Feel (Farbe, Bewegung, Haptik, Zahlen) in theme.v1 of the App Group (docs/THEMES.md). Haptik replaces
    // the old switch „Haptisches Feedback“: `false` became „Aus“; `hapticsEnabled` stays as „not Aus“ for the existing call sites.
    let look: AppearanceStore
    var hapticsEnabled: Bool {
        get { look.prefs.haptics != .off }
        // MARK: review-themes – switching on (Funktionen) keeps „Dezent“; only „Aus“ becomes „Voll“.
        set { look.prefs.haptics = newValue ? (look.prefs.haptics == .off ? .full : look.prefs.haptics) : .off }
    }
    /// Selection ticks play only at Haptik „Voll“ („Dezent“ drops them).  // MARK: themes
    var selectionHapticsEnabled: Bool { look.prefs.haptics == .full }
    var autoUpdateCheck: Bool { didSet { defaults.set(autoUpdateCheck, forKey: "autoUpdateCheck") } }
    var renewalRemindersEnabled: Bool { didSet { defaults.set(renewalRemindersEnabled, forKey: "renewalRemindersEnabled") } }
    var weeklySummaryEnabled: Bool { didSet { defaults.set(weeklySummaryEnabled, forKey: "weeklySummaryEnabled") } }
    /// KI auf dem Gerät (docs/LOCAL_AI.md): off means the model is never asked; the rule-based texts keep working.
    var localAIEnabled: Bool { didSet { defaults.set(localAIEnabled, forKey: "localAIEnabled") } }
    var selectedTicketID: UUID? { didSet { defaults.set(selectedTicketID?.uuidString, forKey: "selectedTicketID") } }
    var celebratedBreakEvenTicketIDs: [String] { didSet { defaults.set(celebratedBreakEvenTicketIDs, forKey: "celebratedBreakEven") } }
    #if !NOLIVE
    // MARK: planner – live data (docs/OEBB_LIVE.md §E4). Nothing is sent before `liveConsentRaw` is "granted".
    /// "undecided" · "granted" · "declined" (`LiveDataService.Consent`).
    var liveConsentRaw: String { didSet { defaults.set(liveConsentRaw, forKey: "liveConsent") } }
    /// „Fahrplan & Echtzeit“ (effective only with consent).
    var liveTimetableEnabled: Bool { didSet { defaults.set(liveTimetableEnabled, forKey: "liveTimetableEnabled") } }
    /// „Live-Ticketpreise“ (effective only with consent).
    var livePricesEnabled: Bool { didSet { defaults.set(livePricesEnabled, forKey: "livePricesEnabled") } }
    /// „Live-Mitteilungen“ for „Live verfolgen“ (docs/OEBB_LIVE.md §R8). Off by default; stored by FollowNoticeStore so
    /// the background refresh reads the same switches.
    var followNotices: FollowNoticeSettings { didSet { FollowNoticeStore.save(followNotices, defaults: defaults) } }
    #endif

    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { self == .system ? "System" : (self == .light ? "Hell" : "Dunkel") }
        var colorScheme: ColorScheme? { self == .system ? nil : (self == .light ? .light : .dark) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        onboardingCompleted = defaults.bool(forKey: "onboardingCompleted")
        defaultDiscount = FareDiscount(rawValue: defaults.string(forKey: "defaultDiscount") ?? "") ?? .none
        defaultTravelClass = TravelClass(rawValue: defaults.string(forKey: "defaultTravelClass") ?? "") ?? .second
        homeStationID = defaults.string(forKey: "homeStationID")
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        // MARK: themes – the App Group holds theme.v1 (widgets read the palette); screenshot and perf runs store nothing.
        look = AppearanceStore(defaults: LaunchMode.isSandboxed ? nil : (defaults == .standard ? AppGroup.defaults : defaults),
                               legacyHapticsEnabled: defaults.object(forKey: "hapticsEnabled") as? Bool)
        autoUpdateCheck = defaults.object(forKey: "autoUpdateCheck") as? Bool ?? true
        renewalRemindersEnabled = defaults.object(forKey: "renewalRemindersEnabled") as? Bool ?? true
        weeklySummaryEnabled = defaults.bool(forKey: "weeklySummaryEnabled")
        localAIEnabled = defaults.object(forKey: "localAIEnabled") as? Bool ?? true
        selectedTicketID = defaults.string(forKey: "selectedTicketID").flatMap(UUID.init(uuidString:))
        celebratedBreakEvenTicketIDs = defaults.stringArray(forKey: "celebratedBreakEven") ?? []
        #if !NOLIVE
        liveConsentRaw = defaults.string(forKey: "liveConsent") ?? "undecided"   // MARK: planner
        liveTimetableEnabled = defaults.object(forKey: "liveTimetableEnabled") as? Bool ?? true
        livePricesEnabled = defaults.object(forKey: "livePricesEnabled") as? Bool ?? true
        followNotices = FollowNoticeStore.load(defaults)
        #endif
    }
}
