import SwiftUI
import SwiftData
import KlimaCore

// MARK: funktionen – Einstellungen › Funktionen (docs/FUNCTIONS_HUB.md). The app side of the hub: `features.v1` (Offline-Modus and
// the hub's own switches), the bridge to the switches that live elsewhere, and the gate every entry point asks. Nothing here changes
// the live-data consent; the hub only adds ways to switch things off.

@Observable
@MainActor
final class FeatureCenter {
    static let shared = FeatureCenter()

    /// What the hub stores. Screenshot and perf runs start from the defaults and store nothing.
    private(set) var settings: FeatureSettings {
        didSet {
            guard settings != oldValue else { return }
            defaults?.set(settings.encoded(), forKey: FeatureSettings.storageKey)
        }
    }

    /// A deep link or a widget control asked for a feature that is off: the hub opens at its row (`FeatureLinkHost`).
    var linkFocus: FeatureLinkRequest?

    /// CI scenes: wrapped switches shown as if set (the screenshot run's own settings are never written).
    private(set) var demoWrapped: [FeatureID: Bool] = [:]

    /// MARK: review-funktionen – iOS refuses this app's notices: Live-Mitteilungen, Verlängerungs-Erinnerung and Wochenrückblick
    /// say so in their rows instead of a plain „an“. Read when the hub appears and when the app comes back from iOS Settings.
    private(set) var notificationsBlocked = false

    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults? = LaunchMode.isSandboxed ? nil : .standard) {
        self.defaults = defaults
        settings = FeatureSettings.decode(defaults?.data(forKey: FeatureSettings.storageKey))
    }

    #if NOLIVE   // docs/APP_STORE_PLAN.md, T3
    /// Nothing asks live, so there is no such switch; what another build stored stays stored.
    var offlineMode: Bool { false }
    #else
    var offlineMode: Bool { settings.offlineMode }
    #endif

    // MARK: Gate

    /// The switches that live elsewhere, read where they are stored.
    func context(app: AppState) -> FeatureContext {
        let s = app.settings
        var wrapped: [FeatureID: Bool] = [
            .tripDetection: app.detection.isEnabled,
            .assistant: s.localAIEnabled,
            .renewalReminders: s.renewalRemindersEnabled,
            .weeklySummary: s.weeklySummaryEnabled,
            .haptics: s.hapticsEnabled,
            .officialLogos: LogoPackStore.shared.userEnabled,
            // MARK: integrate-wave2 – the wave-2 features with a state of their own, read where they are stored.
            .commute: CommuteModel.shared.settings.isEnabled,
            .calendarSuggestions: CalendarSuggestionStore.shared.prefs.isEnabled,
            .automation: AutoStore.shared.book.isEnabled && AutoStore.shared.book.rules.contains(where: \.isEnabled),
            .autoBackup: AutoBackupService.shared.isEnabled,
        ]
        #if NOLIVE
        let live = FeatureLiveState.ready   // nothing asks
        #else
        wrapped[.liveTimetable] = s.liveTimetableEnabled
        wrapped[.livePrices] = s.livePricesEnabled
        wrapped[.followNotices] = s.followNotices.isEnabled
        // The Aussteige-Wecker has no switch: it is there whenever „Live verfolgen“ is (its row follows Fahrplan & Echtzeit and the
        // Offline-Modus).
        wrapped[.exitAlarm] = true
        let live = liveState(app.live)
        #endif
        wrapped.merge(demoWrapped) { _, demo in demo }
        return FeatureContext(wrapped: wrapped, live: live, notificationsBlocked: notificationsBlocked,
                              build: AppFlavor.features)   // MARK: appstore
    }

    /// Reads the notice permission (never asks; screenshot and perf runs keep „not blocked“).
    func refreshNotificationPermission(app: AppState) async {
        guard !LaunchMode.isSandboxed else { return }
        let blocked = await app.notifications.authorizationStatus() == .denied
        if blocked != notificationsBlocked { notificationsBlocked = blocked }
    }

    #if !NOLIVE
    /// The live layer as the hub tells it (the consent first, then the remote switch, then the connection).
    private func liveState(_ live: LiveDataService) -> FeatureLiveState {
        if live.isDemo { return .ready }
        switch live.consent {
        case .undecided: return .consentOpen
        case .declined: return .declined
        case .granted: break
        }
        if live.config.killSwitch || !live.config.isEnabled(.oebbHafas) { return .remoteOff }
        return live.isOnline ? .ready : .noInternet
    }
    #endif

    func status(_ id: FeatureID, app: AppState) -> FeatureStatus {
        FeatureGate.status(id, settings: settings, context: context(app: app))
    }

    func isOn(_ id: FeatureID, app: AppState) -> Bool {
        FeatureGate.isOn(id, settings: settings, context: context(app: app))
    }

    // MARK: Switches

    /// Sets a feature's own switch – in `features.v1` for the hub's switches, at its own place for the others. Switches whose
    /// effect needs more than the value (notices to plan, a permission) do it here exactly like their own settings row.
    func set(_ id: FeatureID, _ on: Bool, app: AppState, tickets: [TicketEntity] = [], context: ModelContext? = nil) {
        if id.descriptor.isHubSwitch {
            settings.set(id, on)
            return
        }
        let s = app.settings
        switch id {
        #if NOLIVE
        case .liveTimetable, .livePrices: break   // no such rows (AppFlavor.features)
        #else
        case .liveTimetable: app.live.setTimetableEnabled(on)
        case .livePrices: app.live.setPricesEnabled(on)
        #endif
        case .assistant: s.localAIEnabled = on
        case .haptics: s.hapticsEnabled = on
        case .officialLogos:
            #if !APPSTORE   // no such row there (AppFlavor.features)
            LogoPackStore.shared.userEnabled = on
            #endif
            break
        case .renewalReminders:
            guard s.renewalRemindersEnabled != on else { return }
            s.renewalRemindersEnabled = on
            FeatureNoticeEffects.renewalReminders(on, app: app, tickets: tickets, context: context)
        case .weeklySummary:
            guard s.weeklySummaryEnabled != on else { return }
            s.weeklySummaryEnabled = on
            FeatureNoticeEffects.weeklySummary(on, app: app)
        case .autoBackup: AutoBackupService.shared.isEnabled = on   // MARK: integrate-wave2 – exactly what its switch in Daten & Sicherung does
        case .followNotices, .tripDetection, .exitAlarm, .commute, .calendarSuggestions, .automation:   // MARK: integrate-wave2
            break   // switched on their own page (permission and setup), the hub links there
        case .radar, .trainSearch, .disruptions, .perksCard, .achievementsTeaser, .weekInsight:
            break   // hub switches, handled above
        }
    }

    #if !NOLIVE
    /// Offline-Modus: live data and the automatic update check stop; the consent stays as it is.
    func setOfflineMode(_ on: Bool, app: AppState) {
        guard settings.offlineMode != on else { return }
        settings.offlineMode = on
        app.live.featureSwitchesChanged()
    }
    #endif

    // MARK: Links

    /// A link or a control wants `id`. True when it is on; otherwise the hub opens with a toast that names what holds the feature
    /// (MARK: review-funktionen – its switch, the Offline-Modus or what it needs, `FeatureGate.linkNotice`), and the caller stops.
    func allowsLink(to id: FeatureID, app: AppState) -> Bool {
        guard let notice = FeatureGate.linkNotice(id, settings: settings, context: context(app: app)) else { return true }
        app.showToast(notice.scrollsToRow ? "switch.2" : "wifi.slash", notice.title, notice.subtitle, haptic: .warning)
        let request = FeatureLinkRequest(id: id, scrollsToRow: notice.scrollsToRow)
        // A sheet cannot be presented over Einstellungen: that closes first (like „Fahrt erfassen“ from outside).
        if app.isShowingSettings {
            app.isShowingSettings = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                self.linkFocus = request
            }
        } else {
            linkFocus = request
        }
        return false
    }

    // MARK: Demo

    /// Screenshot scenes: the settings of a scene and wrapped switches to show, in memory only (sandboxed runs store nothing).
    func installDemo(_ settings: FeatureSettings, wrapped: [FeatureID: Bool] = [:], notificationsBlocked: Bool = false) {
        guard LaunchMode.isSandboxed else { return }
        self.settings = settings
        demoWrapped = wrapped
        self.notificationsBlocked = notificationsBlocked   // MARK: review-funktionen – scene featuresNoticesBlocked
    }
}

