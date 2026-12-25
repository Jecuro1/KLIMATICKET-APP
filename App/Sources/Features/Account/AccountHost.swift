#if !NOACCOUNTS
import SwiftUI
import SwiftData
import KlimaCloud

// MARK: cloud – what the account shows above every screen (docs/CLOUD_SUPABASE.md §11): the question about another account's data and, from the
// ui track, the welcome after the first pass (`arrival`). RootView carries the modifier and knows nothing else of the account.

extension View {
    /// `isCovered`: a sheet of the app is up. SwiftUI shows nothing over it, so what is asked here waits. A closure, because the answer is
    /// also needed later than now.
    func accountHost(isCovered: @escaping () -> Bool) -> some View { modifier(AccountHost(isCovered: isCovered)) }
}

private struct AccountHost: ViewModifier {
    let isCovered: () -> Bool
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @State private var showsSwitch = false

    func body(content: Content) -> some View {
        content
            .alert("Anderes Konto angemeldet", isPresented: $showsSwitch, presenting: app.account.accountSwitch) { change in
                Button("Daten dieses iPhones übernehmen") {
                    Task { await app.account.resolveSwitch(.merge) }
                }
                Button(change.unsyncedCount > 0 ? "Durch Konto ersetzen (\(change.unsyncedCount) ungesichert)" : "Durch Daten des Kontos ersetzen",
                       role: .destructive) { replace() }
                Button("Abbrechen und abmelden", role: .cancel) {
                    Task { await app.account.resolveSwitch(.cancel) }
                }
            } message: { change in
                Text(Self.message(change))
            }
            .onChange(of: app.account.accountSwitch, initial: true) { _, _ in update(afterDismissal: false) }
            .onChange(of: isCovered()) { _, covered in
                if !covered { update(afterDismissal: true) }
            }
    }

    private func replace() {
        Task {
            // MARK: data – the device's data first; MARK: review-daten – without that copy nothing is replaced, the question comes again
            guard await AutoBackupService.shared.safetyBackup(.beforeDelete, container: context.container).allowsDestructiveStep else {
                app.showToast("exclamationmark.triangle.fill", "Nichts ersetzt", "Die Sicherung davor ging nicht. Ist der Speicher voll?", haptic: .warning)
                update(afterDismissal: true)
                return
            }
            await app.account.resolveSwitch(.replace)
        }
    }

    /// Signing in happens in Einstellungen (a sheet), so that closes first; other sheets are waited for.
    private func update(afterDismissal: Bool) {
        guard app.account.accountSwitch != nil, !LaunchMode.isSandboxed else {
            showsSwitch = false
            return
        }
        guard !showsSwitch else { return }
        if app.isShowingSettings {
            app.isShowingSettings = false   // → onChange(of: isCovered) comes back here
            return
        }
        guard !isCovered() else { return }
        guard afterDismissal else {
            showsSwitch = true
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))   // the sheet's dismissal animation
            if app.account.accountSwitch != nil, !isCovered() { showsSwitch = true }
        }
    }

    private static func message(_ change: AccountSwitch) -> String {
        let previous = change.previousAccount ?? "einem anderen Konto"
        let current = change.newAccount ?? "einem neuen Konto"
        var text = "Auf diesem iPhone liegen \(change.localCount) Einträge von \(previous). Du bist jetzt mit \(current) angemeldet. "
        text += "Sollen sie in dieses Konto übernommen oder durch die Daten des Kontos ersetzt werden?"
        if change.unsyncedCount > 0 {
            text += " \(change.unsyncedCount) Änderungen wurden noch nicht gesichert und gehen beim Ersetzen verloren."
        }
        return text
    }
}
#endif
