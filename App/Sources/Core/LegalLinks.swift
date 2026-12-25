import Foundation

/// The web pages of the app (site/, put online by .github/workflows/pages.yml): the full Datenschutzerklärung behind the short text in
/// `Copy`, the Nutzungsbedingungen, the Impressum and the support page. An App Store build knows their address (`siteURL` in
/// AppConfig.json, appstore.yml); without one – every sideload build – all of them are nil and the app shows no links.
enum LegalLinks {
    static var privacy: URL? { page(privacyPage) }
    static var terms: URL? { page("nutzungsbedingungen/") }
    static var imprint: URL? { page("impressum/") }
    static var support: URL? { page("support/") }

    // The page of the App Store version says that there is no account and no live data. A variant that has one of them has a page of its own.
    #if NOLIVE && NOACCOUNTS
    private static let privacyPage = "datenschutz/"
    #else
    private static let privacyPage = "datenschutz/testversion/"
    #endif

    private static func page(_ path: String) -> URL? {
        AppConfig.shared.site.flatMap { URL(string: path, relativeTo: $0)?.absoluteURL }
    }
}
