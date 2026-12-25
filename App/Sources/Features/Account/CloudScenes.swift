#if !NOACCOUNTS && (DEBUG || !APPSTORE)   // the CI scenes (LaunchMode)
import SwiftUI

// MARK: cloud – the scenes of the account for CI screenshots (docs/CLOUD_SUPABASE.md §11.9): `-KBScreenshot cloudSignIn`. Each one has the
// state of `DemoAccountModel` it is photographed in. The ui track fills the host. CI takes the names with the input „screens“ of ios.yml.
enum CloudScenes {
    static let screens: [String: DemoAccountScene] = [
        "cloudOnboarding": .signedOut, "cloudSignIn": .signedOut, "cloudSignInMore": .signedOut, "cloudSignInOffline": .signInOffline,
        "cloudEmail": .signedOut, "cloudCode": .signedOut, "cloudCodeWrong": .signedOut, "cloudConfirmAddress": .signedOut,
        "cloudWelcomeBack": .broughtBack, "cloudSaved": .saved, "cloudEmptyAccount": .emptyAccount, "cloudOtherAccount": .otherAccount,
        "cloudSettings": .signedIn, "cloudSettingsSignedOut": .signedOut, "cloudSettingsEnded": .ended,
        "cloudAccount": .signedIn, "cloudAccountOffline": .offline, "cloudAccountFull": .full, "cloudAccountUpdate": .updateNeeded,
        "cloudMethods": .signedIn, "cloudPasskeys": .signedIn, "cloudBackups": .signedIn, "cloudDelete": .signedIn,
        "cloudDashboard": .syncing, "cloudData": .signedIn,
    ]

    static func account(for screen: String) -> DemoAccountScene? { screens[screen] }
}

struct CloudSceneHost: View {
    let screen: String

    var body: some View {
        Text(screen)
    }
}
#endif
