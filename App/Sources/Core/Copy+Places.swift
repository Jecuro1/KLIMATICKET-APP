import Foundation
import KlimaCore

// MARK: stops – texts of the stop enrichment (docs/ENRICH_SPEC.md §1.10.2, docs/LOGO_SPEC.md §4.4, §5). A new file, so
// `Copy.swift` stays untouched. German, exact.

extension Copy {
    /// Einstellungen › Über › Datenquellen: the entries the stop detail adds.
    static let placeDataSources: [(title: String, detail: String)] = [
        ("Linien", "ÖBB-Personenverkehr AG Soll-Fahrplan GTFS 2026 (CC BY 4.0) · Stadt Wien – data.wien.gv.at, Wiener Linien Fahrplandaten (CC BY 4.0) · Land Steiermark – data.steiermark.gv.at, Haltestellen und Linienverkehr des Verkehrsverbundes Steiermark (CC BY 4.0) · Linien je Haltestelle: ÖV-Güteklassen 2025 (ÖROK/BMIMI/AustriaTech; Daten der Mobilitätsverbünde Österreich OG), verändert (zusammengeführt)."),
        ("Linienverläufe, Skigebiete, Lifte, Barrierefreiheit, Orte", "© OpenStreetMap-Mitwirkende, ODbL 1.0 (openstreetmap.org/copyright)"),
        ("Ausstattung an Haltestellen", PlaceCopy.facilitySource),
        ("Gemeinden und Bezirke", "Statistik Austria, Gemeinden 01.01.2026 (CC BY 4.0)"),
        (PlaceCopy.marksTitle, PlaceCopy.marksNote),
    ]
}

enum PlaceCopy {
    #if APPSTORE   // no official logos and no Wappen in a store build
    static let marksTitle = "Zeichen und Namen"
    static let marksNote = namesNote + " " + noOffer
    #else
    static let marksTitle = "Zeichen, Logos und Wappen"
    /// Names, logos and Landeswappen (LOGO_SPEC §4.4 footer, §5 Impressum).
    static let marksNote = "Skigebiets-, Regions-, Verbund- und Betreibernamen dienen nur der Ortsangabe; es besteht keine Verbindung zu den Betreibern. Logos sind Marken ihrer jeweiligen Inhaber und werden nur zur Ortsangabe gezeigt. Landeswappen sind amtliche Werke und dienen nur der geografischen Zuordnung. " + noOffer
    #endif

    private static let noOffer = "KlimaBilanz ist kein Angebot der Länder, der Republik, der KlimaTicket-Betreiber, der Skigebiete oder Tourismusverbände."

    /// Names only (no official logos or Wappen on screen).
    static let namesNote = "Skigebiets-, Regions-, Verbund- und Betreibernamen dienen nur der Ortsangabe; es besteht keine Verbindung zu den Betreibern. Farben und Symbole sind eigene Gestaltung."

    /// Ausstattung (Aufzug, WC, Fahrradständer, Fahrkartenautomat, Wartehäuschen, Sitzbank, Blindenleitsystem,
    /// Abfahrtstafel, Barrierefreiheit): ODbL attribution (ENRICH_SPEC §1.10.2) and the reading rule of the grid.
    static let facilitySource = "© OpenStreetMap-Mitwirkende, ODbL 1.0 (openstreetmap.org/copyright). Die Angaben sind freiwillige Einträge in OpenStreetMap. „nicht erfasst“ heißt nur, dass OpenStreetMap dazu nichts sagt, nicht dass etwas fehlt."

    static let outdatedLines = "Liniendaten veraltet – App aktualisieren"
    static let noLines = "Kein regelmäßiger Linienverkehr bekannt"
    #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
    static let liveSource = "Abfahrten: ÖBB-Fahrplanauskunft (live)"
    #endif

    /// Footer of the stop detail, built from the layers present (§1.10.2) plus the logo line when logos or Wappen show.
    static func footer(attribution: [String], liveShown: Bool, logoOwners: [String], showsWappen: Bool) -> String {
        var parts = attribution
        #if !NOLIVE
        if liveShown { parts.append(liveSource) }
        #endif
        var text = parts.joined(separator: " · ")
        #if APPSTORE
        text += (text.isEmpty ? "" : "\n") + namesNote
        #else
        if !logoOwners.isEmpty || showsWappen {
            var logo = ""
            if !logoOwners.isEmpty {
                logo += "Logos © \(logoOwners.joined(separator: ", ")) – Marken der jeweiligen Inhaber, nur zur Ortsangabe."
            }
            if showsWappen { logo += (logo.isEmpty ? "" : " ") + "Landeswappen: amtliche Werke, nur zur geografischen Zuordnung." }
            logo += " KlimaBilanz ist kein Angebot der Länder, Skigebiete oder Tourismusverbände."
            text += (text.isEmpty ? "" : "\n") + logo
        } else {
            text += (text.isEmpty ? "" : "\n") + namesNote
        }
        #endif
        return text
    }
}
