import Foundation

/// Long-form German copy used across the app (FAQ, explanations, legal). Du-Form, österreichisch.
enum Copy {
    static let tagline = "Hat sich dein Ticket schon rentiert?"
    static let subline = "Erfasse deine Fahrten – KlimaBilanz zeigt dir, wann dein KlimaTicket den Gipfel erreicht."

    // MARK: planner – the order of sources (docs/OEBB_LIVE.md §E9)
    #if NOLIVE   // docs/APP_STORE_PLAN.md, T3
    static let fareExplanation = """
    So bestimmt KlimaBilanz den Normalpreis – in dieser Reihenfolge:
    • Offizielle ÖBB-Relationspreise (Kauf am Reisetag), wenn es für deine Strecke einen gibt.
    • Der Kernzonen-Tarif des Verkehrsverbunds für Fahrten in der Stadt.
    • Sonst eine Schätzung nach Bahnkilometern.
    Ein Preis, den du selbst einträgst, wird nie überschrieben.
    """
    #else
    static let fareExplanation = """
    So bestimmt KlimaBilanz den Normalpreis – in dieser Reihenfolge:
    • Live aus dem ÖBB-Ticketshop: das Standard-Ticket für deine Verbindung, innerhalb eines Verkehrsverbunds das Verbund-Einzelticket.
    • Live von der Verkehrsauskunft Österreich: das Verbund-Einzelticket – auch für vergangene Fahrten.
    • Offline: offizielle ÖBB-Relationspreise (Kauf am Reisetag), sonst Kernzonen-Tarif oder eine Schätzung nach Bahnkilometern.
    Ein Preis, den du selbst einträgst, wird nie überschrieben.
    """
    #endif

    static let amortizationExplanation = """
    Amortisiert heißt: Die Summe der Normalpreise deiner Fahrten hat den Ticketpreis erreicht. Ab dann ist jede Fahrt reiner Gewinn.

    Die Prognose rechnet mit deinem Fahrtempo – gewichtet nach den letzten sechs Wochen – und zeigt, wann du voraussichtlich den Break-even erreichst.
    """

    static let co2Explanation = """
    Die CO₂-Ersparnis vergleicht deine Fahrt mit derselben Strecke allein im Pkw. Grundlage sind die Emissionsfaktoren des Umweltbundesamts pro Personenkilometer (Pkw, Bahn, Bus, Bim/U-Bahn).
    """

    static let carExplanation = """
    Der Auto-Vergleich nutzt das amtliche Kilometergeld. Es deckt Treibstoff, Wertverlust, Versicherung und Service ab – eine realistische Untergrenze für die echten Autokosten.
    """

    static let disclaimer = """
    KlimaBilanz ist ein unabhängiges Projekt und keine offizielle App. Es besteht keine Verbindung zur Republik Österreich, zur One Mobility GmbH, zur One Mobility Ticketing GmbH, zur ÖBB oder zu den Verkehrsverbünden. „KlimaTicket“ und „ÖBB“ sind Marken der jeweiligen Inhaber:innen. Alle Preise, Schätzungen und Prognosen ohne Gewähr – maßgeblich sind die offiziellen Tarife.
    """

    // MARK: legal – short texts that work without a connection. The full ones are web pages (site/, `LegalLinks`); scripts/test_site.py
    // compares what both say about periods and recipients. One version per variant of the app (docs/APP_STORE_PLAN.md, T6).

    static let terms = """
    KlimaBilanz ist kostenlos. Du kannst die App für dich verwenden, so oft du willst.

    Preise, Kilometer, CO₂-Werte, Gültigkeit und Prognosen sind berechnet oder geschätzt und ohne Gewähr. Maßgeblich sind die offiziellen Tarife und Bedingungen. Die Ticket-Karte in der App ist kein Fahrschein: Nimm immer dein echtes Ticket mit.\(termsLive)

    Kein Programm ist fehlerfrei, und Funktionen können sich ändern oder wegfallen. Heb dir eine Sicherung auf (Einstellungen › Daten & Sicherung).

    Für Schäden, die durch leichte Fahrlässigkeit entstehen, wird nicht gehaftet. Bei Personenschäden, bei Vorsatz und bei grober Fahrlässigkeit gilt das Gesetz ohne Einschränkung, und deine Rechte als Verbraucher:in bleiben, wie sie sind.
    """

