import AppIntents

/// Siri & Shortcuts phrases (German). Must live in the app target.
struct KlimaBilanzShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowBalanceIntent(),
            phrases: [
                "Hat sich mein KlimaTicket in \(.applicationName) gelohnt",
                "Hat sich mein Ticket mit \(.applicationName) rentiert",
                "Zeig meine \(.applicationName)",
                "\(.applicationName) Bilanz",
                "Wie viel habe ich mit \(.applicationName) gespart",
            ],
            shortTitle: "Ticket-Bilanz",
            systemImageName: "gauge.with.needle"
        )
        // The favourite phrases know every favourite by name once the app has called updateAppShortcutParameters()
        // (WidIntentSync, whenever the favourites change).
        AppShortcut(
            intent: LogFavoriteTripIntent(),
            phrases: [
                "\(\.$favorite) in \(.applicationName) erfassen",
                "Lieblingsfahrt \(\.$favorite) in \(.applicationName) erfassen",
                "\(.applicationName) \(\.$favorite) erfassen",
                "Lieblingsfahrt in \(.applicationName) erfassen",
            ],
            shortTitle: "Lieblingsfahrt",
            systemImageName: "star.fill"
        )
        AppShortcut(
            intent: OpenAddTripIntent(),
            phrases: [
                "Fahrt in \(.applicationName) erfassen",
                "Neue Fahrt in \(.applicationName)",
                "\(.applicationName) Fahrt erfassen",
            ],
            shortTitle: "Fahrt erfassen",
            systemImageName: "plus.circle.fill"
        )
        #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
        // MARK: planner – one parameter per phrase; the origin defaults to the start station of the app
        AppShortcut(
            intent: PlanConnectionIntent(),
            phrases: [
                "Nächste Verbindung nach \(\.$to) in \(.applicationName)",
                "Verbindung nach \(\.$to) in \(.applicationName)",
            ],
            shortTitle: "Nächste Verbindung",
            systemImageName: "point.topleft.down.to.point.bottomright.curvepath"
        )
        // MARK: routes – „Meine Routen“: a saved route by name (the names come from the favourites, like the phrases above)
        AppShortcut(
            intent: SavedRouteSearchIntent(),
            phrases: [
                "Strecke \(\.$route) suchen in \(.applicationName)",
                "Verbindung für \(\.$route) in \(.applicationName) suchen",
            ],
            shortTitle: "Strecke suchen",
            systemImageName: "magnifyingglass"
        )
        #endif
        // MARK: live
        AppShortcut(
            intent: RideStartIntent(),
            phrases: [
                "\(\.$favorite) mit \(.applicationName) starten",
                "Fahrt mit \(.applicationName) starten",
            ],
            shortTitle: "Fahrt starten",
            systemImageName: "dot.radiowaves.left.and.right"
        )
        // MARK: commute – Pendel-Modus (docs/COMMUTE.md §6): no network request from Siri, the card's last answer or the plan
        #if !NOLIVE
        AppShortcut(
            intent: CommuteNextIntent(),
            phrases: [
                "Wann fährt mein nächster Zug in \(.applicationName)",
                "Nächster Pendelzug in \(.applicationName)",
                "\(.applicationName) nächster Zug",
            ],
            shortTitle: "Nächster Pendelzug",
            systemImageName: "tram.fill"
        )
        #endif
        AppShortcut(
            intent: CommuteLogIntent(),
            phrases: [
                "Pendelfahrt in \(.applicationName) erfassen",
                "\(.applicationName) Pendelfahrt erfassen",
            ],
            shortTitle: "Pendelfahrt erfassen",
            systemImageName: "point.topleft.down.to.point.bottomright.curvepath"
        )
        // MARK: siri – „Frag KlimaBilanz“ (docs/SIRI_QUESTIONS.md §5): the 9th App Shortcut of at most 10 – the 10th slot stays free.
        // One parameter per phrase: the question (the period keeps its default, Ticketjahr) or, for Fahrten, the period.
        AppShortcut(
            intent: AskKlimaIntent(),
            phrases: [
                "\(\.$question) in \(.applicationName)",
                "Frag \(.applicationName) nach \(\.$question)",
                "\(.applicationName) \(\.$question)",
                "Wie viele Fahrten \(\.$period) in \(.applicationName)",
                "Fahrten \(\.$period) in \(.applicationName)",
            ],
            shortTitle: "Frag KlimaBilanz",
            systemImageName: "questionmark.bubble.fill"
        )
    }
}
