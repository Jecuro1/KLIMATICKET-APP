import Foundation
import KlimaCore

// MARK: appstore – the variants of the app (docs/APP_STORE_PLAN.md §1, scripts/appstore_flavor.py). The compile conditions take code
// out; this file says what is left, so that a call site can ask instead of carrying an `#if` of its own.
//   APPSTORE    distributed by Apple: no updater, no links to other stores, no official logos and Wappen
//   NOACCOUNTS  no sign-in and no sync: everything stays on this iPhone
//   NOLIVE      no live data: no request to the ÖBB or the VAO, and nothing that would need one
// Without a condition – the sideload build – everything is there.

enum AppFlavor {
    /// What Einstellungen › Funktionen and the privacy overview may speak of (`FeatureContext.build`). A track that compiles more out
    /// adds its part here.
    static let features = storePart.union(accountPart).union(livePart)

    #if APPSTORE
    private static let storePart = FeatureBuild(withoutFeatures: [.officialLogos], services: [.updateCheck])
    #else
    private static let storePart = FeatureBuild.full
    #endif

    #if NOACCOUNTS
    private static let accountPart = FeatureBuild(recipients: [.cloud])
    /// „Willkommen zurück – Deine Daten wurden geladen“: from the account, or simply from this iPhone.
    static let dataLoadedSymbol = "checkmark.circle.fill"
    #else
    private static let accountPart = FeatureBuild.full
    static let dataLoadedSymbol = "checkmark.icloud.fill"
    #endif

    #if NOLIVE
    /// The two live switches with everything that needs them (Zug-Radar, Störungen, Aussteige-Wecker …).
    private static let livePart = FeatureBuild(withoutFeatures: [.liveTimetable, .livePrices], services: [.liveConfig],
                                               recipients: [.oebbTimetable, .oebbShop, .vao])
    #else
    private static let livePart = FeatureBuild.full
    #endif

    /// The ÖBB timetable is there to ask – for the few texts a package words for the app.
    static let hasTimetable = features.contains(.liveTimetable)
}

// MARK: - Updates

/// The app-level update sheet as the rest of the app sees it. In an App Store build iOS installs new versions by itself: there is no
/// sheet that covers anything, and no manifest that names other addresses than the build does.
extension AppState {
    #if APPSTORE
    var isShowingUpdate: Bool { false }
    var isShowingRequiredUpdate: Bool { false }
    var updateManifest: UpdateManifest? { nil }
    func closeUpdateSheet() {}
    #else
    var isShowingUpdate: Bool { updates.isPresentingSheet }
    /// This version is no longer supported: the sheet stays until the update is installed, nothing may close or cover it.
    var isShowingRequiredUpdate: Bool { updates.isPresentingSheet && updates.isRequired }
    /// The newest release: where the tariffs and the live configuration are.
    var updateManifest: UpdateManifest? { updates.manifest }
    func closeUpdateSheet() { updates.isPresentingSheet = false }
    #endif
}

// MARK: - Konto

/// Sign-in and sync as the rest of the app sees them.
extension AppState {
    #if NOACCOUNTS
    var isAccountLoaded: Bool { true }
    var hasCloud: Bool { false }
    var isSignedIn: Bool { false }
    var syncsToAccount: Bool { false }
    #else
    /// The stored session has been read: only now it is known who is signed in.
    var isAccountLoaded: Bool { auth.isLoaded && account.isLoaded }   // MARK: cloud – `auth` goes with AuthService
    /// Something about accounts appears (`AccountModel.hasCloud`). False: every screen looks as in a build without accounts.
    var hasCloud: Bool { account.hasCloud }
    var isSignedIn: Bool { account.profile != nil }
    /// The rows of this iPhone are synced with a cloud account.
    var syncsToAccount: Bool { account.profile != nil }
    #endif
}
