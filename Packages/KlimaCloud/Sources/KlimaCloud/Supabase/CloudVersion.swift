/// What this version of the app tells the server (docs/CLOUD_SUPABASE.md §1.3, §5.6).
public enum CloudVersion {
    /// Goes along with every call. Raised only by a release that changes or repairs the sync: the server can refuse older ones (`min_client`).
    public static let client = 1
    /// The set of columns this version knows. Greater than what an account has seen → everything is fetched and sent once.
    public static let schema = 1
}
