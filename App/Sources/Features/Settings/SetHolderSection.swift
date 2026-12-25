#if NOACCOUNTS   // docs/APP_STORE_PLAN.md, T4
import SwiftUI
import SwiftData
import KlimaCore

/// The first card of Einstellungen in a build without accounts: whose ticket it is, that everything stays here, and the ticket year in
/// three figures – the profile card of `SetAccountSection` without a profile. There is nothing to sign in to or out of, so no row
/// speaks of it; the way to a new iPhone is a backup, and the footer says where.
struct SetHolderSection: View {
    @Environment(AppState.self) private var app
    @Query(filter: #Predicate<TicketEntity> { $0.deletedAt == nil }) private var tickets: [TicketEntity]
    @Query(filter: #Predicate<TripEntity> { $0.deletedAt == nil }) private var trips: [TripEntity]

    /// The screen header („APP & DATEN“ · „Einstellungen“) sits above the card as this section's header.
    var screenHeader: SetScreenHeader

    private var ticket: TicketEntity? { Analytics.activeTicket(in: tickets, selectedID: app.settings.selectedTicketID) }

    var body: some View {
        let ticket = self.ticket
        let name = ticket?.holderName.trimmingCharacters(in: .whitespaces) ?? ""
        Section {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                identity(name)
                if let ticket {
                    Rectangle()
                        .fill(Theme.separator)
                        .frame(height: 1)
                        .accessibilityHidden(true)
                    // Memoised (AnalyticsMemo): the dashboard behind the sheet asks for the same period, so this is a cache hit.
                    SetProfileStats(snapshot: Analytics.make(ticket: ticket, trips: trips, catalog: app.catalog))
                }
            }
            .reveal(order: 1)
            .listRowBackground(SetProfileCardBackground())
            .listRowInsets(EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18))
        } header: {
            screenHeader
        } footer: {
            SetFooter(text: "Deine Tickets und Fahrten bleiben auf diesem iPhone. Mit einer Sicherung unter „Daten“ nimmst du sie auf ein neues mit.")
        }
    }

    private func identity(_ name: String) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            SetAvatar(initials: DashAvatarButton.initials(from: name), size: 62, placeholder: "ticket.fill")
            VStack(alignment: .leading, spacing: 3) {
                Text(name.isEmpty ? "Deine Bilanz" : name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                SetPill(text: "Lokal gespeichert", symbol: "iphone", tint: Theme.textSecondary)
                    .padding(.top, Theme.Spacing.xxs)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
