import SwiftUI
import KlimaCore

// MARK: commute – the three quiet faces of the Pendel-Modus card (docs/COMMUTE.md §1): the invitation „Ist das dein
// Arbeitsweg?“, the compact „Nächste Pendelfahrt heute 17:12“ outside the live window, and „Stammstrecke fehlt“. Also what the card
// inside the window shares with and without live data (header, plan line) and the plan card of a build without live data.

// MARK: - Invitation

/// Asked only when the detector is confident and the pair was not declined in the last 30 days. „Ja, merken“ makes it the
/// Stammstrecke; „Nein“ keeps it quiet for 30 days (with „Rückgängig“ in the toast).
struct CommuteInviteCard: View {
    let guess: CommuteGuess
    var onAccept: () -> Void
    var onDecline: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlassCard(padding: Theme.Spacing.m, tint: Theme.glacier) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accentText)
                        .symbolEffect(.pulse, options: .nonRepeating)
                        .symbolEffectsRemoved(reduceMotion || MotionPolicy.isStatic)
                        .accessibilityHidden(true)
                    Kicker(text: "Pendel-Modus", color: Theme.accentText)
                }
                Text("Ist das dein Arbeitsweg?")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(TripRow.short(guess.origin.name)) \(Image(systemName: "arrow.left.arrow.right")) \(TripRow.short(guess.destination.name))")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("\(TripRow.short(guess.origin.name)) und \(TripRow.short(guess.destination.name))")
                Text(evidence)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                // The promise matches what the card will show: without live data it is the plan.
                Group {
                    #if NOLIVE   // docs/APP_STORE_PLAN.md, T3
                    Text("Dann zeigt dir die Übersicht, wann deine nächste Pendelfahrt ansteht – und du erfasst sie mit einem Tipp.")
                    #else
                    if app.live.timetableUnavailable == nil || app.live.isDemo {
                        Text("Dann zeigt dir die Übersicht vor der Abfahrt die nächsten Züge mit Verspätung, Gleis und einer Alternative.")
                    } else {
                        Text("Dann zeigt dir die Übersicht vor der Abfahrt deinen Plan – mit Live-Daten auch Verspätung, Gleis und eine Alternative.")
                    }
                    #endif
                }
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                buttons
                    .padding(.top, Theme.Spacing.xxs)
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var buttons: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Spacing.xs))
                                                  : AnyLayout(HStackLayout(spacing: Theme.Spacing.xs))
        layout {
            Button(action: onAccept) {
                Label("Ja, merken", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.prominentTint)
            .accessibilityLabel("Ja, als Stammstrecke merken")
            Button(action: onDecline) {
                Label("Nein", systemImage: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .accessibilityLabel("Nein, das ist nicht mein Arbeitsweg")
            .accessibilityHint("Fragt 30 Tage nicht mehr nach")
        }
        .controlSize(.large)
    }

    /// „34 Fahrten an 17 Tagen in 7 Wochen · Mo–Fr · meist 07:20 hin, 17:10 zurück“ – the trips counted like Statistik counts
    /// them (a „Hin und retour“ is one Fahrt), so the two never disagree about the same rides.
    private var evidence: String {
        var parts = ["\(guess.trips) \(guess.trips == 1 ? "Fahrt" : "Fahrten") an \(guess.days) Tagen in \(guess.weeks) Wochen"]
        parts.append(CommutePlan(weekdays: guess.weekdays).dayText)
        if let out = guess.outboundMinute, let back = guess.returnMinute {
            parts.append("meist \(CommutePlan.clockText(out)) hin, \(CommutePlan.clockText(back)) zurück")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Compact (outside the window)

/// „Nächste Pendelfahrt heute 17:12“ from the plan – no request is made outside the live window.
struct CommuteCompactCard: View {
    let slot: CommuteSlot
    let now: Date

    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    private var model: CommuteModel { .shared }

    var body: some View {
        let ends = model.ends(slot.direction)
        let when = CommuteWindow.dayText(slot.departure, now: now, calendar: .vienna)
        let actions = CommuteActions(app: app)
        GlassCard(padding: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: Theme.Spacing.s) {
                    Image(systemName: slot.direction == .outbound ? "sunrise.fill" : "sunset.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Theme.accentText)
                        .frame(width: 44, height: 44)
                        .background(Theme.glacier.opacity(0.14), in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Kicker(text: "Pendeln · \(slot.direction.title)", color: Theme.accentText)
                        Text("Nächste Pendelfahrt \(when)")
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                        if let ends {
                            Text("\(TripRow.short(ends.from.name)) → \(TripRow.short(ends.to.name))")
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        // When the trains come, on a line of its own (it never breaks inside „Live ab 16:27“).
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    if !typeSize.isAccessibilitySize {
                        logButton(actions)
                    }
                }
                if typeSize.isAccessibilitySize {
                    logButton(actions).padding(.top, Theme.Spacing.s)
                }
            }
        }
        .contextMenu {
            Button("Fahrt erfassen", systemImage: "plus.circle.fill") { actions.logTrip(now: now) }
            #if !NOLIVE
            Button("Verbindung suchen", systemImage: "slider.horizontal.3") { actions.changeConnection(shown: slot.direction) }
            Button("Rückfahrt planen", systemImage: "arrow.uturn.backward") { actions.planReturn(shown: slot.direction, now: now) }
            #endif
            Button("Pendel-Einstellungen", systemImage: "gearshape") { model.showsSetup = true }
        }
        .accessibilityActions {
            #if !NOLIVE
            Button("Verbindung suchen") { actions.changeConnection(shown: slot.direction) }
            Button("Rückfahrt planen") { actions.planReturn(shown: slot.direction, now: now) }
            #endif
            Button("Pendel-Einstellungen") { model.showsSetup = true }
        }
    }

    #if NOLIVE
    /// Where the time comes from.
    private var note: String { "laut deinem Plan · \(model.settings.plan.dayText)" }
    #else
    /// Outside the window nothing is asked, so nothing is „updated“ by opening the app: the line says when the trains come –
    /// „Live ab 16:27“, „Live morgen ab 06:35“, „Live Mo ab 06:35“ (45 minutes before the plan's departure) – or that the card
    /// stays with the plan without live data.
    private var note: String {
        guard model.liveUnavailable(app.live) == nil else { return "laut Plan, ohne Live-Daten" }
        let opens = slot.departure.addingTimeInterval(-Double(CommuteWindow.leadMinutes * 60))
        let clock = CommutePlan.clockText(CommuteWindow.minuteOfDay(opens, calendar: .vienna))
        let day = CommuteWindow.dayText(opens, now: now, calendar: .vienna).split(separator: " ").first.map(String.init) ?? ""
        return day == "heute" || day.isEmpty ? "Live ab \(clock)" : "Live \(day) ab \(clock)"
    }
    #endif

    @ViewBuilder
    private func logButton(_ actions: CommuteActions) -> some View {
        if typeSize.isAccessibilitySize {
            Button { actions.logTrip(now: now) } label: {
                Label("Fahrt erfassen", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.prominentTint)
            .controlSize(.large)
        } else {
            Button { actions.logTrip(now: now) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(Theme.prominentTint)
            .accessibilityLabel("Pendelfahrt erfassen")
        }
    }
}

// MARK: - Needs a route

/// The mode is on, but the Stammstrecke (or its weekdays) is missing: one tap opens the setup.
struct CommuteNeedsRouteCard: View {
    var title = "Stammstrecke fehlt"
    #if NOLIVE
    var subtitle = "Wähle deine Strecke, dann zeigt die Karte hier deine nächste Pendelfahrt."
    #else
    var subtitle = "Wähle deine Strecke, dann zeigt die Karte hier vor der Abfahrt die nächsten Züge."
    #endif
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            GlassCard(padding: Theme.Spacing.m) {
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                        .frame(width: 44, height: 44)
                        .background(Theme.glacier.opacity(0.14), in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Kicker(text: "Pendeln", color: Theme.accentText)
                        Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.pressableCard)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet die Pendel-Einstellungen")
    }
}

// MARK: - Inside the window

/// The top of the card inside the window: direction and route, the countdown and „Richtung tauschen“.
struct CommuteCardHeader: View {
    let slot: CommuteSlot
    let direction: CommuteDirection
    /// The departure the countdown counts to.
    let target: Date
    let now: Date
    /// The plan's time (no live data).
    let isPlan: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var swapTick = 0
    private var model: CommuteModel { .shared }

    var body: some View {
        let ends = model.ends(direction)
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
                             : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.s))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 12.5, weight: .bold))   // the kicker's own fixed size
                        .foregroundStyle(Theme.accentText)
                        .accessibilityHidden(true)
                    Kicker(text: "Pendeln · \(direction.title)", color: Theme.accentText)
                }
                if let ends {
                    CommuteRouteTitle(from: ends.from.name, to: ends.to.name)
                }
            }
            .layoutPriority(1)
            if !stacked { Spacer(minLength: Theme.Spacing.xs) }
            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                CommuteCountdown(target: target, now: now, isPlan: isPlan)
                Button {
                    swapTick += 1
                    withMotion(Motion.bouncy) { model.swapDirection(for: slot) }
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 15, weight: .bold))
                        .rotationEffect(.degrees(direction == .outbound ? 0 : 180))
                        .frame(width: 40, height: 40)
                        .contentShape(.circle)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .haptic(.tap, trigger: swapTick)
                .accessibilityLabel("Richtung tauschen")
                .accessibilityHint(direction == .outbound ? "Zeigt die Rückfahrt" : "Zeigt die Hinfahrt")
            }
        }
    }
}

