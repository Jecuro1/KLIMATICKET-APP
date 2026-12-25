#if !NOACCOUNTS
import Foundation
import Observation
import SwiftData
import KlimaCloud

/// This build has no cloud project (`CloudConfig.json` is empty): nothing about accounts appears, nothing is sent.
@Observable
@MainActor
final class NoAccountModel: AccountModel {
    let hasCloud = false
    let isLoaded = true
    let profile: AccountProfile? = nil
    let offer = SignInOffer.nothing
    let lastMethod: SignInMethodID? = nil
    let activity: AccountActivity? = nil
    let interruption: AccountProblem? = nil
    let sync = SyncStatus()
    let accountSwitch: AccountSwitch? = nil
    let arrival: AccountArrival? = nil
    let notice: CloudNotice? = nil
    let methods = CloudList<LinkedMethod>()
    let linkable: [SignInMethod] = []
    let passkeys = CloudList<AccountPasskey>()
    let canUsePasskeys = false
    let backups = CloudList<CloudBackup>()
    let backsUpDaily = false

    func refreshOffer() async {}
    func signIn(with method: SignInMethodID) async throws(AccountProblem) -> SignInResult { throw .methodOff(method.name) }
    func sendCode(to email: String) async throws(AccountProblem) -> CodeRequest { throw .serviceDown }
    func resendCode(_ request: CodeRequest) async throws(AccountProblem) -> CodeRequest { throw .serviceDown }
    func confirm(_ code: String, for request: CodeRequest) async throws(AccountProblem) { throw .serviceDown }
    func rename(_ name: String) async throws(AccountProblem) { throw .serviceDown }
    func signOut() async {}
    func signOutOtherDevices() async throws(AccountProblem) { throw .serviceDown }
    func deleteAccount() async throws(AccountProblem) -> AccountDeletion { throw .serviceDown }
    func loadMethods() async {}
    func link(_ method: SignInMethodID) async throws(AccountProblem) -> SignInResult { throw .methodOff(method.name) }
    func sendCode(newAddress email: String) async throws(AccountProblem) -> CodeRequest { throw .serviceDown }
    func unlink(_ method: LinkedMethod) async throws(AccountProblem) { throw .serviceDown }
    func loadPasskeys() async {}
    func addPasskey() async throws(AccountProblem) -> AccountPasskey? { throw .serviceDown }
    func renamePasskey(_ id: UUID, to name: String) async throws(AccountProblem) { throw .serviceDown }
    func deletePasskey(_ id: UUID) async throws(AccountProblem) { throw .serviceDown }
    func syncNow() async {}
    func resolveSwitch(_ choice: AccountSwitch.Choice) async {}
    func finishArrival(takingSettings: Bool) async throws(AccountProblem) {}
    func loadBackups() async {}
    func setBacksUpDaily(_ on: Bool) {}
    func backUpNow() async throws(AccountProblem) { throw .serviceDown }
    func openBackup(_ id: UUID) async throws(AccountProblem) -> Data { throw .backupGone }
    func deleteBackup(_ id: UUID) async throws(AccountProblem) { throw .backupGone }
    func dismissNotice() {}
    func attach(_ context: ModelContext, app: AppState) {}
    func sync(_ reason: SyncReason) async {}
    func storeWasReset() {}
    func wipe(local: () async -> Void) async -> WipeOutcome {
        await local()
        return .onlyHere
    }
}
#endif
