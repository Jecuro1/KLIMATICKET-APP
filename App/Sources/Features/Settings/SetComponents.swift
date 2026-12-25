import SwiftUI
import UIKit
import KlimaCore

// Building blocks of the settings module (DESIGN.md §5.7): icon tiles, row labels, headers, pills,
// the pale sky backdrop for grouped lists, the app icon and small formatting helpers.

// MARK: - Icon tile & row label

/// Coloured rounded-square icon tile (iOS-Settings style, "farbige Icon-Kacheln", radius ≈ 9).
/// Colours resolve to their saturated light variants so the white glyph keeps its contrast in dark mode.
struct SetIconTile: View {
    var symbol: String
    var tint: Color
    var size: CGFloat = 30

    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let side = size * min(max(scale, 1), 1.6)
        Image(systemName: symbol)
            .font(.system(size: side * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(
                LinearGradient(colors: [tint, tint.mix(with: .black, by: 0.16)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: side * 0.3, style: .continuous))
            .environment(\.colorScheme, .light)
            .accessibilityHidden(true)
    }
}

/// Standard settings row label: icon tile + title (+ optional secondary line).
/// Built on `Label`, so list separators align with the title like in the system Settings app.
struct SetRowLabel: View {
    var title: String
    var subtitle: String? = nil
    var symbol: String
    var tint: Color
    /// The row's work is running (sync, update check, restore): its own symbol shows it (`setBusySymbol`).
    var isBusy: Bool = false
    var busyStyle: SetBusyStyle = .rotate

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
            }
        } icon: {
            SetIconTile(symbol: symbol, tint: tint)
                .symbolReplaceTransition()
                .setBusySymbol(isBusy, style: busyStyle)
        }
    }
}

/// The screen's own header: eyebrow over the rounded large title, aligned to the 20 pt text margin like Übersicht,
/// Statistik, Ticket and Widgets (cards stay at 16 pt). Used as the header of the first list section – a header
/// scrolls with the list but, unlike a row, is not clipped by the rounded inset-grouped row mask.
struct SetScreenHeader: View {
    var kicker: String
    var title: String
    /// Scroll progress of the list: the header condenses while the inline title takes over (`SetInlineTitle`).
    var condense: ScrollCondense? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Kicker(text: kicker)
                .lineLimit(1)
            Text(title)
                .font(Theme.Typography.heroTitle)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
        }
        .textCase(nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .setHeaderCondense(condense)
        .reveal(.focus)
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.screen - Theme.Spacing.cardGutter,
                                  bottom: Theme.Spacing.s, trailing: Theme.Spacing.screen - Theme.Spacing.cardGutter))
    }
}

/// Uppercase eyebrow used as section header ("KONTO", "UPDATES").
struct SetSectionHeader: View {
    var title: String

    var body: some View {
        Kicker(text: title)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Calm explanatory section footer.
struct SetFooter: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Small status capsule ("Cloud-Sync aktiv", "v4"). `tint` must be a text-safe colour.
struct SetPill: View {
    var text: String
    var symbol: String? = nil
    var tint: Color = Theme.textSecondary

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
            }
            Text(text)
                .lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(0.12), in: .capsule)
    }
}

// MARK: - Backdrop

/// Pale alpine sky for grouped lists and sheets: calm `sheetBackground` with the ambient sky fading out
/// towards the middle ("kein Himmel-Mesh voll deckend – höchstens blass", DESIGN.md §2).
struct SetBackdrop: View {
    var skyOpacity: Double = 0.55
    /// 0…1 – where the sky has fully faded into the calm surface.
    var fadeEnd: Double = 0.5

    var body: some View {
        ZStack(alignment: .top) {
            Theme.sheetBackground
            AmbientBackground(style: .standard, glow: 0.6)
                .opacity(skyOpacity)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0),
                                           .init(color: .black.opacity(0.65), location: fadeEnd * 0.45),
                                           .init(color: .clear, location: fadeEnd)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - App icon

// MARK: icons – the icon the user picked in Einstellungen › Darstellung › App-Symbol (preview artwork from
// scripts/render_app_icons.py; follows light/dark like the home screen).
/// The current app icon (Update sheet, Über, Updates).
struct SetAppIconView: View {
    var size: CGFloat = 60

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
        Image(AppIconStore.shared.current.previewAsset)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.white.opacity(0.28), lineWidth: max(0.5, size / 120)) }
            .shadow(color: Color.black.opacity(0.16), radius: size / 10, y: size / 22)
            .accessibilityIgnoresInvertColors()  // MARK: review-icons – artwork stays true under Smart Invert
            .accessibilityHidden(true)
    }
}