/// „07:20 laut deinem Plan · Mo–Fr“.
struct CommutePlanLine: View {
    let direction: CommuteDirection
    private var model: CommuteModel { .shared }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            Text(CommutePlan.clockText(model.settings.plan.minute(for: direction)))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Text("laut deinem Plan · \(model.settings.plan.dayText)")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

#if NOLIVE   // docs/APP_STORE_PLAN.md, T3
/// The card inside the window of a build without live data: route, countdown and time of the plan, and the ride in one tap.
struct CommutePlanCard: View {
    let slot: CommuteSlot
    let now: Date

    @Environment(AppState.self) private var app
    private var model: CommuteModel { .shared }

    var body: some View {
        let direction = model.direction(for: slot)
        let items = actionItems(direction: direction)
        GlassCard(padding: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                CommuteCardHeader(slot: slot, direction: direction, target: target(direction), now: now, isPlan: true)
                CommutePlanLine(direction: direction)
                CommuteActionGrid(items: items)
                    .padding(.top, Theme.Spacing.xxs)
            }
        }
        .contextMenu {
            ForEach(items) { item in Button(item.title, systemImage: item.symbol, action: item.action) }
            Button("Richtung tauschen", systemImage: "arrow.left.arrow.right") { withMotion(Motion.bouncy) { model.swapDirection(for: slot) } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            ForEach(items) { item in Button(item.title, action: item.action) }
            Button("Richtung tauschen") { model.swapDirection(for: slot) }
        }
        .celebrate(trigger: model.focusTick, haptic: nil)
    }

    /// The slot's departure; after „Richtung tauschen“ the plan's next departure the other way – the countdown and the plan line
    /// always speak of the same ride.
    private func target(_ direction: CommuteDirection) -> Date {
        guard direction != slot.direction else { return slot.departure }
        let slots = CommuteWindow.slots(around: now, plan: model.settings.plan, calendar: .vienna)
        return slots.first { $0.direction == direction && $0.departure > now }?.departure ?? slot.departure
    }

    private func actionItems(direction: CommuteDirection) -> [CommuteActionItem] {
        [CommuteActionItem(title: "Fahrt erfassen", symbol: "plus.circle.fill", isPrimary: true) {
            CommuteActions(app: app).logTrip(now: now, shown: direction)
        },
         CommuteActionItem(title: "Plan ändern", symbol: "calendar.badge.clock") { model.showsSetup = true }]
    }
}
#endif