/// The hub opened by a link (`FeatureCenter.allowsLink`).
struct FeatureLinkRequest: Identifiable, Equatable {
    let id: FeatureID
    /// False while the Offline-Modus holds the feature: its switch is the card at the top, so the hub stays there.
    var scrollsToRow = true
}

/// Renewal reminders and the weekly summary need more than their value: a permission when they go on, planned or removed
/// notices. The same steps as their rows in Einstellungen › Mitteilungen (`SetNotificationsSection`).
enum FeatureNoticeEffects {
    @MainActor
    static func renewalReminders(_ on: Bool, app: AppState, tickets: [TicketEntity], context: ModelContext?) {
        Task {
            if on {
                _ = await app.notifications.requestAuthorization()
                guard let context else { return }
                let repository = Repository(context: context, app: app)
                for ticket in tickets where !ticket.isExpired { repository.scheduleReminders(for: ticket) }
            } else {
                for ticket in tickets { await app.notifications.cancelRenewalReminders(ticketID: ticket.id) }
            }
        }
    }

    @MainActor
    static func weeklySummary(_ on: Bool, app: AppState) {
        Task {
            if on { _ = await app.notifications.requestAuthorization() }
            await app.notifications.setWeeklySummary(enabled: on)
        }
    }
}

// MARK: - Gate sites

/// Shows its content only while the feature is on – entry points of an off feature are hidden, not greyed (the hub names
/// what it hid). One line per gate site, marked `// MARK: funktionen`.
private struct FeatureGateModifier: ViewModifier {
    let ids: [FeatureID]
    @Environment(AppState.self) private var app

    func body(content: Content) -> some View {
        if ids.contains(where: { FeatureCenter.shared.isOn($0, app: app) }) {
            content
        }
    }
}

extension View {
    /// Hidden while `id` is off.
    func featureGated(_ id: FeatureID) -> some View { modifier(FeatureGateModifier(ids: [id])) }
    /// Hidden while every one of `ids` is off (a container of several gated entries).
    func featureGatedAny(_ ids: FeatureID...) -> some View { modifier(FeatureGateModifier(ids: ids)) }
    /// Opens the hub at a feature's row when a link asked for it while it is off (RootView, `// MARK: funktionen`).
    func featureLinkHost() -> some View { modifier(FeatureLinkHost()) }
}

/// The hub as a sheet over the app, opened by a link to a hidden feature.
private struct FeatureLinkHost: ViewModifier {
    @Bindable private var center = FeatureCenter.shared

    func body(content: Content) -> some View {
        content.sheet(item: $center.linkFocus) { request in
            NavigationStack { FeaturesHubView(focus: request.scrollsToRow ? request.id : nil, isSheet: true) }
                .overlay(alignment: .top) {
                    // RootView's toast sits under the sheet: mirror it above, below the navigation bar.
                    ToastOverlay(playsHaptic: false).padding(.top, 56)
                }
        }
    }
}
