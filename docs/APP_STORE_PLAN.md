# App Store plan (engineering)

Status 2026-12-25. Written from a read-only audit of review guidelines, privacy, signing/CI, accounts, store listing and rights.

## Owner state and decisions (authoritative, overrides anything below)

- Paid Apple Developer Program membership, **Individual**, publishing as a private person. EU DSA status: **not a trader** (done).
- Done in the portals by the owner: App IDs `com.knitelarlberg.klimabilanz` (App Groups + Sign in with Apple) and `com.knitelarlberg.klimabilanz.widgets` (App Groups); App Group `group.com.knitelarlberg.klimabilanz` registered and assigned to both App IDs (confirmed on 2026-12-25 with the first two profiles); App Store Connect app record "KlimaBilanz" (primary language German, SKU `klimabilanz-ios`); an internal TestFlight group with one tester that gets every build; API key with the role Admin (confirmed: it may create distribution certificates); free-apps agreement active; GitHub Pages source = GitHub Actions.
- **GitHub secret names actually used** (differ from the names further below; workflows must accept both, preferring these):
  `APPLE_TEAM_ID`, `APPSTORE_API_KEY_ID` (= ASC_KEY_ID), `APPSTORE_API_ISSUER_ID` (= ASC_ISSUER_ID), `APPSTORE_API_KEY_P8` (= ASC_KEY_P8, full PEM; tolerate a body without BEGIN/END lines by adding them).
  The existing `ios.yml` signed step reads `ASC_*` only, so it does not trigger today; still gate it (T0).
- **Accounts and cloud: decided by the owner on 2026-12-25.** Every variant gets sign-in (Apple, Google, Microsoft, X, e-mail, passkeys and more), sync and a
  cloud backup on Supabase; signing in stays voluntary. This replaces „without accounts“ in the next line, in T4 and in the texts of T6/T8. A workflow of its own
  builds it (contract: `docs/CLOUD_SUPABASE.md` as soon as it is on main); until then both variants stay NOACCOUNTS. For every other track and review:
  keep NOLIVE and NOACCOUNTS independent (the coming store variant is `APPSTORE NOLIVE` *with* accounts), do not harden „kein Konto“ or „alles bleibt auf dem
  iPhone“ any further in texts or tests, and leave `AuthService`, `SyncService`, `SetAccountSection`, the welcome page, `backend/` and `Packages/KlimaCloud` to it.
- Store v1: **without the unofficial ÖBB/VAO live features** (NOLIVE) and **without accounts** (NOACCOUNTS), both as compile-time flags so they can be switched later. Variant `intern` (internal TestFlight only) keeps all features.
- Logos/Landeswappen off in APPSTORE builds. App name "KlimaBilanz". Free, Austria (owner may widen later).
- Public contact e-mail / name / town for Datenschutz and Impressum: **pending from the owner** – use placeholders; a store build must fail while placeholders remain.

## Done, and how the other tracks use it (overrides the plan text below)

**T0 – the secrets switch nothing on in ios.yml.** The signed step runs only for a release *and* with the repository variable
`SIGNED_SIDELOAD=true`; it never uploads to TestFlight. `scripts/check_integration.py` fails if a step in `ios.yml` reads a signing
secret without that gate.

**T1 – the flavors.**
- **Names:** `APPSTORE`, `NOLIVE`, `NOACCOUNTS` (`scripts/appstore_flavor.py`, the only list). Variant → conditions:
  `python3 scripts/appstore_flavor.py store|intern [--live "$VAR"] [--accounts "$VAR"]`.
- **In Swift:** `#if APPSTORE`, `#if !NOLIVE` … in `App/`, `Shared/`, `Widgets/`. **Not in `Packages/`**: Xcode compiles the packages without
  the conditions, so it would never be true there. `check_integration.py` reports that, and every misspelt condition (`#if NOLIFE` is
  silently false – the code would stay in the store build).
- **Check on Linux** (three runs, each sees code the others skip): `tools/typecheck/run.sh` with no define, with
  `--define "$(python3 scripts/appstore_flavor.py intern)"` and with `--define "$(python3 scripts/appstore_flavor.py store)"`. After a change to
  a demo scene also with `DEBUG` in front of the conditions of `store`: that is the build the store pictures come from.
