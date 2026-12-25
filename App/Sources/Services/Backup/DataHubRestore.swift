import Foundation
import SwiftData
import KlimaCore

// MARK: data – restore with a preview (docs/DATA_HUB.md §5): read and check the file, count what the merge would change, and only on
// „Wiederherstellen“ take a safety backup, merge (newer wins, nothing is deleted that the file does not delete) and report as before.
// Live-data consent and sign-in are never part of a backup, so a restore cannot change them.

/// What a file would change – everything the preview sheet shows.
struct DataHubRestorePreview: Identifiable {
    let id = UUID()
    var title: String
    var data: Data
    var details: DataHubBackupDetails
    var diff: BackupDiff
    /// The file's settings that differ from this iPhone's (allowed keys only).
    var settingsChanges: [String]
    var settings: [String: BackupSettingValue]
    var isFromNewerApp: Bool
    /// Something is on this iPhone already: the restore merges, and a safety copy comes first. False on the welcome page.
    var hasDataHere = true
}

enum DataHubRestore {
    enum Failure: Error, Equatable {
        case unreadable
        case refused(BackupInspection.Problem)

        var message: String {
            switch self {
            case .unreadable: "Die Datei konnte nicht geöffnet werden."
            case .refused(let problem): problem.message
            }
        }
    }

