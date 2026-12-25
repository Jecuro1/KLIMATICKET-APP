#if !APPSTORE   // docs/APP_STORE_PLAN.md, T2: the scheme of an install without the store has no place in a store build
import Foundation
import KlimaCore

// MARK: ota – Direkt installieren (docs/DIREKT_INSTALLIEREN.md): the link that hands our ad-hoc build to iOS.

enum DirectInstallLink {
    /// `itms-services://?action=download-manifest&url=…` for the release's https manifest, nil for anything else.
    static func url(manifestURL: String?) -> URL? {
        DirectInstall.link(prefix: "itms-services://?action=download-manifest&url=", manifestURL: manifestURL)
    }
}
#endif
