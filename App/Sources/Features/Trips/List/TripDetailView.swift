import SwiftUI
import SwiftData
import MapKit
import KlimaCore

/// Fahrt-Detail: big value on the sky, route hero, stat tiles, map, fare explanation, note and actions.
///
/// Motion (docs/MOTION.md): zooms out of its list row; the value counts in once and rolls after an edit; the cards rise
/// in one short stagger; scrolling, the numeral condenses behind the cards and the bar title becomes the route.
struct TripDetailView: View {
    let trip: TripEntity
    /// Opens the journey this trip is a leg of ("Reise mit Etappen") – nil where there is no journey detail to push.  // MARK: trips
    var openJourney: ((UUID) -> Void)? = nil

    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.colorScheme) private var colorScheme

    @Query(filter: #Predicate<TicketEntity> { $0.deletedAt == nil }, sort: \TicketEntity.startDate, order: .reverse)
    private var tickets: [TicketEntity]
    @Query(filter: #Predicate<FavoriteRouteEntity> { $0.deletedAt == nil }, sort: \FavoriteRouteEntity.sortIndex)
    private var favorites: [FavoriteRouteEntity]

    @State private var isConfirmingDelete = false
    @State private var isShowingFareInfo = false
    /// Bumps when "Als Favorit" made this route a favourite (star burst) / "Heute nochmal fahren" logged it (arrow turns).
    @State private var favoriteBurst = 0
    @State private var repeatTurns = 0
    @State private var routeCache = TripListDetailRouteCache()
    @State private var journeyCache = TripListDetailJourneyCache()   // MARK: trips
    /// Scroll progress of the hero (0 at rest … 1 condensed) – read only by the hero's modifier.
    @State private var condense = ScrollCondense()
    /// The hero has scrolled away: the bar says which trip this is ("St. Anton → Lech"). Flips at a threshold only.
    @State private var showsRouteTitle = false

    var body: some View {
        let info = makeInfo()
        ScrollView {
            VStack(spacing: Theme.Spacing.m) {
                hero
                    .padding(.bottom, Theme.Spacing.xs)
                    .heroCondense(condense, minScale: 0.86, fadeTo: 0.2)
                    .reveal(.focus)
                routeCard(info)
                    .reveal(order: 1)
                if let journey = info.journey {   // MARK: trips – a leg: which journey it belongs to
                    journeyCard(journey)
                        .reveal(order: 1)
                }
                tiles(info)
                    .reveal(order: 2)
                if DelayDiaryRelease.showsEntryPoints { DelayTripRow(trip: trip).reveal(order: 2) }   // MARK: delaydiary – „Verspätung“
                if let route = info.route {
                    // Map(initialPosition:) frames the region once – a new route (Bearbeiten) needs a new map.
                    TripListDetailMap(route: route, mode: trip.mode)
                        .id(route.identity)
                        .reveal(.fade, order: 3)
                }
                fareCard(info)
                    .reveal(order: 4)
                if !trimmedNote.isEmpty {
                    noteCard
                        .reveal(order: 5)
                }
                actionButtons(info)
                    .reveal(order: 6)
            }
            .padding(.horizontal, Theme.Spacing.cardGutter)
            .padding(.top, Theme.Spacing.xs)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .tracksScrollCondense(condense, distance: 200)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 230
        } action: { _, isPast in
            if showsRouteTitle != isPast { showsRouteTitle = isPast }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .revealScope()
        .ambientBackground()
        .navigationTitle(showsRouteTitle ? TripListFormat.routeTitle(trip.fromName, trip.toName, roundTrip: trip.isRoundTrip) : "Fahrt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Bearbeiten") { actions.edit(trip) }
            }
        }
        .confirmationDialog("Fahrt löschen?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Fahrt löschen", role: .destructive) { deleteTrip() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("\(TripListFormat.routeTitle(trip.fromName, trip.toName)) · \(Format.euroPrecise(trip.totalValue)) wird aus deiner Bilanz entfernt.")
        }
    }

    // MARK: Hero

    /// Apple-Weather-style thin numeral straight on the sky.
    private var hero: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Kicker(text: TripListFormat.detailDateLine(trip.date))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("€")
                    .font(Theme.Typography.priceNumeral)
                    .foregroundStyle(Theme.textSecondary)
                // Counts in once; after "Bearbeiten" the digits roll to the new value.
                CountUpText(value: trip.totalValue, delay: 0.1) { Format.number($0, decimals: 2) }
                    .font(Theme.Typography.hero.monospacedDigit())
                    .fontWeight(numeralWeight)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
            heroCaption
            purposePills
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wert dieser Fahrt")
        .accessibilityValue(heroAccessibilityValue)
    }

    private var heroCaption: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.xs) {
                heroCaptionItems
            }
            VStack(spacing: Theme.Spacing.xs) {
                heroCaptionItems
            }
        }
    }

    @ViewBuilder
    private var heroCaptionItems: some View {
        if trip.isRoundTrip {
            TripListPill(title: "Hin & Retour", symbol: "arrow.left.arrow.right")
        }
        Text(heroCaptionText)
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
    }

    /// Purpose and "Mehrwert-Fahrt" (ohne KlimaTicket nicht gefahren) – only when set.
    @ViewBuilder
    private var purposePills: some View {
        if trip.category != nil || trip.isInduced {
            HStack(spacing: Theme.Spacing.xs) {
                if let category = trip.category {
                    MetaCategoryPill(title: category.displayName, symbol: category.symbolName,
                                     color: MetaCategoryStyle.color(category))
                }
                if trip.isInduced {
                    MetaCategoryPill(title: MetaCategoryStyle.inducedTitle, symbol: MetaCategoryStyle.inducedSymbol,
                                     color: MetaCategoryStyle.inducedColor)
                }
            }
            .padding(.top, 2)
        }
    }

    private var heroCaptionText: String {
        trip.isRoundTrip ? "2 × \(Format.euroPrecise(trip.fareEUR)) Normalpreis" : "Normalpreis · eine Richtung"
    }

    /// Ultralight like Apple Weather, sturdier for Bold Text / Increase Contrast and glare in light mode.
    private var numeralWeight: Font.Weight {
        if legibilityWeight == .bold || colorSchemeContrast == .increased { return .regular }
        return colorScheme == .light ? .light : .thin
    }

    private var heroAccessibilityValue: String {
        var text = Format.euroPrecise(trip.totalValue)
        if trip.isRoundTrip { text += ", hin und retour, 2 mal \(Format.euroPrecise(trip.fareEUR))" }
        if let category = trip.category { text += ", \(category.displayName)" }
        if trip.isInduced { text += ", Mehrwert-Fahrt, ohne KlimaTicket nicht gefahren" }
        return "\(text), \(TripListFormat.detailDateLine(trip.date))"
    }

    // MARK: Route

    private func routeCard(_ info: TripListDetailInfo) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(spacing: Theme.Spacing.s) {
                    ModeIcon(mode: trip.mode, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(trip.mode.displayName)
                                .font(Theme.Typography.headline)
                                .foregroundStyle(Theme.textPrimary)
                            if let badge = TripListFormat.badge(for: trip.mode), badge != trip.mode.displayName {
                                TripListModeBadge(text: badge)
                            }
                        }
                        Text(routeMeta)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: 1)
                VStack(alignment: .leading, spacing: 0) {
                    TripListDetailStop(caption: "Von", name: trip.fromName,
                                       subtitle: TripListFormat.stationSubtitle(info.fromStation),
                                       isOrigin: true, color: Theme.modeColor(trip.mode), stationID: info.fromStation?.id)
                    TripListViaDetailStops(vias: trip.via, stations: info.viaStations, color: Theme.modeColor(trip.mode))   // MARK: via
                    TripListDetailStop(caption: "Nach", name: trip.toName,
                                       subtitle: TripListFormat.stationSubtitle(info.toStation),
                                       isOrigin: false, color: Theme.modeColor(trip.mode), stationID: info.toStation?.id)
                }
                if trip.isRoundTrip, let back = ViaText.returnSubtitle(trip.via) {   // MARK: via – the return leg in reverse
                    Label(back.prefix(1).uppercased() + back.dropFirst(), systemImage: "arrow.uturn.backward")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var routeMeta: String {
        var parts: [String] = []
        if trip.distanceKm > 0 { parts.append("\(Format.km(trip.distanceKm)) pro Richtung") }
        if trip.mode == .train || trip.mode == .sBahn { parts.append(trip.travelClass.displayName) }
        if trip.companions > 0 { parts.append(trip.companions == 1 ? "+ 1 Person" : "+ \(trip.companions) Personen") }
        return parts.isEmpty ? "Öffis" : parts.joined(separator: " · ")
    }

    // MARK: Tiles

    @ViewBuilder
    private func tiles(_ info: TripListDetailInfo) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: Theme.Spacing.s) {
                distanceTile
                co2Tile(info)
                perKmTile
                shareTile(info)
            }
        } else {
            Grid(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.s) {
                GridRow {
                    distanceTile
                    co2Tile(info)
                }
                GridRow {
                    perKmTile
                    shareTile(info)
                }
            }
        }
    }

    private var distanceTile: some View {
        let km = trip.totalDistanceKm
        return StatTile(value: km > 0 ? Format.number(km, decimals: km < 10 ? 1 : 0) : "–",
                        unit: km > 0 ? "km" : nil,
                        label: "Distanz",
                        symbol: "point.topleft.down.to.point.bottomright.curvepath",
                        color: Theme.accentSecondary)
    }

    private func co2Tile(_ info: TripListDetailInfo) -> some View {
        let kg = info.co2Kg
        return StatTile(value: Format.number(kg, decimals: kg < 10 ? 1 : 0),
                        unit: "kg",
                        label: "CO₂ gespart",
                        symbol: "leaf.fill",
                        color: Theme.eco)
    }

    private var perKmTile: some View {
        let hasDistance = trip.distanceKm > 0
        return StatTile(value: hasDistance ? Format.euroPrecise(trip.fareEUR / trip.distanceKm) : "–",
                        unit: hasDistance ? "/ km" : nil,
                        label: "Preis pro km",
                        symbol: "eurosign",
                        color: Theme.accent)
    }

    private func shareTile(_ info: TripListDetailInfo) -> some View {
        var value = "–"
        var unit: String?
        // Against the own share (price + add-ons − employer contribution) – the summit everything else measures.
        if let share = info.ticket?.ownShare, share > 0 {
            let percent = trip.totalValue / share * 100
            value = Format.number(percent, decimals: percent < 10 ? 1 : 0)
            unit = "%"
        }
        return StatTile(value: value, unit: unit, label: "Anteil am Ticket", symbol: "ticket.fill", color: Theme.summit)
    }

    // MARK: Fare

    private func fareCard(_ info: TripListDetailInfo) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        fareTitle
                        fareBadge(info)
                    }
                } else {
                    HStack(alignment: .center, spacing: 6) {
                        fareTitle
                        Spacer(minLength: Theme.Spacing.xs)
                        fareBadge(info)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.euroPrecise(trip.fareEUR))
                        .font(Theme.Typography.numberMedium)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("pro Richtung")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                if trip.isRoundTrip {
                    Text("2 × \(Format.euroPrecise(trip.fareEUR)) · Hin + Rück = \(Format.euroPrecise(trip.totalValue))")
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                }
                Text(fareExplanation(info))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var fareTitle: some View {
        HStack(spacing: 6) {
            Kicker(text: "Normalpreis")
            Button {
                isShowingFareInfo = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("So wird der Normalpreis berechnet")
            .popover(isPresented: $isShowingFareInfo) {
                Text(Copy.fareExplanation)
                    .font(.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Theme.Spacing.m)
                    .frame(width: 320)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    @ViewBuilder
    private func fareBadge(_ info: TripListDetailInfo) -> some View {
        if let source = plannerSource {   // MARK: planner – the recorded source, in plain words
            PriceSourceBadge(source: source)
        } else if trip.isFareManual {
            TripListPill(title: "Eigener Preis", symbol: "pencil", foreground: Theme.summitText, fill: Theme.summit)
        } else if let estimate = info.estimate, !keepsRecordedFare {
            if estimate.method == .officialTable && abs(estimate.fareEUR - trip.fareEUR) < 0.05 {
                TripListPill(title: "Offizieller ÖBB-Preis", symbol: "checkmark.seal.fill", foreground: Theme.positiveText, fill: Theme.positive)
            } else {
                TripListPill(title: "Geschätzt", symbol: "wand.and.stars", foreground: Theme.accentText, fill: Theme.accent)
            }
        } else {
            TripListPill(title: "Erfasster Preis", symbol: "checkmark.circle", foreground: Theme.accentText, fill: Theme.accent)
        }
    }

    private var keepsRecordedFare: Bool {
        #if NOLIVE
        keepsLookedUpPrice
        #else
        false
        #endif
    }

    /// MARK: planner – the source saved with the trip (nil for trips from before the live planner: their text stays).
    private var plannerSource: PriceSourceBadge.Source? {
        guard !trip.isFareManual, let source = PriceSource(rawValue: trip.priceSourceRaw) else { return nil }
        switch source {
        #if NOLIVE   // docs/APP_STORE_PLAN.md, T3: a price another build of the app looked up (a restored backup) – see `keepsLookedUpPrice`
        case .liveOebb, .liveVerbund: return nil
        #else
        case .liveOebb, .liveVerbund: return .live(trip.priceProvider.isEmpty ? (source == .liveOebb ? "ÖBB" : "VAO") : trip.priceProvider)
        #endif
        case .table, .cityTicket: return .table
        case .distanceModel: return .estimate
        case .manual: return .edited
        }
    }

    #if NOLIVE
    /// The saved price is neither the table's nor an estimate: it stays as recorded.
    private var keepsLookedUpPrice: Bool { !trip.isFareManual && PriceSource(rawValue: trip.priceSourceRaw)?.isLive == true }
    #endif

    private func fareExplanation(_ info: TripListDetailInfo) -> String {
        #if NOLIVE
        if keepsLookedUpPrice {
            return "Normalpreis \(Format.euroPrecise(trip.fareEUR)) · \(trip.priceProduct.isEmpty ? "" : "\(trip.priceProduct) · ")beim Erfassen gespeichert"
        }
        #else
        // MARK: planner – „Normalpreis € 29,70 · Live-Preis ÖBB · abgefragt 9. Okt., 11:58“
        if plannerSource != nil, case .live(let provider)? = plannerSource, let fetched = trip.priceFetchedAt {
            let product = trip.priceProduct.isEmpty ? "" : "\(trip.priceProduct) · "
            return "Normalpreis \(Format.euroPrecise(trip.fareEUR)) · \(product)Live-Preis \(provider) · abgefragt \(Format.dayMonth(fetched)), \(Format.time(fetched))"
        }
        #endif
        if trip.isFareManual {
            if let estimate = info.estimate {
                return "Diesen Preis hast du selbst eingetragen. Unsere Schätzung für die Strecke: \(Format.euroPrecise(estimate.fareEUR)) (\(estimate.explanation))."
            }
            return "Diesen Preis hast du selbst eingetragen."
        }
        if let estimate = info.estimate {
            if abs(estimate.fareEUR - trip.fareEUR) >= 0.05 {
                return "\(estimate.explanation) · aktuell geschätzt \(Format.euroPrecise(estimate.fareEUR))"
            }
            return estimate.explanation
        }
        return "Für diese Haltestelle liegen keine Tarifdaten vor – der Normalpreis stammt aus deiner Erfassung."
    }

    // MARK: trips – Etappe einer Reise

    /// "🚌›🚆›🚇 · Etappe 2 von 3 · Lech → Wien Praterstern · Reise ›"
    private func journeyCard(_ journey: TripListDetailJourney) -> some View {
        GlassCard(padding: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.s) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: Theme.Spacing.xs) {
                        TripJourneyModeStrip(modes: journey.modes)
                        Kicker(text: "Etappe \(journey.index + 1) von \(journey.modes.count)")
                    }
                    Text("Teil der Reise \(journey.title) · \(Format.euroPrecise(journey.totalValue))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.Spacing.xs)
                if let openJourney {
                    Button {
                        openJourney(journey.id)
                    } label: {
                        Label("Reise", systemImage: "chevron.right")
                            .labelStyle(.titleOnly)
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Ganze Reise ansehen")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Note

    private var trimmedNote: String { trip.note.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var noteCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Kicker(text: "Notiz")
                }
                Text(trimmedNote)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private func actionButtons(_ info: TripListDetailInfo) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            Button {
                repeatToday()
            } label: {
                Label {
                    Text("Heute nochmal fahren · \(Format.euroPrecise(trip.totalValue))")
                } icon: {
                    Image(systemName: "arrow.clockwise")
                        .symbolEffect(.rotate, value: repeatTurns)
                        .symbolEffectsRemoved(reduceMotion || MotionPolicy.isStatic)
                }
            }
            .buttonStyle(.primary)

            HStack(spacing: Theme.Spacing.s) {
                Button {
                    actions.edit(trip)
                } label: {
                    Label("Bearbeiten", systemImage: "pencil")
                        .frame(maxWidth: .infinity)
                }
                Button {
                    addFavorite()
                } label: {
                    Label {
                        Text(favoriteButtonTitle(info))
                            .contentTransition(.interpolate)
                    } icon: {
                        Image(systemName: info.isFavorite ? "star.fill" : "star")
                            .foregroundStyle(Theme.gold)
                            .symbolReplaceTransition()
                            .symbolBounce(on: favoriteBurst)
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(info.isFavorite)
                .celebrationBurst(trigger: favoriteBurst, colors: [Theme.gold, Theme.dawn, Theme.summit])
            }
            .buttonStyle(.glass)
            .controlSize(.large)

            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Label(info.journey == nil ? "Fahrt löschen" : "Etappe löschen", systemImage: "trash")   // MARK: trips
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.negative)
                    .padding(.vertical, Theme.Spacing.xs)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.xs)
    }

    private func favoriteButtonTitle(_ info: TripListDetailInfo) -> String {
        info.isFavorite ? "Ist Favorit" : "Als Favorit"
    }

    private var actions: TripListActions { TripListActions(app: app, context: context) }

    // The toasts of these actions play their haptic (success / warning) – none here (MOTION.md §6).

    private func repeatToday() {
        repeatTurns += 1
        actions.repeatToday(trip)
    }

    private func addFavorite() {
        let wasFavorite = actions.existingFavorite(for: trip, in: favorites) != nil
        withMotion(Motion.bouncy) {
            actions.addFavorite(trip, favorites: favorites)
            if !wasFavorite { favoriteBurst += 1 }
        }
    }

    private func deleteTrip() {
        actions.delete(trip)
        // Give the warning haptic a beat before popping back to the list.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            dismiss()
        }
    }

    // MARK: Derived data

    private func makeInfo() -> TripListDetailInfo {
        let resolved = routeCache.value(for: trip, app: app)

        // Only the ticket this trip actually counts towards – a trip outside every validity has no share ("–").
        let ticket = tickets.first { $0.period.contains(trip.date) }

        return TripListDetailInfo(
            journey: journeyCache.value(for: trip, context: context),   // MARK: trips
            fromStation: resolved.fromStation,
            toStation: resolved.toStation,
            viaStations: resolved.viaStations,   // MARK: via
            estimate: resolved.estimate,
            route: resolved.route,
            ticket: ticket,
            co2Kg: app.catalog.emissions.savedKg(km: trip.totalDistanceKm, mode: trip.mode),
            isFavorite: actions.existingFavorite(for: trip, in: favorites) != nil
        )
    }
}

// MARK: - Supporting types

private struct TripListDetailInfo {
    /// The journey this trip is a leg of (nil for a trip of its own).  // MARK: trips
    var journey: TripListDetailJourney?
    var fromStation: Station?
    var toStation: Station?
    /// Resolved via stations in travel order (nil where a via has no known station).  // MARK: via
    var viaStations: [Station?]
    var estimate: FareEstimate?
    var route: TripListDetailRoute?
    var ticket: TicketEntity?
    var co2Kg: Double
    var isFavorite: Bool
}

// MARK: trips – the journey of a leg, looked up once per version of the trip
private struct TripListDetailJourney {
    var id: UUID
    var index: Int
    var modes: [TransportMode]
    var title: String
    var totalValue: Double
}

@MainActor
private final class TripListDetailJourneyCache {
    private var key: (id: UUID, updatedAt: Date)?
    private var journey: TripListDetailJourney?

    func value(for trip: TripEntity, context: ModelContext) -> TripListDetailJourney? {
        if let key, key.id == trip.id, key.updatedAt == trip.updatedAt { return journey }
        key = (trip.id, trip.updatedAt)
        journey = nil
        guard let id = trip.journeyID else { return nil }
        let jid: UUID? = id
        let descriptor = FetchDescriptor<TripEntity>(predicate: #Predicate { $0.journeyID == jid && $0.deletedAt == nil })
        let legs = ((try? context.fetch(descriptor)) ?? []).sorted { ($0.legIndex, $0.createdAt) < ($1.legIndex, $1.createdAt) }
        guard legs.count > 1, let index = legs.firstIndex(where: { $0.id == trip.id }) else { return nil }
        journey = TripListDetailJourney(id: id, index: index, modes: legs.map(\.mode), title: TripListActions.journeyTitle(legs),
                                        totalValue: legs.reduce(0) { $0 + $1.totalValue })
        return journey
    }
}

private struct TripListDetailRoute {
    var from: CLLocationCoordinate2D
    var to: CLLocationCoordinate2D
    var fromName: String
    var toName: String
    var fromLabel: String
    var toLabel: String
    var straightKm: Double
    /// Via stops on the map, in travel order.  // MARK: via
    var via: [(label: String, coordinate: CLLocationCoordinate2D)] = []

    var identity: String {
        ([from] + via.map(\.coordinate) + [to]).map { "\($0.latitude),\($0.longitude)" }.joined(separator: "|")
    }
    /// Polyline through the vias.
    var path: [CLLocationCoordinate2D] { [from] + via.map(\.coordinate) + [to] }
}

/// Stations, estimate and map route of the shown trip – resolved once per version of the trip (`updatedAt`), not on every
/// body pass: a name lookup of a custom place ("Lech") searches the whole stop database.
@MainActor
private final class TripListDetailRouteCache {
    struct Resolved {
        var fromStation: Station?
        var toStation: Station?
        var viaStations: [Station?] = []   // MARK: via
        var estimate: FareEstimate?
        var route: TripListDetailRoute?
    }

    private var key: (id: UUID, updatedAt: Date)?
    private var resolved = Resolved()

    func value(for trip: TripEntity, app: AppState) -> Resolved {
        if let key, key.id == trip.id, key.updatedAt == trip.updatedAt { return resolved }
        let stations = app.stations
        let fromStation = trip.fromStationID.flatMap { stations.station(id: $0) } ?? stations.station(named: trip.fromName)
        let toStation = trip.toStationID.flatMap { stations.station(id: $0) } ?? stations.station(named: trip.toName)
        var result = Resolved(fromStation: fromStation, toStation: toStation)
        // MARK: via – resolved like the endpoints; the estimate and the map follow the via route.
        result.viaStations = trip.via.map { via in via.stationID.flatMap { stations.station(id: $0) } ?? stations.station(named: via.name) }
        let vias = result.viaStations.compactMap { $0 }
        if let fromStation, let toStation, fromStation.id != toStation.id {
            result.estimate = Self.estimate(for: trip, from: fromStation, via: vias, to: toStation, app: app)
            result.route = TripListDetailRoute(
                from: CLLocationCoordinate2D(latitude: fromStation.lat, longitude: fromStation.lon),
                to: CLLocationCoordinate2D(latitude: toStation.lat, longitude: toStation.lon),
                fromName: trip.fromName,
                toName: trip.toName,
                fromLabel: TripRow.short(trip.fromName),
                toLabel: TripRow.short(trip.toName),
                straightKm: fromStation.location.distanceKm(to: toStation.location)
            )
            result.route?.via = vias.map { (TripRow.short($0.name), CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) }
        }
        key = (trip.id, trip.updatedAt)
        resolved = result
        return result
    }

    /// Re-runs the estimator to explain the price (and to compare with own prices). The Vorteilscard choice is not saved
    /// per trip: when only the other discount explains the saved price, that estimate is the explanation.
    private static func estimate(for trip: TripEntity, from: Station, via: [Station], to: Station, app: AppState) -> FareEstimate {
        let estimator = app.estimator
        let preferred = app.settings.defaultDiscount
        let estimate = estimator.estimate(from: from, via: via, to: to, mode: trip.mode, travelClass: trip.travelClass,   // MARK: via
                                          discount: preferred, date: trip.date)
        guard !trip.isFareManual, abs(estimate.fareEUR - trip.fareEUR) >= 0.05 else { return estimate }
        let other: FareDiscount = preferred == .none ? .vorteilscard : .none
        let alternative = estimator.estimate(from: from, via: via, to: to, mode: trip.mode, travelClass: trip.travelClass,
                                             discount: other, date: trip.date)
        return abs(alternative.fareEUR - trip.fareEUR) < 0.05 ? alternative : estimate
    }
}

/// One stop of the route hero: ring/dot on a dotted rail that lines up with the station name at any text size.
private struct TripListDetailStop: View {
    let caption: String
    let name: String
    let subtitle: String?
    let isOrigin: Bool
    let color: Color
    /// MARK: stops – id of the stop (opens the stop detail); nil for own places.
    var stationID: String? = nil
    @State private var detailPlaceID: String?
    @Environment(AppState.self) private var app

    /// Distance from the top of the stop to the top of its dot (caption line + half the name line − dot radius).
    @ScaledMetric(relativeTo: .title3) private var dotTop: CGFloat = 28

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 3) {
                rail
                    .frame(height: max(0, dotTop - 3))
                    .opacity(isOrigin ? 0 : 1)
                dot
                rail
                    .frame(maxHeight: .infinity)
                    .opacity(isOrigin ? 1 : 0)
            }
            .frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(caption)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Text(name)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.bottom, isOrigin ? Theme.Spacing.m : 0)
            Spacer(minLength: 0)
            if let place = stationID.flatMap({ app.stations.richPlace(for: $0) }) {   // MARK: stops
                Button { detailPlaceID = place.id } label: {
                    Image(systemName: "info.circle").font(.system(size: 20)).foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Haltestelle ansehen")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .stopDetail(placeID: $detailPlaceID)
    }

    private var rail: some View {
        TripListVerticalLine()
            .stroke(Theme.textTertiary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 4]))
            .frame(width: 2)
    }

    @ViewBuilder
    private var dot: some View {
        if isOrigin {
            Circle()
                .strokeBorder(color, lineWidth: 2.5)
                .frame(width: 12, height: 12)
        } else {
            Circle()
                .fill(Theme.summit)
                .frame(width: 12, height: 12)
                .overlay(Circle().stroke(Theme.summit.opacity(0.25), lineWidth: 4))
        }
    }
}

private struct TripListVerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

/// Static, rounded MapKit card: both stations as markers joined by a route-gradient line.
private struct TripListDetailMap: View {
    let route: TripListDetailRoute
    let mode: TransportMode

    var body: some View {
        Map(initialPosition: .region(region), interactionModes: []) {
            MapPolyline(coordinates: route.path)   // MARK: via – through the vias
                .stroke(Theme.routeGradient, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            ForEach(Array(route.via.enumerated()), id: \.offset) { _, stop in
                Annotation(stop.label, coordinate: stop.coordinate, anchor: .center) {
                    TripListViaMapDot()
                }
            }
            Marker(route.fromLabel, systemImage: mode.symbolName, coordinate: route.from)
                .tint(Theme.modeColor(mode))
            Marker(route.toLabel, systemImage: "flag.fill", coordinate: route.to)
                .tint(Theme.summit)
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 1)
        }
        .overlay(alignment: .bottomLeading) { distanceChip }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Karte der Strecke")
        .accessibilityValue("\(route.fromName)\(route.via.isEmpty ? "" : " über " + FareEstimator.viaList(route.via.map(\.label))) nach \(route.toName), Luftlinie \(Format.km(route.straightKm))")
    }

    private var distanceChip: some View {
        Label("Luftlinie \(Format.km(route.straightKm))", systemImage: "scope")
            .labelStyle(.titleAndIcon)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: .capsule)
            .padding(Theme.Spacing.s)
    }

    /// Frames both stations with room for the marker balloons above them.
    private var region: MKCoordinateRegion {
        // MARK: via – the box holds every stop of the route.
        let lats = route.path.map(\.latitude), lons = route.path.map(\.longitude)
        let minLat = lats.min() ?? route.from.latitude, maxLat = lats.max() ?? route.to.latitude
        let minLon = lons.min() ?? route.from.longitude, maxLon = lons.max() ?? route.to.longitude
        let latDelta = max((maxLat - minLat) * 1.8, 0.03)
        let lonDelta = max((maxLon - minLon) * 1.45, 0.03)
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2 + latDelta * 0.08,
                                            longitude: (minLon + maxLon) / 2)
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta))
    }
}
