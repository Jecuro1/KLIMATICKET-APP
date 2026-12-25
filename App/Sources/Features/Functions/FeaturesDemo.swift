import SwiftUI
import KlimaCore

// MARK: funktionen – the CI scenes of Einstellungen › Funktionen (RootView's ScreenshotRouter, `// MARK: funktionen`) and the entry
// row in Einstellungen. Every scene runs on the demo data, in memory, without network and without a system alert.

enum FeatureDemo {
    /// The scene's hub settings and the wrapped switches it shows (the screenshot run's own settings are never written).
    @MainActor
    static func install(_ screen: String) {
        var settings = FeatureSettings()
        var wrapped: [FeatureID: Bool] = [.haptics: true, .weeklySummary: true]
        var noticesBlocked = false
        switch screen {
        #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
        case "featuresOffline", "featuresPlanner":
            settings.offlineMode = true
        case "featuresDependency":
            wrapped[.liveTimetable] = false
            settings.set(.perksCard, false)
        case "featuresLink", "featuresTrainSearch":   // MARK: review-funktionen – the radar off, also for „Züge suchen“
            settings.set(.radar, false)
        case "featuresLinkOffline":   // MARK: review-funktionen – the link while the Offline-Modus holds the radar
            settings.offlineMode = true
        #endif
        case "featuresNoticesBlocked":   // MARK: review-funktionen – iOS refuses the notices
            wrapped[.renewalReminders] = true
            noticesBlocked = true
        case "featuresWave2Live", "featuresWave2", "featuresWave2End":   // MARK: integrate-wave2 – Pendel-Modus and Automatik on, Kalender-Vorschläge off
            wrapped[.commute] = true
            wrapped[.automation] = true
            wrapped[.calendarSuggestions] = false
        default:
            // A lived-in hub: the Vorteile-Karte switched off (one note), the rest as it comes.
            settings.set(.perksCard, false)
        }
        FeatureCenter.shared.installDemo(settings, wrapped: wrapped, notificationsBlocked: noticesBlocked)
    }

    #if !NOLIVE
    /// Counters made by a real `RequestThrottle` on a pinned clock: a search 25 minutes ago, prices, half a minute of radar and
    /// a departure board in the last minute – 41 to the ÖBB-Auskunft, 3 of them in the last minute.
    static func counters(now: Date) async -> FeatureDemoCounters {
        let clock = FeatureDemoClock(now.addingTimeInterval(-25 * 60))
        let throttle = RequestThrottle(clock: clock.read, sleeper: clock.sleeper)
        let hafas = RequestThrottle.budget(for: .oebbHafas)
        let shop = RequestThrottle.budget(for: .oebbShop)
        let vao = RequestThrottle.budget(for: .vaoTariff)
        func send(_ provider: LiveProvider, _ count: Int, _ budget: (minInterval: TimeInterval, perMinute: Int)) async {
            for _ in 0..<count {
                try? await throttle.acquire(provider, minInterval: budget.minInterval, perMinute: budget.perMinute, maxWait: 120)
            }
        }
        await send(.oebbHafas, 6, hafas)          // a connection search
        clock.set(now.addingTimeInterval(-12 * 60))
        await send(.oebbShop, 4, shop)            // two prices
        await send(.vaoTariff, 2, vao)
        clock.set(now.addingTimeInterval(-9 * 60))
        await send(.oebbHafas, 32, hafas)         // the radar, open for a while
        clock.set(now.addingTimeInterval(-50))
        await send(.oebbHafas, 3, hafas)          // a departure board
        clock.set(now)
        return FeatureDemoCounters(counters: await throttle.allCounters())
    }
    #endif
}

#if !NOLIVE
/// The pinned clock of the demo counters: sleeping moves it on.
private final class FeatureDemoClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now: Date

    init(_ start: Date) { now = start }

    func set(_ date: Date) {
        lock.lock(); now = date; lock.unlock()
    }

    var read: @Sendable () -> Date {
        { [self] in
            self.lock.lock(); defer { self.lock.unlock() }
            return self.now
        }
    }

    var sleeper: @Sendable (TimeInterval) async throws -> Void {
        { [self] seconds in self.advance(seconds) }
    }

    private func advance(_ seconds: TimeInterval) {
        lock.lock(); now = now.addingTimeInterval(seconds); lock.unlock()
    }
}
#endif

