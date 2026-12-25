import Foundation

// MARK: funktionen – the one rule for „is this feature on?“ (docs/FUNCTIONS_HUB.md §3). The hub, the entry points and the deep
// links all ask here: the own switch first, then the Offline-Modus, then what the feature needs. The live-data consent is not part
// of it – it stays exactly as the user set it; a feature that is on but waits for live data says so in its status line.

/// The state of the live layer as the hub shows it (from `LiveDataService`).
public enum FeatureLiveState: String, Equatable, Sendable {
    /// Live data can be asked.
    case ready
    /// The consent card was not answered yet.
    case consentOpen
    /// „Nur Offline-Daten“ was chosen.
    case declined
    /// The ÖBB query is switched off remotely (kill switch).
    case remoteOff
    /// No internet connection.
    case noInternet
}

/// What the gate needs besides the hub's own settings.
public struct FeatureContext: Equatable, Sendable {
    /// The switches that live elsewhere (AppSettings, Look & Feel, the logo store, the detection …). A missing value counts as off.
    public var wrapped: [FeatureID: Bool]
    public var live: FeatureLiveState
    // MARK: review-funktionen – iOS refuses this app's notices (Einstellungen › Mitteilungen in iOS): a feature that only
    // speaks through notices is on, but nothing arrives – its status line says so instead of a plain „an“.
    public var notificationsBlocked: Bool
    /// MARK: appstore – what this build contains: a missing feature is off, listed nowhere and counted nowhere.
    public var build: FeatureBuild

    public init(wrapped: [FeatureID: Bool] = [:], live: FeatureLiveState = .ready, notificationsBlocked: Bool = false,
                build: FeatureBuild = .full) {
        self.wrapped = wrapped
        self.live = live
        self.notificationsBlocked = notificationsBlocked
        self.build = build
    }
}

/// Why a feature is off.
public enum FeatureOffReason: Equatable, Sendable, Hashable {
    /// Its own switch is off.
    case switchedOff
    /// The Offline-Modus is on.
    case offlineMode
    /// A feature it needs is off.
    case needs(FeatureID)
}

/// A resolved feature: its switch, whether it is on and why not.
public struct FeatureStatus: Equatable, Sendable {
    public let id: FeatureID
    /// The feature's own switch (the toggle in the hub row).
    public let switchIsOn: Bool
    public let offReason: FeatureOffReason?
    /// On, but the live data it uses cannot be asked right now (consent open, declined, remote off, no internet).
    public let waiting: FeatureLiveState?
    /// On, but iOS refuses the notices it sends (MARK: review-funktionen).
    public let noticesBlocked: Bool

    public var isOn: Bool { offReason == nil }
    /// On, but something outside its switch keeps it quiet right now (live data or the notice permission).
    public var isHeldBack: Bool { isOn && (waiting != nil || noticesBlocked) }
}

/// MARK: review-funktionen – what a link or a widget control says when it asks for a feature that is off, and where the hub
/// takes you: to the feature's row (its switch or „… einschalten“ is there), or not at all while the Offline-Modus holds it
/// (its switch is the card at the top of the hub).
public struct FeatureLinkNotice: Equatable, Sendable {
    public let title: String
    public let subtitle: String
    public let scrollsToRow: Bool
}

/// A one-line note of the hub: what is hidden right now and why.
public struct FeatureHiddenNote: Equatable, Sendable, Identifiable {
    public let id: FeatureID
    public let text: String
}

public enum FeatureGate {
    /// The feature's own switch: the hub override or default, or the wrapped value from the context. Off when the build lacks it.
    public static func ownSwitch(_ id: FeatureID, settings: FeatureSettings, context: FeatureContext) -> Bool {
        guard context.build.contains(id) else { return false }   // MARK: appstore
        return settings.hubSwitch(id) ?? context.wrapped[id] ?? false
    }

    /// Whether the Offline-Modus switches the feature off (it uses live data itself or needs a feature that does).
    public static func isAffectedByOfflineMode(_ id: FeatureID) -> Bool {
        if id.descriptor.usesLiveData { return true }
        return FeatureID.allCases.contains { $0.descriptor.usesLiveData && FeatureRegistry.requires(id, $0) }
    }

    /// Whether the feature uses live data (itself or through what it needs).
    public static func usesLiveData(_ id: FeatureID) -> Bool { isAffectedByOfflineMode(id) }

    public static func status(_ id: FeatureID, settings: FeatureSettings, context: FeatureContext) -> FeatureStatus {
        status(id, settings: settings, context: context, visited: [])
    }

