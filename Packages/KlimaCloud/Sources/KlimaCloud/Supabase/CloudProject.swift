import Foundation

/// The cloud project of this build (docs/CLOUD_SUPABASE.md §2): `App/Resources/CloudConfig.json`, one committed file for the sideload
/// build and both App Store variants. Both values are public. An empty, missing or unusable file means: no cloud, the app is complete
/// without one.
public struct CloudProject: Equatable, Sendable {
    /// `https://<ref>.supabase.co`, without a slash at the end.
    public let url: URL
    /// `sb_publishable_…`, sent as `apikey` with every request.
    public let publishableKey: String

    private struct File: Decodable {
        var projectURL: String?
        var publishableKey: String?
    }

    /// nil unless both values can be used: an https origin (http only for the test stack on this machine) and a publishable key.
    /// A secret key is refused, so that one that ends up in the file by mistake is never sent; the file is public.
    public init?(projectURL: String, publishableKey: String) {
        var raw = projectURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") { raw.removeLast() }
        let key = publishableKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isPublishable(key), let parts = URLComponents(string: raw), let host = parts.host, !host.isEmpty,
              parts.scheme == "https" || (parts.scheme == "http" && ["127.0.0.1", "localhost"].contains(host)),
              parts.path.isEmpty, parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil,
              let url = parts.url else { return nil }
        self.url = url
        self.publishableKey = key
    }

    public static func read(_ data: Data) -> CloudProject? {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return CloudProject(projectURL: file.projectURL ?? "", publishableKey: file.publishableKey ?? "")
    }

    /// `CloudConfig.json` of the app.
    public static func bundled(in bundle: Bundle = .main) -> CloudProject? {
        guard let file = bundle.url(forResource: "CloudConfig", withExtension: "json"), let data = try? Data(contentsOf: file) else { return nil }
        return read(data)
    }

    /// `/auth/v1/token`, `/rest/v1/rpc/kb_push`, `/functions/v1/account-delete` …; the query stays as it is written.
    public func address(_ path: String) -> URL? { URL(string: url.absoluteString + path) }

    private static func isPublishable(_ key: String) -> Bool {
        key.hasPrefix("sb_publishable_") && key.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) }
    }
}
