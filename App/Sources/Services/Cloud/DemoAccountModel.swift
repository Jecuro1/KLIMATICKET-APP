#if !NOACCOUNTS && (DEBUG || !APPSTORE)
import Foundation
import Observation
import SwiftData
import KlimaCloud

/// The states the screens have to look good in. `-KBCloud <scene>` starts the app with one; a scene of `CloudScenes` brings its own.
enum DemoAccountScene: String, CaseIterable, Sendable {
    /// Nobody is signed in, every method is offered.
    case signedOut
    /// The very first start, without a connection.
    case signInOffline
    /// Signed in, everything is safe.
    case signedIn
    case syncing
    /// Signed in without a connection, three changes wait.
    case offline
    case full
    case updateNeeded
    /// The session has ended.
    case ended
    /// Data of another account is on this iPhone.
    case otherAccount
    case broughtBack
    case saved
    case emptyAccount
}

/// The account without a server: every state can be set, every action works after a short wait and changes the state as the real one would.
/// The code „000000“ is wrong, every other one is right; `fails` makes the next action fail.
@Observable
@MainActor
final class DemoAccountModel: AccountModel {
    var hasCloud = true
    var isLoaded = true
    var profile: AccountProfile?
    var offer: SignInOffer
    var lastMethod: SignInMethodID?
    var activity: AccountActivity?
    var interruption: AccountProblem?
    var sync = SyncStatus()
    var accountSwitch: AccountSwitch?
    var arrival: AccountArrival?
    var notice: CloudNotice?
    var methods = CloudList<LinkedMethod>()
    var passkeys = CloudList<AccountPasskey>()
    var canUsePasskeys = true
    var backups = CloudList<CloudBackup>()
    var backsUpDaily = true
    /// The next action throws this once.
    var fails: AccountProblem?
    @ObservationIgnored var delay: Duration = LaunchMode.isScreenshot ? .zero : .milliseconds(700)

    static let main: [SignInMethodID] = [.apple, .google, .microsoft, .x, .email, .passkey]
    static let more: [SignInMethodID] = [.github, .discord, .facebook, .linkedin, .spotify, .twitch, .slack, .notion, .gitlab]
    static let lena = AccountProfile(id: "5f0c0f0e-0000-4000-8000-000000000001", name: "Lena Hofer", email: "lena.hofer@example.com", signedInWith: .google)

    init(_ scene: DemoAccountScene) {
        offer = .methods(main: Self.main.map { SignInMethod($0) }, more: Self.more.map { SignInMethod($0) })
        switch scene {
        case .signedOut: break
        case .signInOffline: offer = .offline
        case .signedIn: signInLena()
        case .syncing:
            signInLena()
            sync.phase = .running
            sync.received = 128
        case .offline:
            signInLena()
            sync.phase = .waiting(.offline)
            sync.pendingChanges = 3
            sync.lastSuccess = Self.ago(hours: 26)
        case .full:
            signInLena()
            sync.phase = .stopped(.accountFull)
            sync.pendingChanges = 2
            sync.rejected = [RejectedEntry(id: Self.id(80), table: "trips", title: "12. März · Bregenz → Wien Hbf", reason: .full),
                             RejectedEntry(id: Self.id(81), table: "trips", title: "14. März · Wien Hbf → Graz Hbf", reason: .full)]
        case .updateNeeded:
            signInLena()
            sync.phase = .stopped(.updateRequired)
            sync.pendingChanges = 1
        case .ended:
            interruption = .sessionEnded
            lastMethod = .google
        case .otherAccount:
            signInLena()
            sync.phase = .paused
            accountSwitch = AccountSwitch(previousAccount: "max.berger@example.com", newAccount: Self.lena.email, localCount: 214, unsyncedCount: 3)
        case .broughtBack:
            signInLena()
            arrival = AccountArrival(kind: .broughtBack, tickets: 2, trips: 214, favorites: 6, benefits: 4, settings: backups.items.last)
        case .saved:
            signInLena()
            arrival = AccountArrival(kind: .saved, tickets: 1, trips: 48, favorites: 3)
        case .emptyAccount:
            signInLena()
            arrival = AccountArrival(kind: .empty)
        }
    }

