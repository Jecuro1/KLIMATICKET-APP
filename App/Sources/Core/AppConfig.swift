import Foundation
#if !NOACCOUNTS
import KlimaCloud
#endif

/// Build-time configuration from `AppConfig.json` (written by CI, see scripts/write_app_config.py).
struct AppConfig: Decodable, Sendable {
    /// Origin of the Cloudflare Worker (`https://klimabilanz-api.<subdomain>.workers.dev` or a custom domain).
    /// Empty = no cloud: the app runs locally only.
    var apiBaseURL: String = ""
    var updateManifestURL: String = ""
    var tariffsURL: String = ""
    // MARK: planner – remote live config (kill switch, endpoints), docs/OEBB_LIVE.md §A3.8. Empty = bundled default only.
    var liveConfigURL: String = ""
    // MARK: legal – the web pages behind `LegalLinks` and the recipient of „Feedback senden“. App Store variants have both
    // (docs/APP_STORE_PLAN.md, T6). Empty = no links, and Mail asks for the recipient.
    var siteURL: String = ""
    var supportEmail: String = ""

    init(apiBaseURL: String = "", updateManifestURL: String = "", tariffsURL: String = "", liveConfigURL: String = "",
         siteURL: String = "", supportEmail: String = "") {
        self.apiBaseURL = apiBaseURL
        self.updateManifestURL = updateManifestURL
        self.tariffsURL = tariffsURL
        self.liveConfigURL = liveConfigURL
        self.siteURL = siteURL
        self.supportEmail = supportEmail
    }

    private enum CodingKeys: String, CodingKey {
        case apiBaseURL, updateManifestURL, tariffsURL, liveConfigURL, siteURL, supportEmail
    }

    /// Every key is optional and unknown keys (e.g. the retired `supabaseURL`) are ignored, so one missing or extra
    /// key never switches the whole configuration off.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiBaseURL = (try? c.decodeIfPresent(String.self, forKey: .apiBaseURL)).flatMap { $0 } ?? ""
        updateManifestURL = (try? c.decodeIfPresent(String.self, forKey: .updateManifestURL)).flatMap { $0 } ?? ""
        tariffsURL = (try? c.decodeIfPresent(String.self, forKey: .tariffsURL)).flatMap { $0 } ?? ""
        liveConfigURL = (try? c.decodeIfPresent(String.self, forKey: .liveConfigURL)).flatMap { $0 } ?? ""   // MARK: planner
        siteURL = (try? c.decodeIfPresent(String.self, forKey: .siteURL)).flatMap { $0 } ?? ""   // MARK: legal
        supportEmail = (try? c.decodeIfPresent(String.self, forKey: .supportEmail)).flatMap { $0 } ?? ""
    }

    static let shared: AppConfig = {
        guard let url = Bundle.main.url(forResource: "AppConfig", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return AppConfig()
        }
        return config
    }()

    #if !NOACCOUNTS
    /// The API origin: `https` only, no path, query or fragment (a trailing "/" is tolerated). nil = cloud off.
    var api: URL? {
        var raw = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") { raw.removeLast() }
        guard !raw.isEmpty, let comps = URLComponents(string: raw), comps.scheme?.lowercased() == "https",
              let host = comps.host, !host.isEmpty, comps.path.isEmpty, comps.query == nil, comps.fragment == nil,
              comps.user == nil, comps.password == nil else { return nil }
        return comps.url
    }

    var isCloudConfigured: Bool { api != nil }
    #endif
    var updateManifest: URL? { updateManifestURL.isEmpty ? nil : URL(string: updateManifestURL) }
    var remoteTariffs: URL? { tariffsURL.isEmpty ? nil : URL(string: tariffsURL) }
    var remoteLiveConfig: URL? { liveConfigURL.isEmpty ? nil : URL(string: liveConfigURL) }   // MARK: planner
    /// The folder with the pages of `LegalLinks`; ends with "/", or relative addresses would replace its last part.
    var site: URL? { siteURL.hasPrefix("https://") && siteURL.hasSuffix("/") ? URL(string: siteURL) : nil }   // MARK: legal

    static let urlScheme = "klimabilanz"

    #if !NOACCOUNTS   // docs/APP_STORE_PLAN.md, T4
    /// MARK: cloud – the project behind accounts, sync and cloud backups (`CloudConfig.json`, docs/CLOUD_SUPABASE.md §2). nil: none.
    var cloudProject: CloudProject? { Self.bundledProject }
    private static let bundledProject = CloudProject.bundled()

    /// HTTP client of the cloud backend (nil without `apiBaseURL`). Auth and sync share one URLSession.
    var cloudClient: CloudAPIClient? {
        api.map { CloudAPIClient(baseURL: $0, transport: Self.cloudTransport, appVersion: Self.appVersion,
                                 build: String(Self.buildNumber), osVersion: CloudAPIClient.systemVersion) }
    }

    private static let cloudTransport = URLSessionTransport()

    static let authCallback = "klimabilanz://auth-callback"

    /// Native Sign in with Apple is only possible in signed builds with the capability (CI sets KB_NATIVE_APPLE_SIGNIN=YES).
    static var supportsNativeAppleSignIn: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "KBNativeAppleSignIn") as? String)?.uppercased() == "YES"
    }
    #endif

    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }
    static var buildNumber: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1") ?? 1 }
}

/// Launch-argument driven modes used by CI to capture screenshots with demo data.
/// MARK: appstore – the Release build of a store variant has none of them: `#if DEBUG || !APPSTORE` also takes the scenes
/// (`ScreenshotRouter`) and the performance runs out. A Debug build of a variant keeps them, for its own screenshots.
enum LaunchMode {
    #if DEBUG || !APPSTORE
    static var screenshotScreen: String? { UserDefaults.standard.string(forKey: "KBScreenshot") }
    static var useDemoData: Bool { UserDefaults.standard.bool(forKey: "KBDemo") }
    /// `-KBCloud <scene>`: the scripted account (`DemoAccountScene`), in a scene or in the normal app on the simulator.  // MARK: cloud
    static var cloudScene: String? { UserDefaults.standard.string(forKey: "KBCloud") }

    // MARK: Diagnostics
    /// `-KBPerf YES`: CI performance tests (KlimaBilanzPerfTests) – the normal tab interface with in-memory demo data
    /// (`-KBPerfTrips <n>` adds n synthetic trips), no network, no sync, no permission prompts, animations on.
    static var isPerf: Bool { UserDefaults.standard.bool(forKey: "KBPerf") }
    #else
    static var screenshotScreen: String? { nil }
    static var useDemoData: Bool { false }
    static var cloudScene: String? { nil }
    static var isPerf: Bool { false }
    #endif
    static var isScreenshot: Bool { screenshotScreen != nil }
    /// Screenshot or performance run: isolated in-memory data, no side effects.
    static var isSandboxed: Bool { isScreenshot || isPerf }
}
