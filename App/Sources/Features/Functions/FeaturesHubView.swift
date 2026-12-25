import SwiftUI
import SwiftData
import KlimaCore

// MARK: funktionen – Einstellungen › Funktionen (docs/FUNCTIONS_HUB.md §2): „Was kann die App, was davon ist an, und was sendet
// sie?“. The mosaic of every feature, the Offline-Modus at the top, a note for everything that is hidden right now, the way to the
// Datenschutz-Überblick, and one row per feature – grouped, searchable, each with its switch, its state and „Was wird gesendet?“.

struct FeaturesHubView: View {
    /// Opened by a link to a hidden feature: the list scrolls to its row and lights it up.
    var focus: FeatureID? = nil
    /// Presented as a sheet (`FeatureLinkHost`): a „Fertig“ button.
    var isSheet = false
    /// CI scenes: a row the list scrolls to after the first frame, and a row whose „Was wird gesendet?“ opens.
    var screenshotAnchor: FeatureID? = nil
    var screenshotFlows: FeatureID? = nil

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<TicketEntity> { $0.deletedAt == nil }) private var tickets: [TicketEntity]
    @State private var query = ""
    @State private var highlighted: FeatureID?
    @State private var openPage: FeatureID?
    @State private var changeTick = 0

    private var center: FeatureCenter { .shared }

    private enum Words {
        #if NOLIVE   // docs/APP_STORE_PLAN.md, T3
        static let privacy = "Wer was bekommt und wann – und was auf dem iPhone bleibt"
        #else
        static let privacy = "Wer was bekommt, wann – und wie viele Live-Anfragen wirklich rausgingen"
        #endif
    }

    var body: some View {
        let ctx = center.context(app: app)
        let settings = center.settings
        let notes = FeatureGate.hiddenNotes(settings: settings, context: ctx)
        ScrollViewReader { proxy in
            List {
                if query.isEmpty {
                    heroSection(settings: settings, context: ctx, hiddenCount: notes.count)
                    #if !NOLIVE
                    offlineSection
                    #endif
                    if !notes.isEmpty { notesSection(notes, proxy: proxy) }
                    privacySection
                }
                ForEach(FeatureGroup.allCases) { group in
                    let rows = AppFlavor.features.features(in: group).filter(matches)   // MARK: appstore – only what this build has
                    if !rows.isEmpty { groupSection(group, rows: rows, settings: settings, context: ctx) }
                }
                if !query.isEmpty && !AppFlavor.features.features.contains(where: matches) {
                    Section {
                        Text("Keine Funktion passt zu „\(query)“.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .listRowBackground(Theme.surface)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(Theme.Spacing.l)
            .listSectionMargins(.horizontal, Theme.Spacing.cardGutter)
            .scrollContentBackground(.hidden)
            .background { SetBackdrop() }
            .tint(Theme.accent)
            .navigationTitle("Funktionen")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Funktion suchen")
            .toolbar { toolbar }
            .revealScope()
            .motionAnimation(Motion.smooth, value: notes.map(\.id))
            .motionAnimation(Motion.smooth, value: center.offlineMode)
            .haptic(.selection, trigger: changeTick)
            .navigationDestination(item: $openPage) { id in ownPage(id) }
            .task { await scrollToFocus(proxy) }
            // MARK: review-funktionen – the notice permission, again after a trip to the iOS Settings
            .task { await center.refreshNotificationPermission(app: app) }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await center.refreshNotificationPermission(app: app) }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isSheet {
            ToolbarItem(placement: .confirmationAction) {
                Button("Fertig") { dismiss() }.fontWeight(.semibold)
            }
        }
    }

    private func matches(_ descriptor: FeatureDescriptor) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }
        return [descriptor.title, descriptor.line, descriptor.group.title].contains { $0.localizedStandardContains(needle) }
    }

    // MARK: Hero

    private func heroSection(settings: FeatureSettings, context: FeatureContext, hiddenCount: Int) -> some View {
        let statuses = context.build.features.map { FeatureGate.status($0.id, settings: settings, context: context) }
        return Section {
            FeatureHubHero(statuses: statuses, offlineMode: center.offlineMode, hiddenCount: hiddenCount)
                .reveal(order: 0)
                .listRowBackground(Theme.surface)
        } footer: {
            // MARK: review-funktionen – not every switch hides something (Haptik, Live-Preise, Erinnerungen change what happens)
            SetFooter(text: "Knöpfe und Karten einer ausgeschalteten Funktion verschwinden – nicht grau, sondern weg. Darunter steht immer, was gerade ausgeblendet ist.")
        }
    }

    // MARK: Offline-Modus

    #if !NOLIVE
    private var offlineSection: some View {
        Section {
            FeatureOfflineCard(isOn: Binding(get: { center.offlineMode },
                                             set: { on in
                                                 withMotion(Motion.smooth) { center.setOfflineMode(on, app: app) }
                                             }))
                .reveal(order: 1)
                .listRowBackground(Theme.surface)
                .id("offline")
        } header: {
            SetSectionHeader(title: "Offline-Modus")
        } footer: {
            SetFooter(text: FeaturePrivacy.offlineConsent)
        }
    }
    #endif

    // MARK: Hidden

    private func notesSection(_ notes: [FeatureHiddenNote], proxy: ScrollViewProxy) -> some View {
        Section {
            ForEach(notes) { note in
                Button {
                    withMotion(Motion.smooth) { proxy.scrollTo(Self.rowAnchor(note.id), anchor: .center) }
                    flash(note.id)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                        Image(systemName: "eye.slash")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.summitText)
                        Text(note.text)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Springt zur Funktion")
                .listRowBackground(Theme.surface)
                .motionTransition(.rise)
            }
        } header: {
            SetSectionHeader(title: notes.count == 1 ? "Gerade ausgeblendet" : "Gerade ausgeblendet · \(notes.count)")
        }
    }

    // MARK: Datenschutz

    private var privacySection: some View {
        Section {
            NavigationLink {
                FeaturePrivacyView()
            } label: {
                SetRowLabel(title: "Datenschutz-Überblick", subtitle: Words.privacy, symbol: "hand.raised.fill", tint: Theme.pine)
            }
            .listRowBackground(Theme.surface)
        } footer: {
            #if !NOLIVE
            SetFooter(text: FeaturePrivacy.consentLine)
            #endif
        }
    }

    // MARK: Groups

    private func groupSection(_ group: FeatureGroup, rows: [FeatureDescriptor], settings: FeatureSettings,
                              context: FeatureContext) -> some View {
        Section {
            ForEach(rows) { descriptor in
                let status = FeatureGate.status(descriptor.id, settings: settings, context: context)
                FeatureHubRow(descriptor: descriptor, status: status,
                              statusLine: FeatureGate.statusLine(descriptor.id, settings: settings, context: context),
                              dependency: enableableDependency(status),
                              onToggle: { on in toggle(descriptor.id, on) },
                              onEnableDependency: { dependency in toggle(dependency, true) },
                              onOpenPage: { openPage = descriptor.id },
                              opensFlowsForScreenshot: descriptor.id == screenshotFlows)
                    .id(Self.rowAnchor(descriptor.id))
                    .listRowBackground(highlighted == descriptor.id ? Theme.accent.opacity(0.16) : Theme.surface)
            }
        } header: {
            SetSectionHeader(title: group.title)
        }
    }

    /// The feature it needs, when one tap there would bring this one back (not while the Offline-Modus holds it).
    private func enableableDependency(_ status: FeatureStatus) -> FeatureID? {
        guard case .needs(let dependency)? = status.offReason, !center.offlineMode,
              dependency.descriptor.control == .toggle else { return nil }
        return dependency
    }

    private func toggle(_ id: FeatureID, _ on: Bool) {
        withMotion(Motion.smooth) {
            center.set(id, on, app: app, tickets: tickets, context: context)
        }
        changeTick += 1
    }

    @ViewBuilder
    private func ownPage(_ id: FeatureID) -> some View {
        switch id {
        case .tripDetection:
            TripDetectSettingsView()
        // MARK: integrate-wave2 – the wave-2 features open the page their Einstellungen row opens
        case .commute:
            CommuteSettingsPage()
        case .calendarSuggestions:
            CalendarSettingsPage()
        case .automation:
            AutoRulesView()
        #if NOLIVE
        default:
            EmptyView()   // the others are switches
        #else
        case .exitAlarm:
            FeatureSectionPage(title: id.title) { SetExitAlarmSection() }
        default:
            FeatureSectionPage(title: id.title) { SetFollowNoticesSection() }
        #endif
        }
    }

    // MARK: Focus

    /// The scroll id of a feature's row – not the bare id, which the hidden note of the same feature carries as its identity.
    private static func rowAnchor(_ id: FeatureID) -> String { "row.\(id.rawValue)" }

    private func scrollToFocus(_ proxy: ScrollViewProxy) async {
        guard let target = focus ?? screenshotAnchor else { return }
        // A sheet first finishes sliding in; the list measures its lazy rows on the way, so a second pass lands exactly.
        try? await Task.sleep(for: .milliseconds(isSheet ? 650 : 450))
        withMotion(Motion.smooth) { proxy.scrollTo(Self.rowAnchor(target), anchor: .center) }
        if focus != nil { flash(target) }
        try? await Task.sleep(for: .milliseconds(500))
        withMotion(Motion.smooth) { proxy.scrollTo(Self.rowAnchor(target), anchor: .center) }
    }

    /// The row lights up for a moment (stays lit in screenshots).
    private func flash(_ id: FeatureID) {
        withMotion(Motion.smooth) { highlighted = id }
        guard !MotionPolicy.isScreenshot else { return }   // MARK: review-themes – Bewegung „Aus“ still clears the light
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            if highlighted == id { withMotion(Motion.smooth) { highlighted = nil } }
        }
    }
}

#if !NOLIVE
/// A settings section on its own page (Live-Mitteilungen from the hub).
struct FeatureSectionPage<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        List { content }
            .listStyle(.insetGrouped)
            .listSectionSpacing(Theme.Spacing.l)
            .listSectionMargins(.horizontal, Theme.Spacing.cardGutter)
            .scrollContentBackground(.hidden)
            .background { SetBackdrop() }
            .tint(Theme.accent)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// The Fahrplan's „aus“ card while the Offline-Modus is on (PlannerUnavailableView, `// MARK: funktionen`).
struct FeatureOfflinePlannerNotice: View {
    var onSettings: () -> Void
    @Environment(AppState.self) private var app

    var body: some View {
        PlannerNoticeCard(symbol: "wifi.slash", title: "Offline-Modus ist an",
                          message: "Solange er an ist, fragt KlimaBilanz nichts bei der ÖBB ab – kein Fahrplan, keine Live-Preise. Deine Fahrten und Normalpreise funktionieren weiter.",
                          actionTitle: "Offline-Modus beenden",
                          action: { withMotion(Motion.smooth) { FeatureCenter.shared.setOfflineMode(false, app: app) } },
                          tint: Theme.dawn)
    }
}
#endif