- **Check on macOS, no secrets:** put `[store-build]` (variant store) or `[store-build:intern]` in the commit message, both tags for both. By
  hand, only this one job: *Actions › App-Store-Variante prüfen*, or
  `gh api -X POST repos/Jecuro1/KLIMATICKET-APP/actions/workflows/store-check.yml/dispatches -f ref=main -f 'inputs[variant]=store'`.
  It builds Release for the device and runs `scripts/check_appstore_build.py`. With `-f 'inputs[screens]=onboarding,settings,settingsEnd'` it
  also takes pictures of the variant itself, from a Debug build with the same conditions (artifact `variant-screens-<variant>`); the pictures
  of ios.yml always show the sideload build. A job that ends as "cancelled" without a single step found no free macOS runner at GitHub ("not
  acquired by Runner"): start it again.
- **All compile-outs are done,** so `PENDING` in `scripts/check_appstore_build.py` is empty and a leftover text is an error in every check. A track
  that starts a new one enters itself there: until it is finished, its leftovers are warnings in CI (`--allow-pending`). New phrase for
  `FORBIDDEN`: more than 15 bytes, or the name of a type. Swift keeps shorter literals inside the machine code, where no search finds them; of the phrases planned
  below, `itms-beta`, `sidestore.io`, `ALTAppGroups` and `oebbIPH` were not in the 1.5.0 binary at all.
- **For T7:** pass every line of `appstore_flavor.py <variant> --build-settings` to `xcodebuild archive` (see `store-check.yml`), run
  `appstore_plist.py App/Supporting/Info.plist --conditions "$COND" --entitlements App/Supporting/KlimaBilanz.entitlements` after
  `xcodegen generate`, and `check_appstore_build.py … --signed --app-group … --build-log build/archive.log` before the upload.
  The settings contain **`TARGETED_DEVICE_FAMILY=1`**: `project.yml` says "1" for the project, but XcodeGen's preset for iOS targets sets
  "1,2", so the app built today is an iPad app too (`UIDeviceFamily` [1, 2] in the 1.5.0 `.ipa`). With portrait only, App Store Connect
  is expected to refuse that (iPad multitasking wants all four orientations), and it would ask for iPad screenshots. The sideload build
  is unchanged.

**T5 – privacy manifests.** `scripts/privacy_manifest.py` holds Apple's categories and reason codes (checked against Apple's pages on
2026-12-25) and says what the app declares and why.
- App: `UserDefaults` CA92.1 + 1C8F.1, `FileTimestamp` C617.1. Widgets: `UserDefaults` CA92.1 + 1C8F.1. Both: no tracking, no data collected.
- Two corrections to the plan, from Apple's TN3181: with `NSPrivacyTracking` = false the key `NSPrivacyTrackingDomains` is left out, and a
  category the app does not use is not declared. `SystemBootTime` had one user, the speed meter of „Manuell aktualisieren“, which now
  uses `CACurrentMediaTime()` (same clock, not on Apple's list). So the manifest is right for every variant.
- `freeDiskMB` is gone from the diagnostics file; a backup reads the app's own settings by domain (`BackupSettingsPolicy.own`) and the
  App Group's `theme.v1` by name instead of `dictionaryRepresentation()`, which also returns what the system wrote.
- **For every track:** a new use of an API on Apple's list (file dates, uptime, free disk space, active keyboards, UserDefaults) needs a reason
  in the manifest of each bundle that links it. `check_integration.py` compares the source with the manifests in both directions, and
  `check_appstore_build.py` compares the imports of the finished binaries.
- **Before a version with accounts or live data is submitted**, `NSPrivacyCollectedDataTypes` needs entries (list in
  `scripts/privacy_manifest.py`), and the App Privacy answers in App Store Connect have to match. `check_appstore_build.py` warns.

**T2 – what `APPSTORE` takes out.** Whole files or whole types behind `#if !APPSTORE`; the rest of the app asks `App/Sources/Core/AppFlavor.swift`
instead of carrying conditions of its own (`app.isShowingUpdate`, `app.updateManifest` …).
- **No updater at all**, not the App Store lookup the plan below describes: `UpdateService`, `UpdateSheet`, `ManualUpdate*`, `SetUpdatesSection`,
  the capsule and the dot on the Übersicht, `klimabilanz://update`. iOS and TestFlight install new versions by themselves; and in the
  variant `intern` the lookup would have found the store version and sent the tester there – to a build without the live features. The
  version stands at the end of Einstellungen; „Automatisch prüfen“ now only means the tariffs and moved to Preisberechnung.
- **Install links:** the `itms-services` scheme sits in `App/Sources/Services/DirectInstallLink.swift`, KlimaCore only escapes the address.
- **Logos and Wappen:** `LogoPackStore` is `NoLogos` there (every lookup answers „none“, no configuration, no download), no switch, no
  row in Funktionen. The pictures are out too: they moved into `App/Resources/Wappen.xcassets`, and `appstore_flavor.py --build-settings`
  passes `EXCLUDED_SOURCE_FILE_NAMES=Wappen.xcassets` (with `NOLIVE` also what T3 names). Xcode honours it for a catalog: `Assets.car` of both variants has no Wappen, the one
  of the sideload build names 27 (`check_appstore_build.py` looks).
- **App Group:** only the registered group; no search in a provisioning profile or for renamed groups.
- **CI modes:** `#if DEBUG || !APPSTORE` – a Release build of a variant has no `-KBScreenshot`, `-KBPerf`, `-KBTheme`, no `ScreenshotRouter` and no
  frame monitor. A Debug build of a variant keeps them for its screenshots (T8).
- „Cloud-Sync einrichten“ (your own server) is out; texts name no other store and no setup guide on GitHub.

**T4 – what `NOACCOUNTS` takes out.** `AuthService`, `SyncService` (its class; the row mappings stay, backups use them), `AuthButtonStack`, the
provider logos, `SetAccountSection` with „Abmelden“, the account switch in `RootView`, pull to refresh on the Übersicht (it only synced).
`AppState` has no `auth` and no `sync` there – ask `app.hasCloud`, `app.isSignedIn`, `app.syncsToAccount`.
- **Welcome page:** „Los geht’s“ is the primary button, „Mit der Nutzung akzeptierst du …“. Below it „Sicherung laden“ next to „Demo
  ansehen“: without an account a backup is the way to a new iPhone – and from the sideloaded app to TestFlight –, and it has to come
  before the setup, or the new ticket stands next to the restored one. The preview is the one of Daten & Sicherung.
- **Einstellungen** starts with the ticket holder (`SetHolderSection`) instead of a profile.
- **All builds, the sign-in bug:** Google and Microsoft are offered only when the build has a server. A build without one – every sideload build
  so far – now shows „Los geht’s“ instead of two buttons that led into an error.
- **The hub** (Funktionen, Datenschutz-Überblick) follows `AppFlavor.features` (`FeatureBuild` in KlimaCore, docs/FUNCTIONS_HUB.md §15).

**T2 and T4, checked on macOS on 2026-12-25** (store-check.yml, both variants): 0 errors, none of the 17 texts of `APPSTORE` and none of the 10
of `NOACCOUNTS` is left in the finished app, and the pictures of `intern` show no empty section and no dead row.

**T3 – what `NOLIVE` takes out.** Whole files (planner, radar, disruptions, live follow, Anschluss-Wächter, Aussteige-Wecker, the live services),
conditions inside the others. No build with `NOLIVE` contains a `LiveDataService`, so nothing in it can ask the ÖBB or the VAO, with or without a
switch. The rest of the app asks `AppFlavor.hasTimetable` and `AppFlavor.features`.
- **Gone:** the tab „Fahrplan“ (four tabs stay), Abfahrten, Zug-Radar, Züge suchen, Störungen, Live verfolgen, Live-Mitteilungen, Anschluss-Wächter,
  Aussteige-Wecker, live prices, Offline-Modus, Einstellungen › Live-Daten; the widgets Nächste Verbindung, Abfahrten and Störungen; the
  controls Zug-Radar, Verbindung suchen and Live verfolgen; the Live Activities of the two; every App Intent that led there. `klimabilanz://plan`,
  `board` and `radar` just open the app. The files only these features read (the sounds of the Wecker, `coverage_rules.json`) are left out like the
  Wappen: `LIVE_RESOURCES` in `appstore_flavor.py`, and `check_appstore_build.py` looks for them.
- **Stays, and works without a network:** seven widgets, two controls, two Live Activities („Unterwegs“, „Aufzeichnung läuft“), six App Shortcuts, 12
  of the 20 rows of Funktionen, every card and preset of the Übersicht. Where a feature had a live half, the other half got its own words:
  - *Pendel-Modus:* the next ride from the plan the user entered, with countdown and „Erfassen“; no trains, no „Verbindung suchen“.
  - *Meine Routen, Alarme:* list, editor and reminders; no search. *Kalender-Vorschläge:* „Ich fahre hin“ instead of „Verbindung suchen“.
  - *Fahrten erkennen:* without the look into the timetable, and the log does not say that none fitted. *KI:* without the planner question.
  - *Automatik:* without the trigger „Verspätung“. A stored rule of that kind (another build, a backup) is parked: in no list, and written
    back unchanged, so it is there again in a build that has the trigger.
  - A price that another build looked up counts as one saved at the time: „… beim Erfassen gespeichert“.
- **Demo scenes do need conditions** (T2 had assumed the opposite): the Debug build of `store` compiles them, so a scene with a live type stands
  behind `#if !NOLIVE`, and the scenes of what stays show their offline half.
- **Texts of the package** cannot follow a condition. KlimaCore takes a parameter (`FeatureBuild`, `DetectionRejection.text(usesTimetable:)`), and
  what nobody asks for stays in the binary unread. The same goes for its ÖBB client; the check prints whether the addresses are still there.
- **All builds: `hafasFallback` is gone.** It was a safety net: when the ÖBB timetable refused the app's own profile, the app asked again for six
  hours with the name and key of the ÖBB's iPhone app – another app's identity, which App Review Guideline 5.2.2 rules out and nobody had
  permitted. The normal access is the same as before. Without the net a refusal ends live data at once, until a new `data/live_config.json`
  with a higher `version` is on main. Installed versions up to 1.5.0 read that file too and lose the second identity with it.
- **`NOLIVE` does not need `NOACCOUNTS`.** `APPSTORE NOLIVE`, the store variant with accounts, compiles in Release and Debug, and none of the texts
  that only the accounts bring speaks of live data. New code of the accounts that names a live type belongs behind `#if !NOLIVE`.

**T3, checked on macOS on 2026-12-25** (store-check.yml, variant `store`): 0 errors, none of the 22 texts of `NOLIVE` is left in the finished app, and
no sound of the Wecker: Xcode honours a pattern in `EXCLUDED_SOURCE_FILE_NAMES`. The same check finds all 22 in the sideload app of the same commit.
The addresses `fahrplan.oebb.at`, `shop.oebbtickets.at` and `anachb.vor.at` are still in the binary, in the part of KlimaCore nobody calls (§5).
The sideload build is green, with the same 16 compiler warnings as before.

**T7 – TestFlight works.** `.github/workflows/appstore.yml`. Two builds on 2026-12-25, both with the internal testers two to three minutes after
the upload: 1.5.0 (1003), and 1.5.0 (1007) with T2 and T4 in it. A run takes twenty minutes, plus the wait for a free Mac.
- **Start:** *Actions › App Store › Run workflow*, or
  `gh api -X POST repos/Jecuro1/KLIMATICKET-APP/actions/workflows/appstore.yml/dispatches -f ref=main -f 'inputs[variant]=intern'`.
  It builds main as it is at that moment. Do that after a compile-out has landed, so the testers see it.
- **Look without building** (15 seconds, Linux): `-f 'inputs[only_prepare]=true'` prints the state of the last builds and how far the testers
  are (invited, installed), never who they are. With `inputs[probe]=true` it also makes a certificate and both profiles and takes them back:
  the only way to see whether the key may sign and whether an App ID has lost its App Group. Apple sends an e-mail for the revoked certificate.
- **Version** = newest release tag, or the input. **Build** = above everything App Store Connect has seen, refused uploads included, and at
  least 1000 + run number: a range of its own, the sideload builds count from 100. Start the whole run again, not only a failed part.
- **No Mac for 15 minutes** ("not acquired by Runner"): start again, or with `inputs[runner]=macos-26-intel` (same Xcode 26.6, slower).
  `ios.yml` and `store-check.yml` have the same input when started by hand.
- **The certificate of an uploaded build is not revoked** – the plan below had assumed that this is harmless. Apple:
  "Builds already uploaded to App Store Connect but not yet submitted for App Review may be marked as Invalid Binary if they were signed with
  a revoked certificate" (https://developer.apple.com/support/certificates/); an Apple engineer adds that TestFlight then no longer installs
  them (https://developer.apple.com/forums/thread/18446). So a run that uploads nothing takes back its certificate and profiles, by their ids;
  an uploaded build keeps both. Apple allows three such certificates: when it refuses a fourth, the one of the build that is needed least goes
  (never uploaded, refused or expired, then the oldest), never that of the newest build, of the newest one for the store or of a version on
  its way through App Review, and never one that did not come from here. Ours are known by the names of their profiles, `KlimaBilanz CI
  <build>.<attempt> app|widget`. The private keys are gone with the runners.
- **New rule for every track: no text of an App Intent** (title, description, parameter, phrase, enum case, widget configuration) **may name a
  product of Apple** – iPhone, Siri, Apple, Mac … Several other projects report that App Store Connect takes the upload and then refuses the
  build (ITMS-90626 "App Intent description … cannot contain 'iphone'", e.g. https://github.com/zaitsew/baika/pull/8); „Frag KlimaBilanz“ had
  such a text and was changed before the first upload. `check_integration.py` finds it in the source, `check_appstore_build.py` in the
  finished app.
- **Confirmed by these runs:** the certificate request as PEM; `CODE_SIGN_STYLE=Manual` on the command line together with the packages; the
  upload by `xcodebuild -exportArchive`; `testFlightInternalTestingOnly` (App Store Connect says INTERNAL_ONLY); no question about export
  compliance; Apple hands a processed build to the group about half a minute later; and `check_appstore_build.py` against a real archive, log
  and signature (0 errors).
- **Apple's notice for both (90725): from April 2027 uploads need the iOS 27 SDK**, so Xcode 27 (GitHub's image `xcode-27`).
- **Public logs:** `scripts/appstore_env.sh` trims and masks the secrets, `appstore_signing.py` masks the name of the account holder and the
  team before anything is said, xcodebuild writes into files, and `appstore_hints.py` prints scrubbed lines with German advice.
  `check_integration.py` watches over it, and over the scripts not calling anything that submits, releases or invites.
- **Not seen yet:** the second way to upload (altool, only after a login or connection error), a certificate making room, `macos-26-intel`,
  the variant `store`.

**T6 – copy, legal pages and their links.**
- **Pages:** `site/` has Datenschutzerklärung, Nutzungsbedingungen, Impressum, Support and a start page, without script, cookie or anything from
  elsewhere. Name, town and e-mail are the placeholders `{{NAME}}`, `{{ORT}}`, `{{EMAIL}}`; `scripts/build_site.py` fills them from the secrets
  **`KONTAKT_NAME`, `KONTAKT_ORT`, `KONTAKT_EMAIL`**, which only the owner adds. `.github/workflows/pages.yml` („Webseite“) checks the pages on
  every change; its job „Veröffentlichen“ runs only when nothing is missing. Seen on 2026-12-25 without the secrets: „Prüfen“ green,
  „Veröffentlichen“ skipped, the address answers 404.
- **Two privacy pages.** `datenschutz/` describes the variant `store` (no account, no live data), `datenschutz/testversion/` adds what the other
  variants do. `App/Sources/Core/LegalLinks.swift` picks one by the conditions. So a store version that gets live data or accounts back
  links the page of the test version at once: rewrite `datenschutz/` first.
- **In the app:** Einstellungen has „Hilfe & Support“ and „Rechtliches“, the welcome page links both texts, „Feedback senden“ has a recipient.
  All of it hangs on `siteURL` and `supportEmail` in AppConfig.json. Only `appstore.yml` fills them (`store-check.yml` just the address); a
  sideload build has neither and shows no link. The repository variable `SITE_URL` replaces the address, for a domain of one's own.
- **Gates:** `appstore.yml` runs `build_site.py --live` before it needs a Mac: without complete pages the variant `store` stops, `intern` gets no
  links. `check_appstore_build.py` (`contact_problems`) refuses a store build without address or recipient. Neither prints the recipient.
- **Short texts in `Copy`** (privacy, terms, disclaimer) are one version per variant and work offline. `scripts/test_site.py` compares periods and
  recipients in the app, on the pages and in the code. Change them together.
- **„Beta“ is gone in every build,** and `check_integration.py` refuses it in a text of the app (App Review Guideline 2.2).
- **One change in every build that nobody sees:** the tariff file is fetched without cookies. github.com sets some that last a year, the shared
  session would have kept them, and the privacy page says that there are none.

**T8 – texts and pictures of the store page.**
- `docs/store/de-DE/*.txt` are the source. `scripts/store_metadata.py` checks Apple's limits and the words that must not stand there;
  `--guide` writes the texts into the copy boxes of docs/APP_STORE.md. `scripts/test_store_metadata.py` compares the claims with the app:
  number of stops, the tickets, every label the review notes quote, every name the guide sends the owner to.
- **Corrections to the plan below,** from Apple's help on 2026-12-25: the review notes may have 4000 *bytes*, not characters, like the 100 of the
  keywords; a keyword needs more than two characters. The copy there is replaced by the files.
- **Pictures:** App Store Connect wants 1206 × 2622 (or 1179 × 2556) and takes 1320 × 2868 for the large phones; an app for iPhone only needs
  nothing for iPad. `scripts/store_screenshots.sh` takes both sizes of the variant `store`, as JPEG, with a check of the size:
  `gh api -X POST repos/Jecuro1/KLIMATICKET-APP/actions/workflows/store-check.yml/dispatches -f ref=main -f 'inputs[variant]=store' -f 'inputs[screens]=store'`
  (without a free ARM Mac also `-f 'inputs[runner]=macos-26-intel'`) → artifact `app-store-bilder`. Somebody has to look at every picture.
- **With T3 on main** all of it was compared with the variant `store` again (texts, pages, paths in the review notes, scenes of the pictures);
  nothing had to change. The tests now look at what this variant compiles, not at the whole source: `check_integration.variant_source(src, conditions)`.

**What T6 and T8 wrote that ends with the accounts** (owner decision at the top; no test insists on any of it):
- **Pages:** `site/index.html` („Alles bleibt auf deinem iPhone, ohne Konto.“); in `site/datenschutz/` „Kurz gesagt“, §§ 2, 4 („nur für zwei Dinge“), 6 and 7 („kann
  ich weder ansehen noch löschen“), and the new recipients. `LegalLinks` shows this page only with NOLIVE *and* NOACCOUNTS, every other variant gets
  `datenschutz/testversion/`: first the page, then the condition.
- **In the app:** `Copy.privacyData` has a text with accounts, but it names Cloudflare.
- **Store page:** the first paragraph and „DEINE DATEN“ of the description, the promotional text, „NO LOGIN“ and „NETWORK“ of the review notes. App Review then
  wants a way in (Guideline 2.1): a demo account, or the sentence that everything but the sync works without one.
- **docs/APP_STORE.md:** the note under „Wo du gerade stehst“, 6b (the answer „keine Daten“ would be false), 6e point 3 („Anmeldung erforderlich“).
- **docs/OEBB_ANFRAGE.md:** „Ich betreibe keinen Server, der Daten der ÖBB … speichert“, as soon as a trip in the cloud carries a price or a delay from there.
- **Pictures:** take them again when the Übersicht shows the state of the cloud.

**T10 – docs.** `docs/APP_STORE.md` is the owner's way from the contact details to the release, one tap per line; what a helper needs stands at its
end. `docs/OEBB_ANFRAGE.md` is a draft request to ÖBB; it says that the test version uses the interfaces without permission, and nobody but the
owner sends it. SETUP.md §4 no longer claims that signing creates the App IDs and the App Group. DIREKT_INSTALLIEREN.md no longer sends anybody to
Settings › Pages: that switch now belongs to the store pages, and `docs/install/` stays offline.

# PART B: Implementation plan (trunk, small commits on main)

## 0. Cross-check results: corrections to the six audits

These are verified by me unless marked as an assumption.

- **Exit alarm, BGTask and the "offline flavor" (missed by every audit).**
  - docs/EXIT_ALARM.md §1–2: an alarm belongs to a *followed trip* and dies when live data is off.
  - So a store build without the unofficial live sources also loses the Aussteige-Wecker, Live verfolgen and the `follow-refresh` BGTask.
  - `fetch` in `UIBackgroundModes` (project.yml:73-75) and `BGTaskSchedulerPermittedIdentifiers` (project.yml:80-81) would then be unused, which invites a 2.5.4 question.
  - If the identifier is removed from Info.plist, `BGTaskScheduler.shared.register` (App/Sources/Services/Live/FollowBackgroundRefresh.swift:17) must be compiled out too. iOS crashes when it registers an identifier that is not listed.
  - The location purpose strings (project.yml:56-58) describe ÖBB requests and the exit alarm, so the NOLIVE build needs accurate replacements (5.1.1).
- **Remote kill switch as a review strategy (audit 5, option c): rejected.** Guideline 2.5.19 (fetched today): "Don't include any hidden, dormant, or undocumented features … grounds for removal … and termination of your developer account." Live code must be compiled out of the store binary.
- **App name „KlimaBilanz: Ticket & Zugradar“ (audit 5): incompatible with a NOLIVE store build.** It would advertise a feature the build does not have. Use „KlimaBilanz“. The description and review notes are rewritten below for the offline build; audit 5's copy only fits a future live build.
- **DiskSpace reason codes are mislabelled in audits 2 and 3.** I fetched Apple's reason-code JSON. 7D9E.1 is "disk space in an optional bug report… prominently displayed". E174.1 is "check sufficient space before writing". 85F4.1 is "display, no off-device". The decision does not change: delete `freeDiskMB` (DiagnosticsExport.swift:101-104), and no DiskSpace entry is needed.
- **UserDefaults nuance not raised by audit 2.**
  - App/Sources/Data/Backup+V3.swift:192 reads `UserDefaults.standard.dictionaryRepresentation()`. That includes global-domain values the system wrote.
  - CA92.1 says it "does not permit reading information that was written by other apps or the system".
  - Fix: `UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier!) ?? [:]`. Line 195 reads the App Group suite; use `persistentDomain(forName: AppGroup.id)` there.
- **Sign-in buttons without a backend (audit 4 F1): confirmed in code.**
  - `isProviderEnabled` returns true while `serverConfig == nil` (AuthService.swift:149-150).
  - `refreshServerConfig` returns at once without a client.
  - So AuthButtonStack.swift:41-48 shows Google and Microsoft in every build whose `apiBaseURL` is empty (AppConfig.json in the repo is empty).
  - It is a bug in all builds.
- **Signing approach: replaced audit 3's design.**
  - Audit 3 needs either a registered device (register-device.yml:5-6 takes the UDID from `https://<backend>/v1/udid`, and the backend was never deployed per audit 4) or an "unsigned archive + ad-hoc re-sign" path that nobody has verified.
  - New design: per run, create an Apple Distribution certificate and two `IOS_APP_STORE` profiles through the ASC API (no device needed), archive with manual signing, export and upload.
  - ~~A Linux cleanup job revokes the certificate and deletes the profiles after Apple has processed the build.~~ Wrong: that can make the
    build invalid, see T7 in "Done".
  - Cloud signing through `scripts/signed_build.sh` stays as the fallback.
- **Build number: simplified.** Audit 3 matched the build to update.json. In the APPSTORE flavor the app never reads update.json, so the build is simply the highest build in App Store Connect plus one.
- **Privacy manifest location: two files, not one.** Audit 3 suggested a single file in Shared/; audit 2 suggested two. I chose two:
  - `App/Resources/PrivacyInfo.xcprivacy` (App/Resources is already a source, project.yml:37)
  - `Widgets/Resources/PrivacyInfo.xcprivacy`, plus a new source entry at project.yml:124-126
- **Accounts: off in v1 (audit 4 wins over audit 1's SIWA assumption).** With accounts off, 4.8, 5.1.1(v) and token revocation leave scope for v1.
- **ios.yml trap (audit 3): confirmed.** ios.yml:341 runs `scripts/signed_build.sh` on every `workflow_dispatch` once the four secrets exist. It archives the sideload flavor and uploads it to TestFlight (signed_build.sh:71-84). It must be gated before the owner adds secrets.
- **Not re-verified by me:**
  - places.bin `validUntil 2026-12-12` (audit 6 says it decoded it; the KBPL v2 sections did not yield to a quick raw-deflate scan)
  - the Oct 16, 2026 guideline date (the fetched page did not show it)
  - which screenshot slot App Store Connect currently requires
  - the cleanup-timing question: answered, see T7 in "Done"

## 1. Flavor model

Build setting `KB_FLAVOR_CONDITIONS`. It is empty by default and fed into `SWIFT_ACTIVE_COMPILATION_CONDITIONS` of the app and widget targets only, not the packages:

| Variant (appstore.yml input) | Conditions | Export |
|---|---|---|
| `intern` | `APPSTORE` (+ `NOACCOUNTS` unless `vars.APPSTORE_ACCOUNTS=='true'`) | `testFlightInternalTestingOnly=true` (can never be submitted) |
| `store` | `APPSTORE NOLIVE NOACCOUNTS` (NOLIVE dropped only if `vars.APPSTORE_LIVE=='true'`) | normal |
| sideload (ios.yml) | none | unchanged |

`LaunchMode` stays usable in Debug simulator builds (`#if APPSTORE && !DEBUG`), so store screenshots can be captured from a Debug build that has the store conditions.

## 2. Tracks

### T0: Gate the existing signed step (must merge before the owner adds secrets)
- **Goal:** Adding the Apple secrets must change nothing in ios.yml.
- **Files and changes:**
  - `.github/workflows/ios.yml:340-341`: `if: steps.version.outputs.release == 'true' && vars.SIGNED_SIDELOAD == 'true'`.
  - `.github/workflows/ios.yml:353`: `TESTFLIGHT: 'false'`.
  - `.github/workflows/ios.yml:12-13`: update the header comment.
  - `scripts/signed_build.sh`: default `TESTFLIGHT` to false (remove the branch at lines 71-84 or leave it as dead opt-in). Update `scripts/test_signed_build.py`.
  - Add a check in `scripts/check_integration.py` that the signed step's `if:` contains `SIGNED_SIDELOAD`.
- **Verify on Linux:** `python3 scripts/test_signed_build.py`, `python3 scripts/check_integration.py`.
- **Dependencies:** none. Do this first, then tell the owner to add the secrets.

### T1: Flavor plumbing (one seam commit)
- **project.yml:**
  - base settings: `KB_FLAVOR_CONDITIONS: ""`, `KB_APP_PROFILE: ""`, `KB_WIDGET_PROFILE: ""`
  - KlimaBilanz target: `SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) $(KB_FLAVOR_CONDITIONS)"`, `PROVISIONING_PROFILE_SPECIFIER: "$(KB_APP_PROFILE)"`
  - KlimaBilanzWidgets: the same conditions, `PROVISIONING_PROFILE_SPECIFIER: "$(KB_WIDGET_PROFILE)"`
  - widget sources: add `- path: Widgets/Resources`
- **tools/typecheck/run.py:** add repeatable `--define NAME` that appends `["-D", NAME]` in `common_flags`. Document it in the README.
- **New `scripts/appstore_plist.py <Info.plist> --conditions "…"`** (plistlib, Linux-testable):
  - APPSTORE: delete `LSApplicationQueriesSchemes`.
  - NOLIVE:
    - remove `fetch` from `UIBackgroundModes` and keep `location`, which "Fahrt aufzeichnen" uses (TripRecorder)
    - delete `BGTaskSchedulerPermittedIdentifiers` and `NSAlarmKitUsageDescription`
    - replace the location strings:
      - `NSLocationWhenInUseUsageDescription`: „KlimaBilanz schlägt dir die nächstgelegene Haltestelle vor und zeichnet auf Wunsch eine Fahrt genau auf – nur solange die Aufzeichnung läuft. Dein Standort wird nur auf dem iPhone ausgewertet, nicht gespeichert und nicht gesendet.“
      - `NSLocationAlwaysAndWhenInUseUsageDescription`: „Hintergrund-Erkennung, nur wenn du sie einschaltest: Sie bemerkt grob, wann du dich an Bahnhöfen aufhältst und weit wegbewegst, und schlägt dir Fahrten vor, die du bestätigst. Die groben Standortpunkte bleiben höchstens 36 Stunden auf deinem iPhone und verlassen es nie.“
  - Tests in `scripts/test_appstore_plist.py`.
- **New `scripts/check_appstore_build.py --app <.app> --conditions … [--version --build --app-group --signed]`**:
  - Checks that `PrivacyInfo.xcprivacy` exists in the .app and in `PlugIns/KlimaBilanzWidgets.appex` and parses.
  - Checks Info.plist keys against the flavor: no `LSApplicationQueriesSchemes`; NOLIVE has no `fetch` and no BGTask ids; `CFBundleVersion`; `KBNativeAppleSignIn=NO` when NOACCOUNTS.
  - With `--signed`: `codesign -d --entitlements - --xml` must contain the App Group.
  - Byte scan of the main and widget binaries (case-sensitive):
    - APPSTORE: `altstore://`, `sidestore://`, `itms-services`, `AltStore`, `SideStore`, `sidestore.io`, `DIREKT_INSTALLIEREN`, `MANUAL_UPDATE`, `ALTAppGroups`, `Cloud-Sync einrichten`, `GitHub-Secrets`
    - NOLIVE: `nicht offiziell für andere Apps freigegeben`, `Live-Daten aktivieren?`, `oebbIPH`
    - NOACCOUNTS: `Mit Google anmelden`, `Mit Microsoft anmelden`
  - The pattern logic gets fixture tests on Linux.
- **ios.yml (every push, no secrets):** new step "App-Store-Variante prüfen (unsigniert)":
  1. Run `xcodegen generate` again, then `python3 scripts/appstore_plist.py App/Supporting/Info.plist --conditions "APPSTORE NOLIVE NOACCOUNTS"`.
  2. `xcodebuild build -scheme KlimaBilanz -configuration Release -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO KB_FLAVOR_CONDITIONS="APPSTORE NOLIVE NOACCOUNTS" -derivedDataPath build/store`.
  3. `check_appstore_build.py` without `--signed`.
  4. Restore Info.plist with `xcodegen generate` before the sideload steps, or run the whole check last.
- **Verify on Linux:** typecheck with `--define APPSTORE`, with `--define APPSTORE --define NOLIVE --define NOACCOUNTS`, and with no defines. Also `python3 scripts/test_appstore_plist.py` and `check_integration.py`.
- **Dependencies:** none. T2, T3, T4 and T7 build on it.

### T2: APPSTORE compile-outs (exact switch list)
`#if !APPSTORE` unless noted:

- **Whole files:**
  - App/Sources/Services/ManualUpdateDownloader.swift
  - App/Sources/Features/Updates/ManualUpdateView.swift, ManualUpdateCards.swift, ManualUpdateHero.swift, ManualUpdateScreenshots.swift
  - their scene hosts in App/Sources/Core/RootView.swift (`update`/`manualUpdate*` screenshot scenes)
- **App/Sources/Services/UpdateService.swift:**
  - `provisionalChannel` → `.appStore`
  - `resolveChannel` (lines 109-123) must never set `.testFlight`
  - `checkIfDue` → App Store lookup only (lines 211-258). If the lookup finds nothing (TestFlight, before release), set state idle and show nothing.
  - remove `SideloadStore`/`detectSideloadStore`/`canOpenURL` (lines 137-181), the altstore/sidestore/itms-services/itms-beta links (lines 342-444) and the sideload `installCandidates` branches (lines 446-496)
- **App/Sources/Features/Updates/UpdateSheet.swift:** lines 29, 49, 148-198, 297-310, 550-616.
- **App/Sources/Features/Settings/SetUpdatesSection.swift:** lines 42-51, 169-196, 214-237. The section shows version/build and „Im App Store öffnen“ once the lookup has found the app.
- **App/Sources/Core/Copy.swift:** lines 76-77, 79, 82-101.
- **Packages/KlimaCore/Sources/KlimaCore/Updates.swift (DirectInstall):** move the `itms-services://` literal into the app target (App/Sources/Services/DirectInstallLink.swift, `#if !APPSTORE`). KlimaCore keeps a scheme-agnostic builder; DirectInstallTests pass the scheme. Do **not** split or obfuscate the literal: 2.5.19 forbids obfuscation.
- **Shared/AppGroup.swift:5-9, 61-90:** ALTAppGroups / embedded.mobileprovision discovery. The store build uses `KBAppGroup` only.
- **App/Sources/Features/Settings/SetAccountSection.swift:** lines 82-90 (the „Cloud-Sync einrichten“ row) and 606-720 (`SetCloudSetupPage`).
- **App/Sources/DesignSystem/Logos/LogoPackStore.swift:**
  - `#if APPSTORE`: `userEnabled` defaults to false (line 67) and `isActive` is false (line 35); never download
  - hide the row at SetPreferencesSections.swift:122-127 and `.officialLogos` in Features/Functions/FeatureCenter.swift
  - LogoViews.swift:19 Wappen → StateMark
- **App/Sources/Core/AppConfig.swift:83-95 `LaunchMode`:** `#if APPSTORE && !DEBUG` returns nil/false, and the same for `PerfTour.requested`.
- **No condition, all builds:**
  - remove the Cloudflare hint from the AuthService.swift:241-243 error text
  - Copy.swift:47 „Relationspreise, CC BY 4.0“ → „ÖBB-Personenverkehr AG, Relationspreise (oebb.at), bearbeitet“ unless a CC BY source is found
- **Verify:** typecheck with `--define APPSTORE` (app and widgets); `swift test --package-path Packages/KlimaCore` (DirectInstallTests); the CI byte scan.
- **Risk:** `APPSTORE` also hits the `intern` variant, which is intended.

### T3: NOLIVE compile-outs, plus removing the impersonating fallback in every build
- **All builds (no flag):**
  - Delete `hafasFallback` with `oebbIPH`/`OWDL4fE4ixNiPBBm` from `LiveConfig.default` (Packages/KlimaCore/Sources/KlimaCore/Live/Config/LiveConfig.swift:131-134) and from data/live_config.json:19-33.
  - Make the decoder ignore `hafasFallback` coming from remote configs. Update HafasErrorTests.swift:55.
- **`#if !NOLIVE`:**
  - **RootView.swift:362:** the planner `Tab`. Keep the `AppTab.planner` case so deep links still route; send them to the overview.
  - **Consent and live settings:** `LiveConsentCard` and its 6 call sites; SetLiveDataSection.
  - **Planner features:** departures, the radar (`PlannerRootView` entry), connection detail, the commute live card, ConnectionGuard, the ExitAlarm sheet, entries and SetExitAlarmSection.
  - **Follow:** LiveFollow/RideActivity starts and `FollowBackgroundRefresh.register/schedule`. This one is mandatory, because the plist id is removed.
  - **Calendar:** the calendar-suggestion „Verbindung suchen“.
  - **Datenquellen:** the rows „Fahrplan & Echtzeit“ and „Live-Ticketpreise“ (Copy.swift:45-46).
  - **App Intents / AppShortcuts:** the ones that open the planner, departures, radar or follow (App/Sources/Core/Shortcuts.swift).
  - **Widgets:** Control widgets or deep links into those features (`grep -rn "planner\|radar\|depart\|follow" Widgets/Sources Shared`).
- **AppState:** do not construct or poll `LiveDataService` (`refreshConfigIfDue` at AppState.swift:210). `TripDetectionService.liveProvider` returns nil; the timetable lookup already degrades to `.unavailable`, TripDetectionService.swift:333.
- **appstore.yml:** writes `LIVE_CONFIG_URL=""`.
- **Verify:** typecheck with `--define APPSTORE --define NOLIVE --define NOACCOUNTS` for both targets; `swift test` in KlimaCore; the CI byte scan.
- **Risk:**
  - Many entry points (47 files reference `app.live`/`LiveDataService`). Work feature by feature in small commits.
  - KlimaCore's HAFAS client stays linked but unreachable. That is acceptable. Optional later: split `KlimaCore/Live` into its own product so NOLIVE does not link it.

### T4: Accounts (NOACCOUNTS) and the sign-in bug fix
- **All builds:** AuthButtonStack.swift:41-48 shows Google/Microsoft only when `app.auth.isCloudAvailable && isProviderEnabled(…)`.
- **`#if NOACCOUNTS`:**
  - `AppConfig.cloudClient` returns nil and `supportsNativeAppleSignIn` is false.
  - AuthButtonStack renders nothing.
  - OnboardingWelcomeStep.swift:162-188 shows a primary „Los geht's“ (`continueWithoutAccount()` + continue). Line 246 becomes „Mit der Nutzung akzeptierst du …“.
  - SetAccountSection: hide the connect rows. SetSignOutSection (around lines 517-529): hide „Abmelden“ for local profiles, or rename it „Profil zurücksetzen“.
- **CI:** appstore.yml writes `API_BASE_URL=""` and never passes the Cloudflare secrets when accounts are off.
- **Verify:** typecheck with the defines; the byte scan.
- **Later (v1.1, accounts on):**
  - audit 4's F4/F7 backend work: revocation flag, native revoke test, credential-state handling
  - Apple-only sign-in
  - the privacy label from audit 2

### T5: Privacy manifests and required-reason fixes (blocker for any upload)
- **App/Resources/PrivacyInfo.xcprivacy** and **Widgets/Resources/PrivacyInfo.xcprivacy**: done, see "Done, and how the other tracks use
  it". They differ from what was planned here: no `NSPrivacyTrackingDomains`, no `SystemBootTime`.
- **Code fixes:**
  - delete DiagnosticsExport.swift:101-104 (`freeDiskMB`)
  - Backup+V3.swift:192/195 → `persistentDomain(forName:)`
- **Docs:** update docs/TRIP_DETECTION.md:186 and docs/EXIT_ALARM.md:96.
- **check_integration.py:**
  - both manifests exist and parse
  - `NSPrivacyTracking` is false
  - reasons are in the allowed set
  - grep App/, Shared/, Widgets/ and Packages/*/Sources for `systemUptime|mach_absolute_time|contentModificationDateKey|creationDateKey|modificationDate|systemFreeSize|volumeAvailableCapacity|activeInputModes|dictionaryRepresentation`, and fail if a category appears that is not declared or `dictionaryRepresentation` comes back
- **Verify on Linux:** `python3 scripts/check_integration.py`; typecheck.
- **Verify on CI:** the unsigned store build plus `check_appstore_build.py` shows both files in the bundle. This also confirms that XcodeGen copies `.xcprivacy` as a resource, which is an assumption until then.

### T6: Copy, legal and support
- **Remove „Beta“:**
  - project.yml:58
  - TripDetectSettingsView.swift:107, 268, 269
  - TripDetectExplainView.swift:41 (→ „Die Trefferquote hängt von deinem Alltag ab; das Erkennungs-Protokoll in den Einstellungen zeigt, was erkannt wurde.“) and :72 (Kicker → „Optional“)
  - SetPreferencesSections.swift:29
  - Copy.swift:38
- **Copy.privacy (Copy.swift:35-43):** one version per flavor.
  - Remove „auf die nur du Zugriff hast“ and the bare „keine Weitergabe an Dritte“.
  - NOLIVE/NOACCOUNTS text: data stays on the iPhone; public data files come from GitHub (fare tables); no tracking.
- **Pages:**
  - Create `site/datenschutz/index.html`, `site/impressum/index.html` and `site/support/index.html`. They are static, have no external resources and use the style of docs/install/index.html.
  - Add `.github/workflows/pages.yml` (actions/upload-pages-artifact plus deploy-pages; `permissions: pages: write, id-token: write`). It deploys only `site/`, so the AltStore install page is never on the support domain (2.3.10 metadata).
  - URLs: `https://jecuro1.github.io/KLIMATICKET-APP/datenschutz/`, `/impressum/`, `/support/`.
- **Datenschutzerklärung outline** (audit 2 §5, trimmed for v1):
  - controller (name, town, e-mail)
  - no account, no tracking, no SDKs
  - data stays on the device (trips, backups, location rules incl. the 36 h detection buffer, diagnostics only via the share sheet)
  - downloads from GitHub (IP visible to GitHub)
  - GDPR rights; complaint to the Datenschutzbehörde (Barichgasse 40-42, 1030 Wien)
  - sections for accounts and live data added only when those ship
- **In the app:**
  - SetAboutSection: set `feedbackRecipient` (line 53) to the owner's support address
  - add rows „Datenschutzerklärung“, „Impressum“ and „Support“ (Link)
  - the onboarding legal sheet (OnboardingWelcomeStep.swift:742-757) opens the policy URL
  - „Nutzungsbedingungen“ points to short terms: free, prices and calculations „ohne Gewähr“, no exclusion of liability for personal injury or gross negligence
- **Disclaimer (Copy.swift:31-33):** add „keine offizielle App“ and name Republik Österreich, One Mobility GmbH / One Mobility Ticketing GmbH, ÖBB and the Verkehrsverbünde.
- **Blocked on owner input** (step 9): name, town, e-mail. Use placeholders until then; CI fails a store build that still has a placeholder or an empty `feedbackRecipient`.

### T7: CI. New `scripts/asc_api.py` commands and `.github/workflows/appstore.yml`
Done, see "Done, and how the other tracks use it". It differs from what was planned here: no `ensure-bundle-id` and no
`ensure-internal-group` (the owner did both by hand), certificate and profiles in `scripts/appstore_signing.py`, and the certificate of an
uploaded build stays. The first sketch of the workflow is in the history of this file (commit f42751b).

### T8: Store metadata and screenshots
- **Files:** `docs/store/de-DE/{name,subtitle,promotional_text,keywords,description,review_notes}.txt` plus `scripts/test_store_metadata.py`:
  - limits: name and subtitle ≤30, promo ≤170, description and review notes ≤4000, keywords ≤100 UTF-8 bytes
  - banned words: ÖBB/OEBB, Scotty, KlimaTicket in keywords; AltStore, SideStore, GitHub, .ipa, Beta everywhere
  - the NOLIVE copy must not contain Fahrplan, Radar, Echtzeit, Wecker or „Live verfolgen“
- **Final copy for the v1 store build (NOLIVE + NOACCOUNTS).** I counted these with Python.
  - **Name:** `KlimaBilanz` (11)
  - **Subtitle:** `Lohnt sich dein Öffi-Ticket?` (28)
  - **Promotional text** (144): `Fahrten erfassen, Break-even sehen, Ersparnis und CO₂ im Blick: KlimaBilanz rechnet auf deinem iPhone – ohne Konto, ohne Werbung, ohne Tracking.`
  - **Keywords** (95 bytes): `jahresticket,öffi,pendler,fahrtenbuch,bahn,zug,bus,bim,ubahn,co2,ersparnis,rechner,österreich`
  - **Description** (2,450 characters). Every feature claim must be checked against the NOLIVE screenshots before upload.
```
Hat sich dein Öffi-Jahresticket schon rentiert? KlimaBilanz bewertet jede deiner Fahrten mit dem regulären Einzelpreis und zeigt dir auf einen Blick, wie weit dein KlimaTicket schon „amortisiert“ ist – mit Prognose, wann du den Break-even erreichst. Alles wird auf deinem iPhone gerechnet, ohne Konto, ohne Werbung und ohne Tracking.

DEINE BILANZ
• Übersicht: Amortisation in Prozent, Break-even-Prognose, Kilometer und gespartes CO₂ – Karten, Kennzahlen und Ziele nach deinem Geschmack
• Fahrten in Sekunden erfassen: rund 40.000 Haltestellen in ganz Österreich, offline durchsuchbar, mit Lieblingsfahrten, Hin & Retour, Zwischenhalten und Reisen mit Etappen
• Normalpreise aus den mitgelieferten ÖBB-Relationspreisen, in Städten aus den Verbund-Tarifen, sonst geschätzt nach Bahnkilometern – ein Preis, den du selbst einträgst, wird nie überschrieben
• Für das KlimaTicket Ö (Klassik, Jugend, Senior, Spezial, Familie) und die regionalen KlimaTickets der Bundesländer
• Statistik: Ersparnis-Verlauf, Monatsbilanz, Verkehrsmittel, Top-Strecken, Öffis im Vergleich zum Auto, CO₂-Bilanz und Jahresbericht als PDF
• Zeitbilanz, „Was wäre wenn?“ und „Dein Jahr“ als Rückblick zum Teilen
• Ticket-Karte mit Gültigkeit und Erinnerung vor dem Ablauf (sie ist kein Fahrschein)

IM ALLTAG
• Widgets für Home- und Sperrbildschirm, StandBy und Kontrollzentrum – mit Schnellerfassung
• Siri und Kurzbefehle: „Wie viele Fahrten diesen Monat in KlimaBilanz?“
• Fahrt aufzeichnen: Starte die Aufzeichnung beim Einsteigen, KlimaBilanz schlägt dir danach die Fahrt mit Haltestellen vor
• Auf Wunsch: Fahrten-Vorschläge aus deinem Standort im Hintergrund – aus, bis du es einschaltest, und nie ohne dein Okay gespeichert
• Akzentfarben und alternative App-Symbole

DEINE DATEN
• Alle Fahrten bleiben auf deinem iPhone. Kein Konto nötig, kein Tracking, keine Werbung.
• Dein Standort wird nur auf dem iPhone ausgewertet und nie an uns gesendet.
• Export und tägliche Sicherung in der Dateien-App – so nimmst du deine Daten auf ein neues iPhone mit.

HINWEIS
KlimaBilanz ist ein unabhängiges Projekt und keine offizielle App. Es besteht keine Verbindung zur Republik Österreich, zur One Mobility GmbH, zur ÖBB oder zu den Verkehrsverbünden. „KlimaTicket“ und „ÖBB“ sind Marken der jeweiligen Inhaber. Alle Preise und Berechnungen ohne Gewähr – maßgeblich sind die offiziellen Tarife.

Datenquellen und Lizenzen findest du in der App unter Einstellungen › Datenquellen.
```
- **Review notes** (English, 2,307 characters). Placeholder `<SUPPORT-EMAIL>`. The UI paths „Los geht's“ (from T4) and „Demo-Daten entfernen“ must be checked in the build.
```
KlimaBilanz is an independent app for holders of the Austrian "KlimaTicket", a yearly public transport pass. It shows how far the pass has paid off by valuing each logged trip at the regular single fare. It is not affiliated with ÖBB, One Mobility GmbH or any transport association. The UI is German only; button labels are quoted below.

NO LOGIN
There is no account and no sign-in. On the welcome screen tap "Los geht's", or "Demo ansehen" > "Beispieljahr laden" to load a realistic sample year (remove it later in Einstellungen > Daten > "Demo-Daten entfernen"). Einstellungen (Settings) opens from the round button at the top right of the "Übersicht" tab.

WHAT TO TRY
1. "Übersicht": how far the pass has paid off and the break-even forecast.
2. "+" > add a trip, e.g. "Wien Hbf" to "Salzburg Hbf". The regular fare comes from fare tables bundled with the app; it works offline.
3. "Statistik": savings, months, CO2, yearly PDF report.
4. "Ticket": the card only shows validity and a reminder; it is not a travel document (no barcode).
5. Widgets, Control Center control and Siri: "Wie viele Fahrten diesen Monat in KlimaBilanz?"

NETWORK
The app downloads only public data files (updated fare tables). Trips stay on the device. No ads, no tracking, no analytics, no third-party SDKs.

LOCATION
- When In Use: suggests the nearest stop when adding a trip (computed on the device), and "Fahrt aufzeichnen" (Einstellungen > "Fahrten erkennen" > "Fahrt aufzeichnen"): the user starts a recording when boarding; the background mode "location" keeps it running while the screen is locked (blue status indicator) until the user stops it. Afterwards the app suggests the trip with its stops. Coordinates are kept in memory only.
- Always (optional, off by default): "Hintergrund-Erkennung" in Einstellungen > "Fahrten erkennen" uses visits and significant location changes to suggest trips the user confirms. It asks for "Always" only when switched on, after an explanation screen. Coarse points stay on the device for at most 36 hours and are never sent.
- Outside Austria the recording finds no stations; the demo year shows the results.

OTHER
Free, no in-app purchases. Data sources and licences: Einstellungen > "Datenquellen". Privacy policy and contact: Einstellungen > "Über". Contact: <SUPPORT-EMAIL>
```
- **Screenshots:** a store mode in scripts/capture_screenshots.sh (audit 5's list).
  - `STORE=1`; German simulator locale through `simctl spawn … defaults write -g AppleLanguages -array de-AT` plus `AppleLocale de_AT`; light only
  - `--batteryState discharged --batteryLevel 100`
  - JPEG via `sips` (removes alpha); a pixel-size check
  - `KB_SIM_NAME` override in scripts/pick_simulator.py for the 6.9" set
  - Debug simulator build with `KB_FLAVOR_CONDITIONS="APPSTORE NOLIVE NOACCOUNTS"`
  - scenes: `dashboard addTrip stats tripDetail trips widgetsGallery siriAnswer`; check names against RootView
  - never `onboarding`, `ticket`, `update*`, logos or Wappen
  - output: artifact `store-screenshots-<build>` with `iphone-6.3/` (1206×2622) and `iphone-6.9/` (1320×2868)
- **Optional:** `asc_api.py metadata push` / `screenshots push`, so the owner does not paste. Verify the display-type enums first.
- **App Store Connect fields:**
  - category Reisen (primary), Dienstprogramme or none (secondary)
  - age rating: all None/No → 4+
  - App Privacy: "Data Not Collected"
  - copyright: `2026 <Verkäufername>`
  - price free; territory Austria; Mac and Vision Pro off
  - release manually
- **Verify:** `python3 scripts/test_store_metadata.py`. The screenshots only on the CI macOS job.

### T9: Data refresh (legal and quality, not a review blocker)
- Rebuild places.bin with ÖBB and Wiener Linien GTFS 2027 (CC BY 4.0) through scripts/build_places_all.sh.
- Replace the unlicensed ÖV-Güteklassen stop source with the MVO dataset (`--mvo`) once the owner has registered (step 11).
- Update the attribution in Copy+Places.swift and docs/DATA_SOURCES.md §5.
- Check the relation-price table valid from 13.12.2026 (docs/TARIFF_FRESHNESS.md).
- **Verify:** `scripts/check_places_v2.py`; `swift test` (KlimaCore Places).
- **Dependencies:** MVO registration (owner), only for the stop part.

### T10: Docs
- New docs/APP_STORE.md (German, du-Form, phone-only): the owner steps from Part A, the variant table, the error help mapped to the appstore_hints patterns, and how to clean up a leftover certificate.
- Update docs/SETUP.md §4: remove the unverified claim at lines 421-423 that signing creates the App Group.
- Update docs/DIREKT_INSTALLIEREN.md: TESTFLIGHT/SIGNED_SIDELOAD.
- Add an ÖBB request draft as docs/OEBB_ANFRAGE.md (audit 6 §1.4 text: booking only via the ÖBB Ticketshop, requests only from the device, throttled).

## 3. Dependencies and order
- T0 → owner adds secrets.
- T1 → T2, T3, T4 in parallel (different files). T3 touches RootView; T2 touches RootView only in its screenshot hosts, so coordinate.
- T5 and T6 are independent of everything else. T6 needs the owner's data (step 9) for its final values.
- T7 needs T1 and T5.
- **First `intern` TestFlight:** T0 + T1 + T2 + T5 + T7, plus owner steps 1–6.
- **First `store` submission:** all of T2–T8, owner steps 8–10 and 12, plus a store-variant run.
- T9 should land before submission.

## 4. Verification summary
- **Linux, every commit:**
  - `tools/typecheck/run.sh` with no defines, with `--define APPSTORE`, and with `--define APPSTORE --define NOLIVE --define NOACCOUNTS`
  - `swift test --package-path Packages/KlimaCore`
  - `python3 scripts/check_integration.py`
  - every `scripts/test_*.py`
- **CI without secrets:** the ios.yml unsigned store-flavor build plus `check_appstore_build.py` (manifests in both bundles, plist keys, forbidden strings); store screenshots.
- **Only with the owner's secrets and portal steps:** everything in the T7 list, then installing the TestFlight build on a real iPhone.

## 5. Residual risks
- Without ÖBB/VAO permission the store v1 has no planner, radar, live follow, exit alarm or live prices. That is a product decision for the owner.
- Every upload leaves an Apple Distribution certificate in the account, and from the fourth on each run revokes the oldest one, with an e-mail from Apple. Signing with Apple's cloud-managed certificate (`signingStyle` automatic, the same Admin key) would need none. Untested here: it signs only at the export, so the unsigned archive must carry the entitlements in an ad-hoc signature, or the App Group is lost.
- With NOLIVE, KlimaCore's unused HAFAS code is still linked. It is unreachable, but a stricter reviewer could ask about it. The optional package split removes it.
- If the GitHub repo goes private, ODbL share-alike needs a public data download (audit 6).

**Files referenced:**
- /home/user/KLIMATICKET-APP/project.yml
- /home/user/KLIMATICKET-APP/.github/workflows/ios.yml
- /home/user/KLIMATICKET-APP/scripts/signed_build.sh
- /home/user/KLIMATICKET-APP/scripts/asc_api.py
- /home/user/KLIMATICKET-APP/scripts/write_app_config.py
- /home/user/KLIMATICKET-APP/tools/typecheck/run.py
- /home/user/KLIMATICKET-APP/App/Sources/Services/AuthService.swift
- /home/user/KLIMATICKET-APP/App/Sources/Features/Account/AuthButtonStack.swift
- /home/user/KLIMATICKET-APP/App/Sources/Services/UpdateService.swift
- /home/user/KLIMATICKET-APP/Packages/KlimaCore/Sources/KlimaCore/Live/Config/LiveConfig.swift
- /home/user/KLIMATICKET-APP/data/live_config.json
- /home/user/KLIMATICKET-APP/App/Sources/Services/Live/FollowBackgroundRefresh.swift
- /home/user/KLIMATICKET-APP/App/Sources/Data/Backup+V3.swift
- /home/user/KLIMATICKET-APP/App/Sources/Services/Diagnostics/DiagnosticsExport.swift
- /home/user/KLIMATICKET-APP/docs/EXIT_ALARM.md

The draft store texts are also in /tmp/claude-0/s/626481081688/scratchpad/store/.