    private func signInLena(with method: SignInMethodID = .google) {
        profile = Self.lena
        profile?.signedInWith = method
        lastMethod = method
        interruption = nil
        sync = SyncStatus(phase: .done, lastSuccess: Self.ago(hours: 0.05))
        methods = CloudList(items: [
            LinkedMethod(id: "1", method: .google, detail: "lena.hofer@example.com", since: Self.ago(hours: 24 * 90), canRemove: true),
            LinkedMethod(id: "2", method: .apple, detail: "lena.hofer@example.com", since: Self.ago(hours: 24 * 12), canRemove: true),
            LinkedMethod(id: "3", method: .email, detail: "lena.hofer@example.com", since: Self.ago(hours: 24 * 90), canRemove: true),
        ], hasLoaded: true)
        passkeys = CloudList(items: [AccountPasskey(id: Self.id(1), name: "Apple Passwörter", created: Self.ago(hours: 24 * 30), lastUsed: Self.ago(hours: 5))],
                             hasLoaded: true)
        backups = CloudList(items: [
            backup(11, hours: 3, trips: 214, bytes: 31_400), backup(12, hours: 27, trips: 212, bytes: 31_100),
            backup(13, hours: 24 * 6, trips: 205, bytes: 30_200, device: "iPhone 14", isThisDevice: false),
        ], hasLoaded: true)
    }

    private func backup(_ n: Int, hours: Double, trips: Int, bytes: Int, device: String = "iPhone 17 Pro", isThisDevice: Bool = true) -> CloudBackup {
        CloudBackup(id: Self.id(n), date: Self.ago(hours: hours), isManual: n == 12, device: device, isThisDevice: isThisDevice, appVersion: "1.7.0",
                    tickets: 2, trips: trips, favorites: 6, benefits: 4, hasSettings: true, bytes: bytes)
    }