    #if NOLIVE
    private static let termsLive = ""
    #else
    private static let termsLive = " Fahrplan, Echtzeit und Aussteige-Wecker können ausfallen oder falsch liegen – verlass dich nicht allein darauf, wenn du einen Zug unbedingt erreichen musst."
    #endif

    static let privacy = [privacyData, privacyLocation, privacyLive, privacyDownloads].filter { !$0.isEmpty }.joined(separator: "\n\n")

    #if NOACCOUNTS
    private static let privacyData = "Deine Daten gehören dir. KlimaBilanz kommt ohne Konto aus: Alle Fahrten bleiben auf deinem iPhone. Kein Tracking und keine Werbung."
    private static let privacyCopies = "nur auf dem Gerät, nicht im Export und nicht im iOS-Backup"
    #else
    private static let privacyData = "Deine Daten gehören dir. Ohne Konto bleiben alle Fahrten ausschließlich auf deinem iPhone. Mit Konto werden sie verschlüsselt übertragen (TLS) und in der Datenbank von KlimaBilanz bei Cloudflare gespeichert (Speicherort EU), deinem Konto zugeordnet. „Konto löschen“ entfernt sie dort wieder. Es gibt kein Tracking und keine Werbung, und deine Daten werden nicht verkauft."
    private static let privacyCopies = "nur auf dem Gerät, nicht im Export, nicht in der Cloud und nicht im iOS-Backup"
    #endif

    private static let privacyLocation = "Standort: Die nächste Haltestelle wird aus deinem Standort berechnet und nicht gespeichert. „Fahrt aufzeichnen“ nutzt den genauen Standort nur, solange du aufzeichnest, und hält die Punkte nur im Arbeitsspeicher; gespeichert wird allein der Fahrtvorschlag (Haltestellen, Zeiten, eine Skizze ohne Koordinaten).\(privacyAlarm) Nur wenn du die Hintergrund-Erkennung einschaltest, merkt sich dein iPhone grobe Standortpunkte und Aufenthalte höchstens 36 Stunden – \(privacyCopies). Sie werden gelöscht, wenn du über eine Fahrt entscheidest, wenn du die Erkennung ausschaltest und mit „Alle Standortdaten löschen“ (Einstellungen › Fahrten erkennen). Das Erkennungs-Protokoll (Haltestellennamen, Zeiten, Gründe, keine Koordinaten) bleibt höchstens 14 Tage auf dem iPhone, Fahrtvorschläge nach deiner Entscheidung 90 Tage."

    #if NOLIVE
    private static let privacyAlarm = ""
    private static let privacyLive = ""
    #else
    private static let privacyAlarm = " Der Aussteige-Wecker nutzt den Standort nur auf dem iPhone, solange ein Wecker scharf ist, und speichert ihn nicht."
    private static let privacyLive = "Live-Daten: Wenn du sie aktivierst, fragt dein iPhone Fahrplan und Preise direkt bei der ÖBB und der Verkehrsauskunft Österreich ab. Dabei werden die gesuchten Haltestellen und Zeiten übertragen, für „In der Nähe“ auch dein auf rund 100 m gerundeter Standort; ein erkannter Fahrtvorschlag kann – wenn du es nicht abschaltest – einmal den Fahrplan zwischen den beiden Haltestellen abfragen (Namen und Uhrzeit, nie dein Standort). KlimaBilanz selbst erhält diese Daten nicht."
    #endif

