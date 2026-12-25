import SwiftUI
import KlimaCore

// The parts of the first card in Einstellungen: with accounts the profile card (`SetAccountSection`), without them the card of the
// ticket holder (`SetHolderSection`).

/// Background of the profile card row: the same calm `Theme.surface` as every other group (one surface language
/// per screen), lit only by a faint glacier glow behind the avatar so the card still reads as the screen's hero.
struct SetProfileCardBackground: View {
    var body: some View {
        ZStack {
            Theme.surface
            RadialGradient(colors: [Theme.glacier.opacity(0.11), Theme.glacier.opacity(0)],
                           center: UnitPoint(x: 0.1, y: 0.18), startRadius: 0, endRadius: 210)
        }
    }
}

/// Initials on the brand gradient (glacier → dusk → alpenglow), like the dashboard avatar.
struct SetAvatar: View {
    var initials: String?
    var size: CGFloat
    /// Shown without initials.
    var placeholder = "person.fill"

    var body: some View {
        // Signing in: the gradient blooms in behind the placeholder and the initials pop in (`.pop`); signing out
        // reverses it. Cross-fades under Reduce Motion.
        ZStack {
            Circle().fill(Theme.surfaceSecondary)
            if initials != nil {
                Circle()
                    .fill(LinearGradient(colors: [Theme.glacier, Theme.dusk, Theme.alpenglow],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .environment(\.colorScheme, .light)
                    .motionTransition(.opacity.combined(with: .scale(scale: 0.4)))
            }
            Circle()
                .fill(RadialGradient(colors: [Color.white.opacity(0.38), Color.white.opacity(0)],
                                     center: .topLeading, startRadius: 0, endRadius: size))
            if let initials {
                Text(initials)
                    .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .motionTransition(.pop)
            } else {
                Image(systemName: placeholder)
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .motionTransition(.pop)
            }
        }
        .frame(width: size, height: size)
        .overlay { Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1) }
        .shadow(color: Theme.dusk.opacity(initials == nil ? 0 : 0.32), radius: 10, y: 5)
        .accessibilityHidden(true)
    }
}

/// "KLIMATICKET Ö KLASSIK · NOCH 143 TAGE" + "73 % amortisiert · 87 Fahrten · 612 kg CO₂ gespart".
struct SetProfileStats: View {
    var snapshot: AnalyticsSnapshot

    private var summary: SavingsSummary { snapshot.summary }

    private var caption: String {
        let remaining = summary.daysRemaining > 0 ? "noch \(Format.days(summary.daysRemaining))" : "abgelaufen"
        return "\(snapshot.ticket.name) · \(remaining)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Kicker(text: caption)
                .lineLimit(2)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Spacing.s) { items }
                VStack(alignment: .leading, spacing: Theme.Spacing.s) { items }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The card's hero figure (amortisiert) counts in once when Settings opens; the others roll on every change
    /// (a trip logged from a widget while Settings is open, a restored backup).
    @ViewBuilder
    private var items: some View {
        stat("amortisiert", Theme.accentText) {
            // The final figure reserves the width: the row never re-lays out (or flips to the stacked layout) while
            // the count runs.
            Text(Format.percent(summary.amortizedFraction))
                .hidden()
                .overlay(alignment: .leading) {
                    CountUpText(value: summary.amortizedFraction, delay: 0.15) { Format.percent($0) }
                }
        }
        stat("Fahrten", Theme.textPrimary) {
            Text(Format.number(Double(summary.tripCount)))
                .numericValue(Double(summary.tripCount))
        }
        stat("CO₂ gespart", Theme.positiveText) {
            Text(Format.kg(summary.co2SavedKg))
                .numericValue(summary.co2SavedKg)
        }
    }

    private func stat<Value: View>(_ label: String, _ color: Color, @ViewBuilder value: () -> Value) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value()
                .font(Theme.Typography.numberSmall)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
