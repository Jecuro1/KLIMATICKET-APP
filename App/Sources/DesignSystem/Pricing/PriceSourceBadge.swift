import SwiftUI
import KlimaCore

/// Where a price comes from, always in plain words (docs/OEBB_LIVE.md §E5, UX §4.7): „Live-Preis · ÖBB“, „Tarif-Tabelle“,
/// „Schätzung“, „Angepasst“, „Live-Preis wird abgefragt …“, „Offline · Tarif-Tabelle“. A price the user typed is
/// „Angepasst“ and is never replaced by a live one. Without live data (NOLIVE) three are left: table, estimate, edited.
struct PriceSourceBadge: View {
    enum Source: Equatable {
        #if !NOLIVE   // docs/APP_STORE_PLAN.md, T3
        /// Live from a provider ("ÖBB", "VVT", "VOR" …).
        case live(String)
        #endif
        /// Official fare table (offline) or the tariff catalog's city ticket.
        case table
        /// Distance model.
        case estimate
        /// Entered or changed by the user.
        case edited
        #if !NOLIVE
        /// A live quote is on its way.
        case loading
        /// Offline: the table price stands in until the network is back.
        case offline
        #endif
    }

    enum Style { case tag, regular }

    var source: Source
    var style: Style = .regular

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: style == .tag ? 9 : 11, weight: .bold))
            } else {
                ProgressView().controlSize(.mini)   // a live quote is on its way
            }
            Text(title)
                .font(.system(size: style == .tag ? 10.5 : 12.5, weight: .bold, design: .rounded))
                .tracking(style == .tag ? 0.4 : 0)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, style == .tag ? 6 : 9)
        .padding(.vertical, style == .tag ? 2.5 : 4)
        .background(tint.opacity(0.14), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    var title: String {
        switch (source, style) {
        case (.table, _): "Tarif-Tabelle"
        case (.estimate, _): "Schätzung"
        case (.edited, _): "Angepasst"
        #if !NOLIVE
        case (.live, .tag): "LIVE"
        case (.live(let p), .regular): p.isEmpty ? "Live-Preis" : "Live-Preis · \(p)"
        case (.loading, .tag): "…"
        case (.loading, .regular): "Live-Preis wird abgefragt …"
        case (.offline, .tag): "OFFLINE"
        case (.offline, .regular): "Offline · Tarif-Tabelle"
        #endif
        }
    }

    private var spoken: String {
        switch source {
        case .table: "Preis aus der Tarif-Tabelle"
        case .estimate: "Geschätzter Preis"
        case .edited: "Von dir angepasster Preis"
        #if !NOLIVE
        case .live(let p): p.isEmpty ? "Live-Preis" : "Live-Preis von \(p)"
        case .loading: "Live-Preis wird abgefragt"
        case .offline: "Offline, Preis aus der Tarif-Tabelle"
        #endif
        }
    }

    private var symbol: String? {
        switch source {
        case .table: "tablecells"
        case .estimate: "ruler"
        case .edited: "pencil"
        #if !NOLIVE
        case .live: "checkmark.seal.fill"
        case .loading: nil
        case .offline: "wifi.slash"
        #endif
        }
    }

    private var tint: Color {
        switch source {
        case .table: Theme.accentText
        case .estimate: Theme.textSecondary
        case .edited: Theme.summitText
        #if !NOLIVE
        case .live: Theme.positiveText
        case .loading, .offline: Theme.textSecondary
        #endif
        }
    }
}

#if !NOLIVE
extension PriceSourceBadge.Source {
    /// The badge for a resolved quote. `offline` marks a table price shown because the network is unavailable.
    init(quote: PriceQuote, offline: Bool = false) {
        switch quote.source {
        case .liveOebb: self = .live(quote.provider ?? "ÖBB")
        case .liveVerbund: self = .live(quote.provider ?? "VAO")
        case .table, .cityTicket: self = offline ? .offline : .table
        case .distanceModel: self = .estimate
        case .manual: self = .edited
        }
    }
}
#endif