    /// Reads a picked or listed file off the main thread and builds the preview. Nothing is written.
    static func preview(url: URL, title: String, container: ModelContainer) async -> Result<DataHubRestorePreview, Failure> {
        await Task.detached(priority: .userInitiated) { () -> Result<DataHubRestorePreview, Failure> in
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return .failure(.unreadable) }
            return makePreview(data: data, title: title, context: ModelContext(container))
        }.value
    }

    static func preview(data: Data, title: String, container: ModelContainer) async -> Result<DataHubRestorePreview, Failure> {
        await Task.detached(priority: .userInitiated) { makePreview(data: data, title: title, context: ModelContext(container)) }.value
    }

    nonisolated static func makePreview(data: Data, title: String, context: ModelContext) -> Result<DataHubRestorePreview, Failure> {
        let inspection = BackupInspection.inspect(data)
        if let problem = inspection.problem { return .failure(.refused(problem)) }
        guard let file = try? Backup.decodeFile(data), let current = try? Backup.currentStamps(context: context) else {
            return .failure(.refused(.notABackup))
        }
        let settings = file.settings ?? [:]
        return .success(DataHubRestorePreview(
            title: title, data: data, details: DataHubFolder.details(of: data),
            diff: BackupDiff.make(file: Backup.stamps(of: file), current: current),
            settingsChanges: LaunchMode.isSandboxed ? Array(settings.keys).sorted() : BackupSettingsSnapshot.changes(in: settings),
            settings: settings, isFromNewerApp: inspection.isFromNewerApp, hasDataHere: !Backup.counts(context: context).isEmpty))
    }

    enum Outcome: Equatable {
        /// The toast's subtitle („140 Fahrten, 2 Tickets … importiert“).
        case restored(String)
        case failed(String)
    }

    /// „Wiederherstellen“: safety backup first (no copy, no restore), then the merge, the reminders of restored tickets and the
    /// staged settings.
    @MainActor
    static func run(_ preview: DataHubRestorePreview, includeSettings: Bool, app: AppState, context: ModelContext) async -> Outcome {
        let safety = await AutoBackupService.shared.safetyBackup(.beforeRestore, container: context.container)
        guard safety.allowsDestructiveStep else {
            return .failed("Die Sicherung davor ging nicht – es wurde nichts geändert.")
        }
        do {
            let schedulesBefore = routeSchedules(context: context)   // MARK: review-daten
            _ = try Backup.restoreChecked(preview.data, context: context)
            let repository = Repository(context: context, app: app)
            repository.commit()
            // Restored tickets need their renewal reminders (no-op when reminders are off).
            for ticket in repository.liveTickets() where !ticket.isExpired {
                repository.scheduleReminders(for: ticket)
            }
            await refreshRouteReminders(before: schedulesBefore, context: context)   // MARK: review-daten
            if includeSettings && !preview.settings.isEmpty { BackupSettingsSnapshot.stage(preview.settings) }
            return .restored(restoredLine(preview, includeSettings: includeSettings))
        } catch let error as DataHubRestoreError {
            return .failed(error.errorDescription ?? "Die Datei ist kein gültiges KlimaBilanz-Backup.")
        } catch {
            return .failed("Die Datei ist kein gültiges KlimaBilanz-Backup.")
        }
    }

    /// MARK: review-daten – „Meine Routen“: the pattern of each saved route before a restore.
    @MainActor
    static func routeSchedules(context: ModelContext) -> [UUID: String] {
        let routes = (try? context.fetch(FetchDescriptor<FavoriteRouteEntity>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        return Dictionary(routes.map { ($0.id, $0.scheduleRaw) }, uniquingKeysWith: { first, _ in first })
    }

    /// MARK: review-daten – a route whose pattern the restore brought or changed gets its reminders again (never asking iOS for
    /// permission here); every other route keeps what it has, so an alarm paused in „Alarme“ stays paused.
    @MainActor
    static func refreshRouteReminders(before: [UUID: String], context: ModelContext) async {
        guard !LaunchMode.isSandboxed else { return }
        let routes = (try? context.fetch(FetchDescriptor<FavoriteRouteEntity>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        for route in routes where (before[route.id] ?? "") != route.scheduleRaw {
            await SavedRouteReminders.apply(to: route, requestingPermission: false)
        }
    }

    /// MARK: review-daten – the toast says what the preview promised, Fahrten counted like the app („12 neue Fahrten, 3 geänderte ·
    /// 1 Ticket“). `ImportResult.summary` counted every changed row, deletions and the legs of a journey included („1 Tickets“).
    static func restoredLine(_ preview: DataHubRestorePreview, includeSettings: Bool) -> String {
        let settings = includeSettings && !preview.settingsChanges.isEmpty
        guard let rows = preview.diff.appliedLine else {
            return settings ? "Einstellungen gelten ab dem nächsten Start" : "Nichts geändert"
        }
        return rows + (settings ? " · Einstellungen beim nächsten Start" : "")
    }

    /// German names of the settings keys, for the preview (unknown keys say what they are by their group).
    static func settingTitle(_ key: String) -> String {
        switch key {
        case "appearance": "Erscheinungsbild"
        case "defaultDiscount": "Ermäßigung"
        case "defaultTravelClass": "Klasse"
        case "homeStationID": "Heimatbahnhof"
        case "hapticsEnabled": "Haptik"
        case "autoUpdateCheck": autoCheckTitle
        case "renewalRemindersEnabled": "Verlängerungs-Erinnerung"
        case "weeklySummaryEnabled": "Wochenrückblick"
        case "localAIEnabled": "KI auf dem Gerät"
        case "map.layers", "atlas.mapLook": "Karte"
        #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
        case "planner.options", "planner.sort": "Fahrplan"
        #endif
        case "commute.settings.v1": "Pendeln"
        case "calendarSuggestions.prefs.v1": "Kalender-Vorschläge"
        case "kb.whatif.scenarios.v1": "Was-wäre-wenn"
        case "rules.v1": "Automatik-Regeln"
        default:
            if key.hasPrefix("theme.") { "Look & Feel" }
            else if key.hasPrefix("features.") { "Funktionen" }
            else if key.hasPrefix("dash.") || key.hasPrefix("goals.") { "Übersicht" }
            else { otherTitle(key) }
        }
    }

    /// Settings of a feature this build does not have (a backup of another build) come along without its name.
    private static func otherTitle(_ key: String) -> String {
        #if NOLIVE
        key.hasPrefix("radar") || key.hasPrefix("planner.") ? "Weitere Einstellungen" : key
        #else
        key.hasPrefix("radar") ? "Zug-Radar" : key
        #endif
    }

    /// „Automatisch prüfen“: the tariffs, and in the sideload build the app itself.
    private static var autoCheckTitle: String {
        #if APPSTORE
        "Automatische Tarif-Prüfung"
        #else
        "Update-Prüfung"
        #endif
    }

    /// „Look & Feel, Zug-Radar, Pendeln“ – each group once.
    static func settingsLine(_ keys: [String]) -> String {
        var seen: [String] = []
        for title in keys.map(settingTitle) where !seen.contains(title) { seen.append(title) }
        return seen.joined(separator: ", ")
    }
}