    #if APPSTORE
    private static let privacyFetches = "Neue Ticketpreise"
    #else
    private static let privacyFetches = "Neue Ticketpreise und die Auskunft über neue Versionen"
    #endif

    private static let privacyDownloads = "Downloads: \(privacyFetches) holt sich dein iPhone von GitHub, Karten von Apple. Beide sehen dabei wie bei jeder Internet-Anfrage die IP-Adresse deines Anschlusses, Apple auch den gezeigten Kartenausschnitt. Fahrten, Tickets und dein Standort sind nie dabei."

    static let dataSources: [(title: String, detail: String)] = [
        ("Ticketpreise", "klimaticket.at (AGB 2021–2026) sowie die Websites der Verkehrsverbünde"),
    ] + liveSources + [
        (tableFaresTitle, "ÖBB-Personenverkehr AG, Relationspreise (oebb.at), bearbeitet · sonst Näherung nach Bahnkilometern; Kernzonen-Tarife der Verkehrsverbünde"),
        ("KlimaTicket-Gültigkeit", "Eigene Auswertung der KlimaTicket-AGB, ohne Gewähr"),
        ("Haltestellen", "Mobilitätsverbünde Österreich OG, Haltestellenverzeichnis (Stand 10/2025, über ÖV-Güteklassen 2025 von ÖROK/BMIMI/AustriaTech), verändert (zusammengeführt, gekürzt, Koordinaten umgerechnet) · ÖBB-Personenverkehr AG Soll-Fahrplan GTFS 2026 (CC BY 4.0) · ÖBB-Infrastruktur AG Verkehrsstationen (CC BY 3.0 AT) · Stadt Wien – data.wien.gv.at (CC BY 4.0) · Land Steiermark – data.steiermark.gv.at (CC BY 4.0) · Statistik Austria – Gemeindegrenzen 2026 (CC BY 4.0)"),
        ("Orte", "© OpenStreetMap-Mitwirkende, ODbL 1.0 (openstreetmap.org/copyright)"),
        ("CO₂-Faktoren", "Umweltbundesamt, Emissionsfaktoren Personenverkehr"),
        ("Kilometergeld", "Reisegebührenvorschrift / BMF"),
    ]

    #if NOLIVE   // docs/APP_STORE_PLAN.md, T3
    private static let liveSources: [(title: String, detail: String)] = []
    private static let tableFaresTitle = "Normalpreise"
    #else
    private static let liveSources: [(title: String, detail: String)] = [
        ("Fahrplan & Echtzeit", "ÖBB-Personenverkehr AG – Scotty-Fahrplanauskunft (HAFAS)"),
        ("Live-Ticketpreise", "ÖBB-Ticketshop (Standard-Ticket) · Verkehrsauskunft Österreich VAO (Verbundtarife)"),
    ]
    private static let tableFaresTitle = "Offline-Normalpreise"
    #endif

    static let faq: [(question: String, answer: String)] = [
        ("Wie schnell rentiert sich ein KlimaTicket Ö?",
         "Bei € 1.400 (Klassik, 2026) reichen grob elf Hin- und Rückfahrten Wien–Salzburg oder rund 30 Pendeltage Innsbruck–St. Anton im Jahr. KlimaBilanz rechnet es für dich exakt aus."),
        ("Warum weicht der geschätzte Preis vom ÖBB-Ticketshop ab?",
         "Der Ticketshop zeigt oft Sparschiene-Angebote oder Verbundtarife. KlimaBilanz verwendet den regulären Standardpreis. Du kannst jeden Preis manuell anpassen."),
        ("Zählen Mitfahrende bei KlimaTicket Familie?",
         "Du kannst Mitfahrende bei einer Fahrt notieren. In die Amortisation fließt standardmäßig nur deine eigene Fahrt ein."),
        ("Was passiert nach Ablauf meines Tickets?",
         "Lege einfach das Folgeticket an. Deine bisherigen Jahre bleiben im Verlauf erhalten – inklusive Bilanz."),
        ("Wie aktualisiert sich die App?", updateAnswer),
    ]

