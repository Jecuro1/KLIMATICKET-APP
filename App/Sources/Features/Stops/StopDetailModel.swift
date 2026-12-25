import Foundation
import KlimaCore
import Observation
import SwiftUI

#if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
/// What the departures section shows (ENRICH_SPEC §4.4, docs/COMMUTE.md §12). MARK: commute – the next departures come from
/// one HAFAS station board (`LiveStopDepartureProvider`) as the Fahrplan's board rows.
enum DeparturesState: Equatable {
    /// No live data (consent, switch, kill switch, offline) – or not asked yet.
    case unavailable(LiveDataService.Unavailable?)
    case loading
    case live(StopBoardSnapshot)
    case empty
    case failed
    /// The ÖBB timetable does not know this stop (the station match found no candidate): asked once, not every minute.
    case unknownStop
}

/// Feature flags of the stop detail.
enum StopFeatureFlags {
    /// The „Nächste Abfahrten“ section. Off: `StopDeparturesSection` renders nothing.
    static let showsDepartures = true   // MARK: commute – reviewed in the stopDetailDepartures screenshots
}
#endif

/// State of one stop detail: loads `StopDetails` from the place index (built in the background at launch).
@MainActor
@Observable
final class StopDetailModel {
    enum Phase { case loading, loaded, missing }

    let placeID: String
    private(set) var phase: Phase = .loading
    private(set) var details: StopDetails?
    private(set) var index: PlaceIndex?
    #if !NOLIVE
    var departures: DeparturesState = .unavailable(nil)
    /// MARK: commute – when the last board answer (or empty answer) arrived; the section asks at most once a minute.
    @ObservationIgnored private var lastDepartureFetch: Date?
    @ObservationIgnored private var isLoadingDepartures = false
    /// MARK: commute – the stop has no ÖBB board (see `DeparturesState.unknownStop`): this detail stops asking.
    @ObservationIgnored private var stopIsUnknown = false
    #endif

    init(placeID: String) {
        self.placeID = placeID
        if let index = PlaceIndexLoader.shared.current { apply(index) }
    }

    func load() async {
        guard details == nil else { return }
        guard let index = try? await PlaceIndexLoader.shared.load() else {
            phase = .missing
            return
        }
        apply(index)
    }

    private func apply(_ index: PlaceIndex) {
        self.index = index
        details = index.details(for: placeID)
        phase = details == nil ? .missing : .loaded
    }

    #if !NOLIVE
    // MARK: commute – departures

    /// One board request for the stop, unless the last answer is younger than a minute or one is running. Without live data
    /// nothing is requested; the state says why.
    func loadDepartures(live: LiveDataService) async {
        guard StopFeatureFlags.showsDepartures, let place = details?.place else { return }
        if let reason = live.timetableUnavailable, !live.isDemo {
            departures = .unavailable(reason)
            return
        }
        guard !stopIsUnknown, StopBoardDepartures.mayRefresh(lastFetch: lastDepartureFetch, now: Date()), !isLoadingDepartures else { return }
        isLoadingDepartures = true
        defer { isLoadingDepartures = false }
        switch departures {
        case .live, .empty: break
        default: departures = .loading
        }
        do {
            let snapshot = try await LiveStopDepartureProvider(live: live).departures(for: place.station)
            lastDepartureFetch = snapshot.fetchedAt
            withMotion(Motion.smooth) { departures = snapshot.rows.isEmpty ? .empty : .live(snapshot) }
        } catch is CancellationError {
            if departures == .loading { departures = .unavailable(nil) }
        } catch let error as CommuteLiveError where error == .consentRequired {
            departures = .unavailable(live.timetableUnavailable)
        } catch StopDepartureError.unknownStop {
            // A stop the ÖBB search cannot match stays unmatched: asking every minute would only repeat the station search.
            stopIsUnknown = true
            withMotion(Motion.smooth) { departures = .unknownStop }
        } catch {
            // Older rows stay (their age line says how old); without rows the section says it failed.
            if case .live = departures { return }
            withMotion(Motion.smooth) { departures = .failed }
        }
    }
    #endif

    /// Ids a stored trip may use for this stop (the place id and the ids of the previous station list).
    var tripStationIDs: Set<String> {
        guard let place = details?.place else { return [placeID] }
        return Set([place.id, place.stationID, placeID] + place.legacyStationIDs)
    }
}
