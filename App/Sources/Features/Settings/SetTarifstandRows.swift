import SwiftUI
import KlimaCore

// MARK: tarifstand – Einstellungen › Preisberechnung › „Tarifstand“ and „Jetzt prüfen“ (docs/TARIFF_FRESHNESS.md).

/// Two rows of the price section: „Tarifstand“ with the three dates behind the numbers (from the relation table in use, the
/// catalogue and the cache) opening the details page, and „Jetzt prüfen“ – a forced look for newer prices that answers
/// Aktuell, Aktualisiert, Kein Netz or Fehlgeschlagen. Nothing is claimed that the data does not hold: a missing date is left out.
struct SetTarifstandRows: View {
    @Environment(AppState.self) private var app
    @Environment(\.tariffNoticeInput) private var injected
    @Environment(\.tarifCheckPreset) private var preset
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var check: TarifCheck

    init() {
        _check = State(initialValue: TarifCheck())
    }

    var body: some View {
        let input = injected ?? app.tariffNoticeInput()
        let state = input.freshness
        NavigationLink {
            TariffNoticeSheet(input: injected, showsClose: false)
                .navigationTitle("Tarifstand")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            // At accessibility sizes the pill goes under the label instead of squeezing it.
            rowLayout {
                SetRowLabel(title: "Tarifstand", subtitle: summary(input), symbol: "calendar.badge.clock", tint: Theme.dawn)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Spacing.xs) }
                if !state.isCurrent {
                    SetPill(text: "Hinweis", symbol: "exclamationmark.circle.fill", tint: Theme.summitText)
                        .motionTransition(.pop)
                }
            }
            .motionAnimation(Motion.smooth, value: state)
        }
        checkRow(input)
        #if APPSTORE
        autoCheckToggle
        #endif
    }

    #if APPSTORE
    /// „Automatisch prüfen“: in the sideload build it belongs to Updates, where it also covers the app itself (SetUpdatesSection).
    private var autoCheckToggle: some View {
        @Bindable var settings = app.settings
        return Toggle(isOn: $settings.autoUpdateCheck) {
            SetRowLabel(title: "Automatisch prüfen", subtitle: "Neue Ticketpreise beim Öffnen, höchstens alle 12 Stunden",
                        symbol: "clock.arrow.circlepath", tint: Theme.pine)
                .setSymbolOnEnable(settings.autoUpdateCheck, .rotate)
        }
        .haptic(.selection, trigger: settings.autoUpdateCheck)
    }
    #endif

    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
    }

    private func summary(_ input: TariffNoticeInput) -> String {
        TariffFreshness.summaryLine(fareValidFrom: input.fareValidFrom,
                                    ticketPricesAsOf: TariffFreshness.ticketPricesAsOf(catalog: input.catalog, now: input.now),
                                    lastCheck: input.lastCheck)
    }

    private var hasSource: Bool {
        app.tariffs.tariffsURL(manifestHint: app.updateManifest) != nil
    }

    /// The arrows turn while it runs; the result (word, symbol, one haptic) stays in the row until the next check.
    private func checkRow(_ input: TariffNoticeInput) -> some View {
        Button {
            Task { await check.run(app: app) }
        } label: {
            rowLayout {
                SetRowLabel(title: "Jetzt prüfen",
                            subtitle: hasSource || LaunchMode.isScreenshot ? nil : "Keine Online-Quelle eingerichtet",
                            symbol: "arrow.triangle.2.circlepath", tint: Theme.glacier, isBusy: check.isChecking)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Spacing.xs) }
                SetBusyIndicator(isBusy: check.isChecking)
                if case .finished(let result) = check.phase {
                    SetPill(text: result.title, symbol: result.symbol, tint: result.isSuccess ? Theme.positiveText : Theme.summitText)
                        .motionTransition(.pop)
                }
            }
            .motionAnimation(Motion.smooth, value: check.phase)
        }
        .disabled(check.isChecking || (!hasSource && !LaunchMode.isScreenshot))
        .task { if let preset { check.preset(preset) } }   // demo fixture: a finished check
        .tarifCheckFeedback(check)
        .accessibilityValue(check.isChecking ? "Wird geprüft" : "")
    }
}
