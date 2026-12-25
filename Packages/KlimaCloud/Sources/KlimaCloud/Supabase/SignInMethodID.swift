import Foundation

/// A way to sign in, as `kb_config` names it (docs/CLOUD_SUPABASE.md §2 and §3). The server decides which ones exist, so an id that this
/// version has never heard of is a value like any other: it gets the plain button and the browser way.
public struct SignInMethodID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }

    public static let apple: SignInMethodID = "apple"
    public static let google: SignInMethodID = "google"
    public static let microsoft: SignInMethodID = "microsoft"
    public static let x: SignInMethodID = "x"
    public static let email: SignInMethodID = "email"
    public static let passkey: SignInMethodID = "passkey"
    public static let github: SignInMethodID = "github"
    public static let discord: SignInMethodID = "discord"
    public static let facebook: SignInMethodID = "facebook"
    public static let linkedin: SignInMethodID = "linkedin"
    public static let spotify: SignInMethodID = "spotify"
    public static let twitch: SignInMethodID = "twitch"
    public static let slack: SignInMethodID = "slack"
    public static let notion: SignInMethodID = "notion"
    public static let gitlab: SignInMethodID = "gitlab"

    /// How the app signs in with it.
    public enum Way: Sendable {
        /// Apple's own sheet, the ID token goes to the auth server.
        case native
        /// The provider's page in the browser sheet with our own public client id, the ID token goes to the auth server. No secret anywhere.
        case direct
        /// The provider's page in the browser sheet through the auth server, which holds the provider's secret.
        case browser
        /// Six digits by mail.
        case code
        /// A passkey of this iPhone.
        case passkey
    }

    public var way: Way {
        switch self {
        case .apple: .native
        case .google, .microsoft: .direct
        case .email: .code
        case .passkey: .passkey
        default: .browser
        }
    }

    /// The auth server's name for it (`provider=…`, `identities[].provider`), where it is not the id.
    private static let providerNames: [SignInMethodID: String] = [.microsoft: "azure", .linkedin: "linkedin_oidc", .slack: "slack_oidc"]

    public var providerName: String { Self.providerNames[self] ?? rawValue }

    public init(providerName: String) {
        self = Self.providerNames.first { $0.value == providerName }?.key ?? SignInMethodID(rawValue: providerName)
    }

    private static let names: [SignInMethodID: String] = [
        .apple: "Apple", .google: "Google", .microsoft: "Microsoft", .x: "X", .email: "E-Mail", .passkey: "Passkey", .github: "GitHub",
        .discord: "Discord", .facebook: "Facebook", .linkedin: "LinkedIn", .spotify: "Spotify", .twitch: "Twitch", .slack: "Slack",
        .notion: "Notion", .gitlab: "GitLab",
    ]

    /// This version has a logo and a name for it.
    public var isKnown: Bool { Self.names[self] != nil }

    /// „Google“. For an id this version does not know the name comes from the server (`title` in `kb_config`).
    public var name: String { Self.names[self] ?? rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}
