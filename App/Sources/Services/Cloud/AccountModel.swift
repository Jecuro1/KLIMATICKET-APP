#if !NOACCOUNTS   // docs/CLOUD_SUPABASE.md §12: the off switch takes sign-in and sync out of the app
import Foundation
import Observation
import SwiftData
import KlimaCloud

// MARK: cloud – the account as the screens see it (docs/CLOUD_SUPABASE.md §10). Screens read the state and call the actions; they know
// nothing of the network, of tokens or of Apple's sheets (the model presents those itself). `app.account` is one of
//   NoAccountModel     this build has no project (CloudConfig.json is empty): the app is complete without
//   CloudAccountModel  the real one
//   DemoAccountModel   scripted, for the scenes, the previews and the simulator (`-KBCloud <scene>`)

// MARK: - Values

/// Who is signed in.
struct AccountProfile: Equatable, Sendable {
    var id: String
    /// The own name, else the provider's, else what stands before the „@“, else „Dein Konto“.
    var name: String
    /// nil: this account has none (X, GitHub and others may not give one).
    var email: String?
    /// What this session was opened with; nil after a restart with an older session.
    var signedInWith: SignInMethodID?

    /// „LH“; nil when the name has no letter.
    var initials: String? {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).filter(\.isLetter)
        return letters.isEmpty ? nil : String(letters).uppercased()
    }

    /// Apple's „E-Mail verbergen“: a forwarding address that means nothing to its owner.
    var hidesEmail: Bool { email?.hasSuffix("@privaterelay.appleid.com") ?? false }
}

/// A button of the sign-in page.
struct SignInMethod: Identifiable, Hashable, Sendable {
    var id: SignInMethodID
    /// „Google“, for a method this version does not know the name the server gave it.
    var name: String

    init(_ id: SignInMethodID, name: String? = nil) {
        self.id = id
        self.name = name ?? id.name
    }
}

/// What can be offered for signing in: the server's list, without what this build or this iPhone cannot do.
enum SignInOffer: Equatable, Sendable {
    /// Nothing: no project, or the server has no method switched on. The app looks as if there were no accounts.
    case nothing
    /// The very first start: the answer is on its way.
    case loading
    /// The very first start without a connection. „Ohne Konto fortfahren“ works, everything else needs the network once.
    case offline
    /// `main`: the page itself, `more`: behind „Weitere Möglichkeiten“. Both in the server's order.
    case methods(main: [SignInMethod], more: [SignInMethod])
}

enum SignInResult: Equatable, Sendable {
    case done
    /// The provider did not confirm the address: a code is on its way to it, and the code page finishes the sign-in. In the browser way
    /// nobody tells the app which address that is: `email` is empty, and the page asks for it together with the code.
    case needsCode(CodeRequest)
    /// The user closed the sheet. Nothing to say.
    case cancelled
}

/// Six digits are on their way to somebody.
struct CodeRequest: Identifiable, Hashable, Sendable {
    enum Purpose: Hashable, Sendable {
        case signIn
        /// The provider did not confirm the address (Spotify always).
        case confirmAddress(SignInMethodID)
        /// Signed in: this address becomes one more way to sign in, or the new address of the account.
        case newAddress
    }

    var id: Date { sentAt }
    /// Empty: only the server knows it (`SignInResult.needsCode`). The page sets what the user types before `confirm` and `resendCode`.
    var email: String
    var purpose: Purpose
    var sentAt: Date
    /// „Neuen Code schicken“ works from then on.
    var canResendAt: Date
}

/// The action that runs. Its button shows the spinner, the others wait.
enum AccountActivity: Hashable, Sendable {
    case signingIn(SignInMethodID), sendingCode, checkingCode
    case linking(SignInMethodID), unlinking(String)
    case addingPasskey, changingPasskey(UUID)
    case signingOut, signingOutOthers, deletingAccount
    case backingUp, openingBackup(UUID), deletingBackup(UUID)
}

/// The sync, for the account page, Einstellungen, Übersicht and Daten.
struct SyncStatus: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// Nobody is signed in.
        case off
        /// Signed in, the first pass of this launch has not run yet.
        case ready
        case running
        /// Everything on this iPhone is in the cloud and the other way round.
        case done
        /// Did not work, is tried again by itself (offline, the cloud does not answer).
        case waiting(AccountProblem)
        /// Needs the user (new version, account full).
        case stopped(AccountProblem)
        /// The question about the other account is open (`accountSwitch`).
        case paused
    }

    var phase: Phase = .off
    /// The last pass that went through, also from an earlier launch.
    var lastSuccess: Date?
    /// Changes that only this iPhone has.
    var pendingChanges = 0
    /// Entries that came in so far during the pass that runs („Deine Daten kommen …“).
    var received = 0
    /// Entries the cloud did not take. They stay on this iPhone and are tried again.
    var rejected: [RejectedEntry] = []
}