    private static func ago(hours: Double) -> Date { Date().addingTimeInterval(-hours * 3600) }
    private static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n)) ?? UUID() }

    /// The wait of a real server, then the failure somebody asked for.
    private func run(_ next: AccountActivity) async throws(AccountProblem) {
        activity = next
        try? await Task.sleep(for: delay)
        activity = nil
        if let problem = fails {
            fails = nil
            throw problem
        }
    }

    // MARK: Signing in

    func refreshOffer() async {}

    func signIn(with method: SignInMethodID) async throws(AccountProblem) -> SignInResult {
        try await run(.signingIn(method))
        if method == .spotify { return .needsCode(request("", .confirmAddress(method))) }   // as in the browser way: nobody told us the address
        signInLena(with: method)
        arrival = AccountArrival(kind: .broughtBack, tickets: 2, trips: 214, favorites: 6, benefits: 4, settings: backups.items.last)
        return .done
    }

    func sendCode(to email: String) async throws(AccountProblem) -> CodeRequest {
        try await run(.sendingCode)
        guard email.contains("@") else { throw .addressInvalid }
        return request(email, .signIn)
    }

    func resendCode(_ request: CodeRequest) async throws(AccountProblem) -> CodeRequest {
        try await run(.sendingCode)
        guard request.email.contains("@") else { throw .addressInvalid }
        return self.request(request.email, request.purpose)
    }

    func confirm(_ code: String, for request: CodeRequest) async throws(AccountProblem) {
        try await run(.checkingCode)
        guard request.email.contains("@") else { throw .addressInvalid }
        guard code != "000000" else { throw .codeWrong }
        if request.purpose == .newAddress {
            profile?.email = request.email
        } else {
            signInLena(with: .email)
        }
    }

    private func request(_ email: String, _ purpose: CodeRequest.Purpose) -> CodeRequest {
        CodeRequest(email: email, purpose: purpose, sentAt: Date(), canResendAt: Date().addingTimeInterval(60))
    }

    // MARK: The account

    func rename(_ name: String) async throws(AccountProblem) { profile?.name = name }

    func signOut() async {
        profile = nil
        interruption = nil
        sync = SyncStatus()
        arrival = nil
        accountSwitch = nil
    }

    func signOutOtherDevices() async throws(AccountProblem) { try await run(.signingOutOthers) }

    func deleteAccount() async throws(AccountProblem) -> AccountDeletion {
        try await run(.deletingAccount)
        await signOut()
        return .done
    }

    // MARK: Ways to sign in

    var linkable: [SignInMethod] {
        guard case .methods(let main, let more) = offer else { return [] }
        return (main + more).filter { method in method.id != .passkey && !methods.items.contains { $0.method == method.id } }
    }

    func loadMethods() async {}

    func link(_ method: SignInMethodID) async throws(AccountProblem) -> SignInResult {
        try await run(.linking(method))
        methods.items.append(LinkedMethod(id: method.rawValue, method: method, detail: Self.lena.email, since: Date(), canRemove: true))
        return .done
    }

    func sendCode(newAddress email: String) async throws(AccountProblem) -> CodeRequest {
        try await run(.sendingCode)
        return request(email, .newAddress)
    }

    func unlink(_ method: LinkedMethod) async throws(AccountProblem) {
        try await run(.unlinking(method.id))
        guard methods.items.count > 1 else { throw .lastMethod }
        methods.items.removeAll { $0.id == method.id }
        if methods.items.count == 1 { methods.items[0].canRemove = false }
    }

    func loadPasskeys() async {}

    func addPasskey() async throws(AccountProblem) -> AccountPasskey? {
        try await run(.addingPasskey)
        let new = AccountPasskey(id: UUID(), name: "Apple Passwörter", created: Date())
        passkeys.items.append(new)
        return new
    }

    func renamePasskey(_ id: UUID, to name: String) async throws(AccountProblem) {
        try await run(.changingPasskey(id))
        if let index = passkeys.items.firstIndex(where: { $0.id == id }) { passkeys.items[index].name = name }
    }

    func deletePasskey(_ id: UUID) async throws(AccountProblem) {
        try await run(.changingPasskey(id))
        passkeys.items.removeAll { $0.id == id }
    }

    // MARK: The data

    func syncNow() async {
        guard profile != nil else { return }
        sync.phase = .running
        try? await Task.sleep(for: delay)
        sync = SyncStatus(phase: .done, lastSuccess: Date())
    }

    func resolveSwitch(_ choice: AccountSwitch.Choice) async {
        accountSwitch = nil
        if choice == .cancel { await signOut() } else { await syncNow() }
    }

    func finishArrival(takingSettings: Bool) async throws(AccountProblem) { arrival = nil }
    func loadBackups() async {}
    func setBacksUpDaily(_ on: Bool) { backsUpDaily = on }

    func backUpNow() async throws(AccountProblem) {
        try await run(.backingUp)
        backups.items.insert(backup(12, hours: 0, trips: 214, bytes: 31_400), at: 0)
    }

    func openBackup(_ id: UUID) async throws(AccountProblem) -> Data {
        try await run(.openingBackup(id))
        throw .backupGone
    }

    func deleteBackup(_ id: UUID) async throws(AccountProblem) {
        try await run(.deletingBackup(id))
        backups.items.removeAll { $0.id == id }
    }

    func dismissNotice() { notice = nil }

    // MARK: The data layer

    func attach(_ context: ModelContext, app: AppState) {}
    func sync(_ reason: SyncReason) async {}
    func storeWasReset() {}

    func wipe(local: () async -> Void) async -> WipeOutcome {
        await local()
        backups.items = []
        return profile == nil ? .onlyHere : .everywhere
    }
}
#endif