/// Routes the CI scenes.
struct FeaturesScreenshotHost: View {
    #if NOLIVE
    static let screens: Set<String> = [
        "featuresHub", "featuresPrivacy", "featuresPrivacyBottom", "featuresAX5", "featuresAX5Rows", "featuresSettingsRow", "featuresRows",
        "featuresInfo", "featuresNoticesBlocked", "featuresPrivacyServer", "featuresWave2", "featuresWave2End",
    ]
    #else
    static let screens: Set<String> = [
        "featuresHub", "featuresOffline", "featuresPrivacy", "featuresPrivacyBottom", "featuresDependency", "featuresAX5",
        "featuresAX5Rows", "featuresPlanner", "featuresLink", "featuresSettingsRow", "featuresRows", "featuresInfo",
        "featuresTrainSearch", "featuresLinkOffline", "featuresNoticesBlocked", "featuresPrivacyServer",   // MARK: review-funktionen
        "featuresWave2Live", "featuresWave2", "featuresWave2End",   // MARK: integrate-wave2 – the rows of the wave-2 features
    ]
    #endif

    let screen: String
    @Environment(AppState.self) private var app
    @State private var isReady = false
    #if !NOLIVE
    @State private var demoCounters: FeatureDemoCounters?
    #endif

    var body: some View {
        // The clear layer is always there, so `onAppear` fires before the scene exists (an empty `if` never appears).
        ZStack {
            Color.clear
            content
        }
        .dynamicTypeSize(screen.hasPrefix("featuresAX5") ? .accessibility5 : .large)
        .onAppear {
            FeatureDemo.install(screen)
            isReady = true
        }
    }

    @ViewBuilder
    private var content: some View {
        if isReady {
            switch screen {
            #if NOLIVE
            case "featuresPrivacy", "featuresPrivacyBottom", "featuresPrivacyServer":
                NavigationStack {
                    FeaturePrivacyView(screenshotScrollsToEnd: screen == "featuresPrivacyBottom",
                                       screenshotRecipient: screen == "featuresPrivacyServer" ? .cloud : nil)
                }
            case "featuresInfo":
                NavigationStack { FeaturesHubView(screenshotAnchor: .tripDetection, screenshotFlows: .tripDetection) }
            case "featuresRows", "featuresAX5Rows":
                NavigationStack { FeaturesHubView(screenshotAnchor: .tripDetection) }
            #else
            case "featuresPrivacy", "featuresPrivacyBottom", "featuresPrivacyServer":
                NavigationStack {
                    if let demoCounters {
                        FeaturePrivacyScene(counters: demoCounters, scrollsToEnd: screen == "featuresPrivacyBottom",
                                            recipient: screen == "featuresPrivacyServer" ? .cloud : nil)
                    }
                }
                .task { demoCounters = await FeatureDemo.counters(now: Date()) }
            case "featuresDependency":
                NavigationStack { FeaturesHubView(screenshotAnchor: .radar) }
            case "featuresInfo":
                NavigationStack { FeaturesHubView(screenshotAnchor: .radar, screenshotFlows: .radar) }
            case "featuresRows", "featuresAX5Rows":
                NavigationStack { FeaturesHubView(screenshotAnchor: .trainSearch) }
            case "featuresPlanner":
                MainTabView().onAppear { app.selectedTab = .planner }
            // MARK: review-funktionen – RJX 66 found with the radar off: „Live verfolgen“ without „Auf der Karte zeigen“
            case "featuresTrainSearch":
                TrainSearchView(initialText: "RJX 66", autoSubmit: true)
            // MARK: integrate-wave2 – Aussteige-Wecker under Live-Daten
            case "featuresWave2Live":
                NavigationStack { FeaturesHubView(screenshotAnchor: .exitAlarm) }
            #endif
            case "featuresNoticesBlocked":
                NavigationStack { FeaturesHubView(screenshotAnchor: .renewalReminders) }
            // MARK: integrate-wave2 – Pendel-Modus and Kalender-Vorschläge, Automatik and Daten
            case "featuresWave2":
                NavigationStack { FeaturesHubView(screenshotAnchor: .commute) }
            case "featuresWave2End":
                NavigationStack { FeaturesHubView(screenshotAnchor: .autoBackup) }
            #if !NOLIVE
            case "featuresLink", "featuresLinkOffline":
                MainTabView()
                    .task {
                        app.selectedTab = .planner
                        try? await Task.sleep(for: .milliseconds(700))
                        app.planner.radarRequested = true   // what klimabilanz://radar and the radar control do
                        // Keep the toast up for the capture (it fades after 2,6 s).
                        while !Task.isCancelled {
                            try? await Task.sleep(for: .milliseconds(900))
                            let center = FeatureCenter.shared
                            if app.toast == nil, let notice = FeatureGate.linkNotice(.radar, settings: center.settings,
                                                                                      context: center.context(app: app)) {
                                app.showToast(notice.scrollsToRow ? "switch.2" : "wifi.slash", notice.title, notice.subtitle)   // as allowsLink
                            }
                        }
                    }
            #endif
            case "featuresSettingsRow":
                NavigationStack {
                    List {
                        SetFeaturesSection()
                        SetFareSection()
                    }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(Theme.Spacing.l)
                    .listSectionMargins(.horizontal, Theme.Spacing.cardGutter)
                    .scrollContentBackground(.hidden)
                    .background { SetBackdrop() }
                    .navigationTitle("Einstellungen")
                    .navigationBarTitleDisplayMode(.inline)
                }
            default:
                NavigationStack { FeaturesHubView() }
            }
        }
    }
}