struct RejectedEntry: Identifiable, Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// Something in it is impossible for the database; the name of the column is for the diagnosis.
        case invalid(field: String?)
        /// The account has reached its limit for this kind of entry.
        case full
    }

    var id: UUID
    /// `tickets`, `trips`, `favorite_routes`, `benefits`.
    var table: String
    /// „12. März · Bregenz → Wien“.
    var title: String
    var reason: Reason
}

/// Somebody else's data is on this iPhone. Nothing is sent or fetched until the user has chosen.
struct AccountSwitch: Equatable, Sendable {
    enum Choice: Sendable {
        /// Everything on this iPhone goes into the new account.
        case merge
        /// The new account's data replaces this iPhone's. A safety backup comes first.
        case replace
        /// The new account is signed out again, everything stays as it is.
        case cancel
    }

    /// Address or name, nil when neither is known.
    var previousAccount: String?
    var newAccount: String?
    /// Tickets, trips, favourites and benefits on this iPhone.
    var localCount: Int
    /// Of those, changes that never reached the previous account.
    var unsyncedCount: Int
}

/// What the first pass after signing in on this iPhone brought. Shown once.
struct AccountArrival: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// The account had data, now it is here: „Willkommen zurück“.
        case broughtBack
        /// This iPhone had data, now it is safe: „Alles gesichert“.
        case saved
        /// Neither had any. Perhaps the user signed in differently before.
        case empty
    }

    var kind: Kind
    var tickets = 0
    var trips = 0
    var favorites = 0
    var benefits = 0
    /// `broughtBack` onto an iPhone that had entries of its own: what was typed in on both is there twice now.
    var mayHaveDoubles = false
    /// The newest cloud backup with settings from another iPhone or an earlier installation: „Auch deine Einstellungen?“
    var settings: CloudBackup?
}

/// A complete backup in the cloud.
struct CloudBackup: Identifiable, Equatable, Sendable {
    var id: UUID
    var date: Date
    /// „Jetzt sichern“, not the daily one.
    var isManual: Bool
    /// „iPhone 17 Pro“.
    var device: String
    var isThisDevice: Bool
    var appVersion: String
    var tickets: Int
    var trips: Int
    var favorites: Int
    var benefits: Int
    var hasSettings: Bool
    /// Compressed, as it lies in the cloud.
    var bytes: Int
}

/// A way to sign in that belongs to this account.
struct LinkedMethod: Identifiable, Equatable, Sendable {
    /// `identity_id` of the auth server.
    var id: String
    var method: SignInMethodID
    /// The address or the name there.
    var detail: String?
    var since: Date?
    /// The last one never goes.
    var canRemove: Bool
}

struct AccountPasskey: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var created: Date
    var lastUsed: Date?
}

/// A list that comes from the server. While it is loaded again, or when that failed, the items are the ones known before.
struct CloudList<Item: Equatable & Sendable>: Equatable, Sendable {
    var items: [Item] = []
    var isLoading = false
    var hasLoaded = false
    var problem: AccountProblem?
}

/// A word from us to everybody („Heute Abend Wartung“), from `kb_config`.
struct CloudNotice: Identifiable, Equatable, Sendable {
    var id: String
    var isWarning: Bool
    var title: String
    var text: String
    var url: URL?
}

/// How deleting the account ended. The account and everything in the cloud are gone in every case.
enum AccountDeletion: Equatable, Sendable {
    case done
    /// KlimaBilanz still stands in the user's Apple account; only they can remove it.
    case doneAppleByHand
    /// The confirmation at Apple was closed: nothing was deleted.
    case cancelled
}

enum WipeOutcome: Equatable, Sendable {
    /// Nobody is signed in: only this iPhone.
    case onlyHere
    /// This iPhone, the account and its backups.
    case everywhere
    /// This iPhone now, the account as soon as there is a connection.
    case cloudLater
}

enum SyncReason: String, Sendable {
    case launch, foreground, edit, network, manual
}

// MARK: - The model

@MainActor
protocol AccountModel: AnyObject, Observable {
    // State