    private static func status(_ id: FeatureID, settings: FeatureSettings, context: FeatureContext,
                               visited: Set<FeatureID>) -> FeatureStatus {
        let own = ownSwitch(id, settings: settings, context: context)
        func off(_ reason: FeatureOffReason) -> FeatureStatus {
            FeatureStatus(id: id, switchIsOn: own, offReason: reason, waiting: nil, noticesBlocked: false)
        }
        guard own else { return off(.switchedOff) }
        if settings.offlineMode && isAffectedByOfflineMode(id) { return off(.offlineMode) }
        var path = visited
        path.insert(id)
        for dependency in id.descriptor.dependencies where !path.contains(dependency) {
            if !status(dependency, settings: settings, context: context, visited: path).isOn { return off(.needs(dependency)) }
        }
        let waiting: FeatureLiveState? = usesLiveData(id) && context.live != .ready ? context.live : nil
        let blocked = id.descriptor.usesNotifications && context.notificationsBlocked   // MARK: review-funktionen
        return FeatureStatus(id: id, switchIsOn: true, offReason: nil, waiting: waiting, noticesBlocked: blocked)
    }

    public static func isOn(_ id: FeatureID, settings: FeatureSettings, context: FeatureContext) -> Bool {
        status(id, settings: settings, context: context).isOn
    }

    // MARK: Text

    /// The sentence shown while the feature is off; nil while it is on.
    public static func explain(_ id: FeatureID, settings: FeatureSettings, context: FeatureContext) -> String? {
        let descriptor = id.descriptor
        switch status(id, settings: settings, context: context).offReason {
        case nil: return nil
        case .switchedOff: return "\(descriptor.title) ist aus. \(descriptor.offEffect)"
        case .offlineMode: return "Der Offline-Modus ist an. \(descriptor.offEffect)"
        case .needs(let other): return "\(descriptor.title) braucht „\(other.title)“. \(descriptor.offEffect)"
        }
    }

    /// The status line under the row: „an“, „an · wartet auf Live-Daten“, „aus“, „ausgeblendet · braucht Fahrplan & Echtzeit“.
    public static func statusLine(_ id: FeatureID, settings: FeatureSettings, context: FeatureContext) -> String {
        let status = status(id, settings: settings, context: context)
        let paused = id.descriptor.hiddenEntry == nil ? "pausiert" : "ausgeblendet"
        switch status.offReason {
        case .switchedOff: return "aus"
        case .offlineMode: return "\(paused) · Offline-Modus"
        case .needs(let other): return "\(paused) · braucht \(other.title)"
        case nil:
            switch status.waiting {
            case nil, .ready?: return status.noticesBlocked ? "an · Mitteilungen sind in iOS aus" : "an"   // MARK: review-funktionen
            case .consentOpen?: return "an · wartet auf Live-Daten"
            case .declined?: return "an · Live-Daten sind abgelehnt"
            case .remoteOff?: return "an · ÖBB-Abfrage gerade abgeschaltet"
            case .noInternet?: return "an · kein Internet"
            }
        }
    }

    /// One note per hidden entry point, in registry order („Zug-Radar ist aus – der Radar-Knopf im Fahrplan ist ausgeblendet.“).
    public static func hiddenNotes(settings: FeatureSettings, context: FeatureContext) -> [FeatureHiddenNote] {
        context.build.features.compactMap { descriptor in
            guard let entry = descriptor.hiddenEntry,
                  let reason = status(descriptor.id, settings: settings, context: context).offReason else { return nil }
            let text: String
            switch reason {
            case .switchedOff: text = "\(descriptor.title) ist aus – \(entry) ist ausgeblendet."
            case .offlineMode: text = "Offline-Modus – \(entry) ist ausgeblendet."
            case .needs(let other): text = "\(descriptor.title) braucht \(other.title) – \(entry) ist ausgeblendet."
            }
            return FeatureHiddenNote(id: descriptor.id, text: text)
        }
    }

    /// MARK: review-funktionen – the toast of a link to a feature that is off (nil while it is on): its own switch, the
    /// Offline-Modus or what it needs – each says where to switch („Hier kannst du die Funktion wieder einschalten“ promised a
    /// switch the radar row does not have while the Offline-Modus holds it).
    public static func linkNotice(_ id: FeatureID, settings: FeatureSettings, context: FeatureContext) -> FeatureLinkNotice? {
        switch status(id, settings: settings, context: context).offReason {
        case nil:
            return nil
        case .switchedOff:
            return FeatureLinkNotice(title: "\(id.title) ist aus", subtitle: "Hier kannst du die Funktion wieder einschalten",
                                     scrollsToRow: true)
        case .offlineMode:
            return FeatureLinkNotice(title: "Offline-Modus ist an", subtitle: "\(id.title) kommt zurück, sobald du ihn beendest",
                                     scrollsToRow: false)
        case .needs(let other):
            return FeatureLinkNotice(title: "\(id.title) braucht \(other.title)", subtitle: "Hier kannst du \(other.title) einschalten",
                                     scrollsToRow: true)
        }
    }

    /// How many features are on, of all in this build.
    public static func onCount(settings: FeatureSettings, context: FeatureContext) -> Int {
        context.build.features.filter { isOn($0.id, settings: settings, context: context) }.count
    }
}