#if !NOLIVE
/// The privacy page with the demo counters, optionally scrolled to its end.
private struct FeaturePrivacyScene: View {
    var counters: FeatureDemoCounters
    var scrollsToEnd: Bool
    var recipient: FeatureRecipient? = nil

    var body: some View {
        FeaturePrivacyView(demo: counters, screenshotScrollsToEnd: scrollsToEnd, screenshotRecipient: recipient)
    }
}
#endif

/// Einstellungen › Funktionen: the entry row with the state in its subtitle.
struct SetFeaturesSection: View {
    @Environment(AppState.self) private var app

    private enum Words {
        #if NOLIVE   // docs/APP_STORE_PLAN.md, T3
        static let footer = "Jede Funktion ein- und ausschalten, und was die App wohin sendet."
        #else
        static let footer = "Jede Funktion ein- und ausschalten, Offline-Modus, und was die App wohin sendet."
        #endif
    }

    var body: some View {
        let center = FeatureCenter.shared
        let context = center.context(app: app)
        let onCount = FeatureGate.onCount(settings: center.settings, context: context)
        let hidden = FeatureGate.hiddenNotes(settings: center.settings, context: context).count
        Section {
            NavigationLink {
                FeaturesHubView()
            } label: {
                SetRowLabel(title: "Funktionen", subtitle: subtitle(onCount: onCount, hidden: hidden, offline: center.offlineMode),
                            symbol: center.offlineMode ? "wifi.slash" : "switch.2", tint: center.offlineMode ? Theme.dawn : Theme.dusk)
                    .setSymbolOnEnable(center.offlineMode)
            }
            .listRowBackground(Theme.surface)
        } footer: {
            SetFooter(text: Words.footer)
        }
    }

    private func subtitle(onCount: Int, hidden: Int, offline: Bool) -> String {
        let text = "\(onCount) von \(AppFlavor.features.features.count) an"
        #if !NOLIVE
        if offline { return text + " · Offline-Modus an" }
        #endif
        return hidden > 0 ? text + " · \(hidden) ausgeblendet" : text
    }
}