    /// Whether anything about accounts appears at all. False: no project, or nobody is signed in and the server offers nothing. Every
    /// screen then looks as in a build without accounts: no button, no section, no „Cloud“.
    var hasCloud: Bool { get }
    /// The stored session has been read (a moment after launch). Until then nobody knows who is signed in.
    var isLoaded: Bool { get }
    /// nil: nobody is signed in.
    var profile: AccountProfile? { get }
    var offer: SignInOffer { get }
    /// What the last sign-in on this iPhone used, for „Zuletzt verwendet“.
    var lastMethod: SignInMethodID? { get }
    var activity: AccountActivity? { get }
    /// The session has ended without the user wanting it (`sessionEnded`, `accountGone`, `accountBlocked`). The data is still here.
    var interruption: AccountProblem? { get }
    var sync: SyncStatus { get }
    var accountSwitch: AccountSwitch? { get }
    var arrival: AccountArrival? { get }
    var notice: CloudNotice? { get }
    var methods: CloudList<LinkedMethod> { get }
    /// Offered, but not linked yet.
    var linkable: [SignInMethod] { get }
    var passkeys: CloudList<AccountPasskey> { get }
    /// The server and this build have passkeys.
    var canUsePasskeys: Bool { get }
    var backups: CloudList<CloudBackup> { get }
    /// „Jeden Tag sichern“, on until the user turns it off on this iPhone.
    var backsUpDaily: Bool { get }

    // Signing in. An error is thrown for the page that asked; `activity` is nil again by then.

    /// Asks the server what it offers (at most once a minute). The sign-in page calls it when it appears.
    func refreshOffer() async
    /// Every method but `email`, which goes through `sendCode(to:)` and `confirm(_:for:)`.
    func signIn(with method: SignInMethodID) async throws(AccountProblem) -> SignInResult
    func sendCode(to email: String) async throws(AccountProblem) -> CodeRequest
    func resendCode(_ request: CodeRequest) async throws(AccountProblem) -> CodeRequest
    /// Spaces and dashes in the code do not matter.
    func confirm(_ code: String, for request: CodeRequest) async throws(AccountProblem)

    // The account

    func rename(_ name: String) async throws(AccountProblem)
    /// Always works, also offline. The data stays on this iPhone. Also ends an `interruption` („Ohne Konto weiter“).
    func signOut() async
    func signOutOtherDevices() async throws(AccountProblem)
    /// Asks Apple first when Apple is linked. The data stays on this iPhone.
    func deleteAccount() async throws(AccountProblem) -> AccountDeletion

    // Ways to sign in

    func loadMethods() async
    /// `email` is linked with `sendCode(newAddress:)`, a passkey with `addPasskey`.
    func link(_ method: SignInMethodID) async throws(AccountProblem) -> SignInResult
    func sendCode(newAddress email: String) async throws(AccountProblem) -> CodeRequest
    func unlink(_ method: LinkedMethod) async throws(AccountProblem)
    func loadPasskeys() async
    /// nil: the user closed the sheet.
    func addPasskey() async throws(AccountProblem) -> AccountPasskey?
    func renamePasskey(_ id: UUID, to name: String) async throws(AccountProblem)
    func deletePasskey(_ id: UUID) async throws(AccountProblem)

    // The data

    /// „Jetzt abgleichen“: returns when the pass is over, the outcome is in `sync`.
    func syncNow() async
    func resolveSwitch(_ choice: AccountSwitch.Choice) async
    /// „Übernehmen“ / „Nein, so lassen“ in the welcome: the settings apply at the next start (`BackupSettingsSnapshot.stage`).
    func finishArrival(takingSettings: Bool) async throws(AccountProblem)
    func loadBackups() async
    func setBacksUpDaily(_ on: Bool)
    func backUpNow() async throws(AccountProblem)
    /// The backup file (docs/DATA_HUB.md, version 3) for `DataHubRestore.preview(data:title:container:)`.
    func openBackup(_ id: UUID) async throws(AccountProblem) -> Data
    func deleteBackup(_ id: UUID) async throws(AccountProblem)
    func dismissNotice()

    // For the data layer, not for screens

    /// The store is open. Comes before everything else, and again when another store was opened.
    func attach(_ context: ModelContext, app: AppState)
    /// One pass at a time; a call during a pass leads to one more afterwards. Cheap when nobody is signed in.
    func sync(_ reason: SyncReason) async
    /// The rows of this iPhone are gone without the user deleting them („Neu beginnen“): fetch everything again.
    func storeWasReset()
    /// „Alle Daten löschen“: waits for a running pass, runs `local` for this iPhone and empties the account, now or later.
    func wipe(local: () async -> Void) async -> WipeOutcome
}
#endif