    #if APPSTORE
    /// Right for the App Store and for TestFlight.
    private static let updateAnswer = "Neue Versionen lädt dein iPhone von selbst, wenn automatische Updates an sind. Neue Ticketpreise holt sich KlimaBilanz selbst, ganz ohne App-Update."
    #else
    private static let updateAnswer = "Neue Versionen werden automatisch erkannt – ein Tipp, und die App ist aktuell. Wo du aktualisierst, zeigt dir Einstellungen › Updates. Ticketpreise aktualisieren sich von selbst, ganz ohne App-Update."
    #endif

    #if !APPSTORE   // a store build has no updater and names no other store (docs/APP_STORE_PLAN.md, T2)

    /// Update wording. AltStore/SideStore/TestFlight detect new versions and notify (badge), but the user still taps
    /// „Aktualisieren“ – never promise silent background installs.
    enum Updates {
        static let headline = "Neue Versionen werden automatisch erkannt – ein Tipp, und die App ist aktuell; Ticketpreise aktualisieren sich von selbst."

        // Footers under Einstellungen › Updates (`UpdateService.channelFooter`).
        static let footerSource = "Füge KlimaBilanz einmal als Quelle in AltStore oder SideStore hinzu: Neue Versionen erscheinen dort automatisch – ein Tipp auf „Aktualisieren“, und die App ist aktuell."
        static let footerDirect = "KlimaBilanz erkennt neue Versionen automatisch und lädt sie auf Wunsch herunter. Tipp: Über AltStore oder SideStore geht das Aktualisieren mit einem Tipp."
        static let footerAppStore = "Neue Versionen kommen über den App Store – ein Tipp auf „Aktualisieren“, und die App ist aktuell."
        static let footerTestFlight = "Neue Testversionen kommen über TestFlight – ein Tipp auf „Aktualisieren“, und die App ist aktuell."
        static let footerTariffs = "Ticketpreise und das Tarifmodell aktualisieren sich von selbst, sobald online neue Werte liegen – ganz ohne App-Update."

        // AltStore/SideStore source rows.
        static let sourceRowSubtitle = "Neue Versionen automatisch erkennen"
        static let sourceRowUnavailable = "Verfügbar nach der ersten Update-Prüfung"

        // Primary button in the update sheet (`UpdateService.installActionTitle`).
        static let actionAltStore = "In AltStore aktualisieren"
        static let actionSideStore = "In SideStore aktualisieren"
        static let actionAppStore = "Im App Store aktualisieren"
        static let actionTestFlight = "In TestFlight aktualisieren"
        static let actionDownload = "Update herunterladen"

        // MARK: ota – Direkt installieren (ad-hoc builds over the air, docs/DIREKT_INSTALLIEREN.md)
        static let actionDirectInstall = "Jetzt installieren"
        static let handoffDirectInstall = "Weiter mit „Installieren“"
        static let directInstallNote = "Nach „Installieren“ schließt sich KlimaBilanz und lädt das Update – danach einfach wieder öffnen. Deine Daten bleiben."
        static let footerDirectInstall = "Direkt installiert: Neue Versionen kommen mit „Jetzt installieren“ – ohne Computer und ohne Store. Deine Daten bleiben erhalten."
        static let directInstallRowTitle = "Direkt installieren"
        static let directInstallRowActive = "Aktiv – Updates mit einem Tipp, ohne Store"
        static let directInstallRowGuide = "Ohne AltStore und SideStore – so richtest du es ein"
        static let directInstallGuideURL = URL(string: "https://github.com/Jecuro1/KLIMATICKET-APP/blob/main/docs/DIREKT_INSTALLIEREN.md")!

        static let toggleSubtitle = "Beim Start und alle paar Stunden"
    }
    #endif
}