// MARK: - Info page

/// Calm text page for long copy (Preisschätzung, Datenschutz, Hinweis) – pushed from settings.
struct SetInfoPage: View {
    var title: String
    var kicker: String
    var symbol: String
    var tint: Color
    var text: String
    var notesTitle: String? = nil
    var notes: [String] = []
    /// The full text on the web (`LegalLinks`), below the short one. nil = no link.
    var webTitle: String = ""
    var webURL: URL? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SurfaceCard(padding: Theme.Spacing.l, cornerRadius: Theme.Radius.formGroup) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        HStack(spacing: Theme.Spacing.s) {
                            SetIconTile(symbol: symbol, tint: tint, size: 40)
                            Kicker(text: kicker)
                        }
                        Text(text)
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                        if let webURL {
                            WebTextLink(title: webTitle, url: webURL)
                        }
                    }
                }
                .reveal()
                if !notes.isEmpty {
                    notesCard
                        .reveal(order: 1)
                }
            }
            .padding(.horizontal, Theme.Spacing.cardGutter)
            .padding(.top, Theme.Spacing.xs)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .revealScope()
        .background { SetBackdrop(skyOpacity: 0.4, fadeEnd: 0.4) }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }

    private var notesCard: some View {
        SurfaceCard(padding: Theme.Spacing.l, cornerRadius: Theme.Radius.formGroup) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if let notesTitle {
                    Kicker(text: notesTitle)
                }
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                        Circle()
                            .fill(tint)
                            .frame(width: 6, height: 6)
                            .padding(.top, 7)
                            .accessibilityHidden(true)
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

/// „Ganze Datenschutzerklärung ↗“ below a short legal text (Einstellungen, welcome page).
struct WebTextLink: View {
    var title: String
    var url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .multilineTextAlignment(.leading)
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Theme.accentText)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityHint("Öffnet die Website")
    }
}

// MARK: - Helpers

/// Formatting helpers specific to settings (relative times, ISO strings, versions, German plurals).
/// The formatters are created once – these run in `body` (sync status, update status, tariff row, update sheet).
enum SetFormat {
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Format.locale
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return formatter
    }()

    private static let isoDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Vienna")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let isoDateTimeFormatter = ISO8601DateFormatter()

    /// "gerade eben", "vor 5 Minuten", "gestern".
    static func relative(_ date: Date, now: Date = Date()) -> String {
        if abs(now.timeIntervalSince(date)) < 60 { return "gerade eben" }
        return relativeFormatter.localizedString(for: date, relativeTo: now)
    }

    /// Parses "2026-10-09" (also accepts longer ISO strings by their date part).
    static func isoDay(_ string: String) -> Date? {
        isoDayFormatter.date(from: String(string.prefix(10)))
    }

    /// Parses ISO 8601 date-times ("2026-10-09T09:41:00Z"), falling back to the date part.
    static func isoDateTime(_ string: String) -> Date? {
        isoDateTimeFormatter.date(from: string) ?? isoDay(string)
    }

    /// "1.1" for 1.1.0, otherwise "1.1.2".
    static func shortVersion(_ version: SemanticVersion) -> String {
        version.patch == 0 ? "\(version.major).\(version.minor)" : version.description
    }

    /// "1 Fahrt" / "87 Fahrten".
    static func count(_ n: Int, _ singular: String, _ plural: String) -> String {
        "\(Format.number(Double(n))) \(n == 1 ? singular : plural)"
    }

    /// "30, 7 und 1 Tag vorher".
    static func reminderOffsets(_ offsets: [Int]) -> String? {
        let sorted = Array(Set(offsets.filter { $0 > 0 })).sorted(by: >)
        guard let last = sorted.last else { return nil }
        let unit = last == 1 ? "Tag" : "Tage"
        if sorted.count == 1 { return "\(last) \(unit) vorher" }
        let head = sorted.dropLast().map(String.init).joined(separator: ", ")
        return "\(head) und \(last) \(unit) vorher"
    }
}

#if !NOACCOUNTS
/// Demo identity for CI screenshots (matches the demo ticket holder) – never used outside screenshot mode.
enum SetDemo {
    static let profile = UserProfile(id: "screenshot-demo", displayName: "Lena Hofer", email: "lena.hofer@example.com",
                                     provider: .apple, avatarURL: nil, isCloud: false)
}
#endif

