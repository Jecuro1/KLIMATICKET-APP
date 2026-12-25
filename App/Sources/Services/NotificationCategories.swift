import UserNotifications

/// Every notification category of the app, registered in one place. `setNotificationCategories` replaces the whole set,
/// so two callers registering their own would drop each other's actions.
enum NotificationCategories {
    #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
    /// "Live verfolgen" notices (docs/OEBB_LIVE.md §R8). Actions: details, log the ride, stop following.
    static let followNotice = "live.follow"
    static let followDetails = "live.follow.details"
    static let followLog = "live.follow.log"
    static let followStop = "live.follow.stop"
    /// MARK: exitalarm – the Aussteige-Wecker notifications (docs/EXIT_ALARM.md §3). Actions: acknowledge, snooze.
    static let exitAlarm = "exitalarm"
    static let exitAlarmAcknowledge = "exitalarm.ack"
    static let exitAlarmSnooze = "exitalarm.snooze"
    #endif

    static func registerAll() {
        // MARK: tripdetect – the "Fahrt erkannt?" notice has no action: a ride is never added without looking at it first.
        // The body names the stations of the ride. Where the person hides previews (Einstellungen › Mitteilungen › Vorschauen), iOS shows the
        // placeholder instead: where someone was is nobody's business on a locked screen.
        let suggestion = UNNotificationCategory(identifier: TripDetectionService.notificationCategory, actions: [], intentIdentifiers: [],
                                                hiddenPreviewsBodyPlaceholder: "Ein Fahrten-Vorschlag wartet in der Übersicht.")
        var categories = [suggestion] + AutoNotifications.categories   // MARK: automation – „Regel ansehen“ (and „Kurzbefehl starten“ for a rule that offers one), docs/AUTOMATION.md §3
        #if !NOLIVE
        let follow = UNNotificationCategory(
            identifier: followNotice,
            actions: [
                UNNotificationAction(identifier: followDetails, title: "Details öffnen", options: [.foreground]),
                UNNotificationAction(identifier: followLog, title: "Fahrt erfassen", options: [.foreground]),
                UNNotificationAction(identifier: followStop, title: "Nicht mehr verfolgen", options: [.destructive]),
            ],
            intentIdentifiers: [])
        // MARK: exitalarm – "Quittieren" works without opening the app; "5 Min später" too (no .foreground option).
        let exitAlarmCategory = UNNotificationCategory(
            identifier: exitAlarm,
            actions: [
                UNNotificationAction(identifier: exitAlarmAcknowledge, title: "Quittieren", options: []),
                UNNotificationAction(identifier: exitAlarmSnooze, title: "5 Min später", options: []),
            ],
            intentIdentifiers: [])
        categories += [follow, exitAlarmCategory]
        #endif
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories))
    }
}
