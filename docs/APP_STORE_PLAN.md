# App Store plan (engineering)

Status 2026-12-25. Written from a read-only audit of review guidelines, privacy, signing/CI, accounts, store listing and rights.

## Owner state and decisions (authoritative, overrides anything below)

- Paid Apple Developer Program membership, **Individual**, publishing as a private person. EU DSA status: **not a trader** (done).
- Done in the portals by the owner: App IDs `com.knitelarlberg.klimabilanz` (App Groups + Sign in with Apple) and `com.knitelarlberg.klimabilanz.widgets` (App Groups); App Group `group.com.knitelarlberg.klimabilanz` registered and, according to the owner (2026-12-25), assigned to both App IDs via "Configure" – confirm it with the first provisioning profile; App Store Connect app record "KlimaBilanz" (primary language German, SKU `klimabilanz-ios`); free-apps agreement active; GitHub Pages source = GitHub Actions.
- **GitHub secret names actually used** (differ from the names further below; workflows must accept both, preferring these):
  `APPLE_TEAM_ID`, `APPSTORE_API_KEY_ID` (= ASC_KEY_ID), `APPSTORE_API_ISSUER_ID` (= ASC_ISSUER_ID), `APPSTORE_API_KEY_P8` (= ASC_KEY_P8, full PEM; tolerate a body without BEGIN/END lines by adding them).
  The existing `ios.yml` signed step reads `ASC_*` only, so it does not trigger today; still gate it (T0).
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
  `--define "$(python3 scripts/appstore_flavor.py intern)"` and with `--define "$(python3 scripts/appstore_flavor.py store)"`.
- **Check on macOS, no secrets:** put `[store-build]` (variant store) or `[store-build:intern]` in the commit message, both tags for both. By
  hand, only this one job: *Actions › App-Store-Variante prüfen*, or
  `gh api -X POST repos/Jecuro1/KLIMATICKET-APP/actions/workflows/store-check.yml/dispatches -f ref=main -f 'inputs[variant]=store'`.
  It builds Release for the device and runs `scripts/check_appstore_build.py`. A job that ends as "cancelled" without a single step found no
  free macOS runner at GitHub ("not acquired by Runner"): start it again.
- **When a track is done with its compile-outs:** delete its line in `PENDING` in `scripts/check_appstore_build.py`. Until then leftover
  texts are warnings in CI (`--allow-pending`); without that option – the upload – they are errors. New phrase for `FORBIDDEN`: more than 15
  bytes, or the name of a type. Swift keeps shorter literals inside the machine code, where no search finds them; of the phrases planned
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
  - A Linux cleanup job revokes the certificate and deletes the profiles after Apple has processed the build.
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
  - the cleanup-timing question (see T7)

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
- **asc_api.py new commands.** Reuse `client_from_env` and the existing redaction; JSON:API; stub-opener tests in scripts/test_asc_api.py.

| Command | What it does |
|---|---|
| `ensure-bundle-id --identifier --name --capability …` | `GET /v1/bundleIds?filter[identifier]=…&filter[platform]=IOS`, else `POST /v1/bundleIds`; `GET /v1/bundleIds/{id}/bundleIdCapabilities`, else `POST /v1/bundleIdCapabilities` (APP_GROUPS; APPLE_ID_AUTH with `settings:[{key:APPLE_ID_AUTH_APP_CONSENT,options:[{key:PRIMARY_APP_CONSENT}]}]`); 409 counts as ok |
| `app-id --bundle-id` | `GET /v1/apps?filter[bundleId]=…`; exit 3 if missing |
| `max-build --app` | `GET /v1/builds?filter[app]=…&limit=200&fields[builds]=version`; numeric max, 0 if none |
| `cert-count --type DISTRIBUTION` | count of active distribution certificates |
| `dist-cert-create --csr --out` | `POST /v1/certificates {certificateType: DISTRIBUTION, csrContent: <PEM>}`; writes the DER file and prints the id |
| `profile-create --bundle-id --cert --name --out` | resolves the bundleId resource; `POST /v1/profiles {name, profileType: IOS_APP_STORE}` with relationships bundleId and certificates; writes the decoded `profileContent` and prints the id |
| `delete-profile --id` / `revoke-cert --id` | `DELETE /v1/profiles/{id}` / `DELETE /v1/certificates/{id}` |
| `wait-build --app --version --build --timeout` | polls `GET /v1/builds?filter[app]&filter[version]=<build>&filter[preReleaseVersion.version]=<version>` until `processingState` is VALID, INVALID or FAILED |
| `ensure-internal-group --app --name` | `POST /v1/betaGroups {isInternalGroup:true, hasAccessToAllBuilds:true}`; tolerant |

- **Other new scripts:**
  - `scripts/appstore_export_options.py`: writes ExportOptions with method `app-store-connect`, destination, teamID, `signingStyle manual`, `signingCertificate "Apple Distribution"`, `provisioningProfiles` {bundle id: name}, `manageAppVersionAndBuildNumber false`, `uploadSymbols true`, `testFlightInternalTestingOnly`.
  - `scripts/appstore_hints.py <log>`: maps log errors to German hints. Covers: 401; 403 agreement; "No suitable application records"; application-groups; ITMS-91053; ITMS-90186/90062 (version already live → raise the version); ITMS-4238; certificate limit; "Cloud signing permission".
  - Tests for both.
- **Full workflow:**
```yaml
name: App Store

# TestFlight / App Store (manual: Actions › App Store › Run workflow) – docs/APP_STORE.md.
# Variant "intern": all features, export testFlightInternalTestingOnly (can never be submitted for review).
# Variant "store": conditions APPSTORE NOLIVE NOACCOUNTS (NOLIVE/NOACCOUNTS dropped only via repository variables
# APPSTORE_LIVE / APPSTORE_ACCOUNTS = true). Signing: a temporary Apple Distribution certificate and two App Store
# profiles created through the App Store Connect API for this run; the cleanup job deletes them after Apple processed
# the build. Secrets: APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (Team key, access Admin).
# PUBLIC repo: xcodebuild output goes to files, only hints are printed; no .ipa/.xcarchive/key ever becomes an artifact.

on:
  workflow_dispatch:
    inputs:
      variant:
        description: "store = für die App-Store-Prüfung · intern = alle Funktionen, nur interne TestFlight-Tester"
        type: choice
        options: [store, intern]
        default: intern
      version:
        description: "Version, z. B. 1.6.0 (leer = neuester Release-Tag)"
        type: string
        default: ""
      only_prepare:
        description: "Nur vorbereiten: App-IDs anlegen, App-Eintrag prüfen (kein Build)"
        type: boolean
        default: false

permissions:
  contents: read

concurrency:
  group: appstore
  cancel-in-progress: false

env:
  APP_BUNDLE_ID: com.knitelarlberg.klimabilanz
  WIDGET_BUNDLE_ID: com.knitelarlberg.klimabilanz.widgets
  APP_GROUP: group.com.knitelarlberg.klimabilanz

jobs:
  prepare:
    name: Vorbereiten
    if: github.repository == 'Jecuro1/KLIMATICKET-APP'
    runs-on: ubuntu-24.04
    timeout-minutes: 10
    outputs:
      ready: ${{ steps.asc.outputs.ready }}
      app_id: ${{ steps.asc.outputs.app_id }}
      build: ${{ steps.asc.outputs.build }}
      version: ${{ steps.ver.outputs.version }}
      conditions: ${{ steps.flavor.outputs.conditions }}
      live: ${{ steps.flavor.outputs.live }}
      accounts: ${{ steps.flavor.outputs.accounts }}
      internal_only: ${{ steps.flavor.outputs.internal_only }}
    steps:
      - uses: actions/checkout@v5
        with:
          persist-credentials: false
          fetch-depth: 0

      - name: Version
        id: ver
        env:
          INPUT_VERSION: ${{ inputs.version }}
        run: |
          set -euo pipefail
          V="${INPUT_VERSION#v}"
          if [ -z "$V" ]; then
            V=$(git tag -l 'v*' | sed 's/^v//' | grep -E '^[0-9]+(\.[0-9]+){1,2}$' | sort -V | tail -1)
          fi
          [[ "$V" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "::error::Version muss wie 1.6.0 aussehen"; exit 1; }
          echo "version=$V" >> "$GITHUB_OUTPUT"

      - name: Variante
        id: flavor
        env:
          VARIANT: ${{ inputs.variant }}
          STORE_LIVE: ${{ vars.APPSTORE_LIVE }}
          STORE_ACCOUNTS: ${{ vars.APPSTORE_ACCOUNTS }}
        run: |
          COND="APPSTORE"; LIVE=true; ACC=false; INTERNAL=false
          if [ "$VARIANT" = "intern" ]; then INTERNAL=true
          elif [ "$STORE_LIVE" != "true" ]; then COND="$COND NOLIVE"; LIVE=false; fi
          if [ "$STORE_ACCOUNTS" = "true" ]; then ACC=true; else COND="$COND NOACCOUNTS"; fi
          { echo "conditions=$COND"; echo "live=$LIVE"; echo "accounts=$ACC"; echo "internal_only=$INTERNAL"; } >> "$GITHUB_OUTPUT"
          echo "| Variante | $VARIANT · $COND · nur intern: $INTERNAL |" >> "$GITHUB_STEP_SUMMARY"

      - name: App-IDs, App-Eintrag, Build-Nummer
        id: asc
        env:
          APPLE_TEAM_ID: ${{ secrets.APPLE_TEAM_ID }}
          ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}
          ASC_ISSUER_ID: ${{ secrets.ASC_ISSUER_ID }}
          ASC_KEY_P8: ${{ secrets.ASC_KEY_P8 }}
          ASC_KEY_BASE64: ${{ secrets.ASC_KEY_BASE64 }}
          ONLY_PREPARE: ${{ inputs.only_prepare }}
        run: |
          set -euo pipefail
          for V in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID; do
            [ -n "${!V}" ] || { echo "::error title=Secret fehlt::$V – docs/APP_STORE.md, Schritt 3"; exit 1; }
          done
          [ -n "$ASC_KEY_P8$ASC_KEY_BASE64" ] || { echo "::error title=Secret fehlt::ASC_KEY_P8 – docs/APP_STORE.md, Schritt 3"; exit 1; }
          export ASC_KEY_PATH="$RUNNER_TEMP/AuthKey_${ASC_KEY_ID}.p8"; trap 'rm -f "$ASC_KEY_PATH"' EXIT
          python3 scripts/asc_api.py key --out "$ASC_KEY_PATH"
          python3 scripts/asc_api.py ensure-bundle-id --identifier "$APP_BUNDLE_ID" --name "KlimaBilanz" \
            --capability APP_GROUPS --capability APPLE_ID_AUTH >> "$GITHUB_STEP_SUMMARY"
          python3 scripts/asc_api.py ensure-bundle-id --identifier "$WIDGET_BUNDLE_ID" --name "KlimaBilanz Widgets" \
            --capability APP_GROUPS >> "$GITHUB_STEP_SUMMARY"
          if ! APP=$(python3 scripts/asc_api.py app-id --bundle-id "$APP_BUNDLE_ID"); then
            {
              echo "### Noch zu tun (einmalig)"
              echo "1. App-Gruppe **$APP_GROUP** im Entwicklerportal anlegen und beiden App-IDs zuweisen (docs/APP_STORE.md, Schritt 5)."
              echo "2. App Store Connect › Apps › + › Neue App: iOS · KlimaBilanz · Deutsch · Bundle-ID **$APP_BUNDLE_ID** · SKU \`klimabilanz-ios\`."
              echo "Danach diesen Workflow erneut starten."
            } >> "$GITHUB_STEP_SUMMARY"
            echo "ready=false" >> "$GITHUB_OUTPUT"
            [ "$ONLY_PREPARE" = "true" ] && exit 0
            echo "::error title=App fehlt in App Store Connect::Einmal anlegen (siehe Zusammenfassung), dann erneut starten"; exit 1
          fi
          N=$(python3 scripts/asc_api.py cert-count --type DISTRIBUTION)
          [ "$N" -lt 2 ] || echo "::warning title=Zertifikate::$N Distribution-Zertifikate aktiv – ein abgebrochener Lauf hat evtl. eines übrig gelassen (docs/APP_STORE.md, Fehlerhilfe)"
          python3 scripts/asc_api.py ensure-internal-group --app "$APP" --name "KlimaBilanz intern" \
            || echo "::warning::Interne TestFlight-Gruppe nicht angelegt – App Store Connect › TestFlight › Interne Tests"
          MAX=$(python3 scripts/asc_api.py max-build --app "$APP")
          BUILD=$(( MAX + 1 ))
          { echo "app_id=$APP"; echo "build=$BUILD"; echo "ready=true"; } >> "$GITHUB_OUTPUT"
          echo "| App Store Connect | bereit · nächster Build $BUILD |" >> "$GITHUB_STEP_SUMMARY"

  build:
    name: Archivieren, signieren, hochladen
    needs: prepare
    if: needs.prepare.outputs.ready == 'true' && !inputs.only_prepare
    runs-on: macos-26
    timeout-minutes: 75
    outputs:
      cert_id: ${{ steps.sign.outputs.cert_id }}
      profile_ids: ${{ steps.sign.outputs.profile_ids }}
      uploaded: ${{ steps.upload.outputs.uploaded }}
    env:
      VERSION: ${{ needs.prepare.outputs.version }}
      BUILD: ${{ needs.prepare.outputs.build }}
      COND: ${{ needs.prepare.outputs.conditions }}
      ACCOUNTS: ${{ needs.prepare.outputs.accounts }}
      INTERNAL_ONLY: ${{ needs.prepare.outputs.internal_only }}
      APPLE_TEAM_ID: ${{ secrets.APPLE_TEAM_ID }}
      ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}
      ASC_ISSUER_ID: ${{ secrets.ASC_ISSUER_ID }}
    steps:
      - uses: actions/checkout@v5
        with:
          persist-credentials: false

      - name: Select Xcode
        run: |
          CURRENT=$(xcodebuild -version | head -1 | awk '{print $2}')
          if [ "${CURRENT%%.*}" -lt 26 ]; then
            sudo xcode-select -s "$(ls -d /Applications/Xcode_26*.app | sort -V | tail -1)/Contents/Developer"
          fi
          xcodebuild -version

      - name: Install XcodeGen
        run: brew list xcodegen >/dev/null 2>&1 || brew install xcodegen

      - name: App configuration
        env:
          API_BASE_URL: ${{ needs.prepare.outputs.accounts == 'true' && vars.API_BASE_URL || '' }}
          UPDATE_MANIFEST_URL: ""
          TARIFFS_URL: ${{ vars.TARIFFS_URL || format('https://github.com/{0}/releases/latest/download/tariffs.json', github.repository) }}
          LIVE_CONFIG_URL: ${{ needs.prepare.outputs.live == 'true' && format('https://raw.githubusercontent.com/{0}/main/data/live_config.json', github.repository) || '' }}
        run: python3 scripts/write_app_config.py App/Resources/AppConfig.json

      - name: Xcode-Projekt (App-Store-Variante)
        run: |
          set -euo pipefail
          xcodegen generate
          python3 scripts/appstore_plist.py App/Supporting/Info.plist --conditions "$COND"
          grep -q "$APP_GROUP" App/Supporting/KlimaBilanz.entitlements
          grep -q "$APP_GROUP" Widgets/Supporting/KlimaBilanzWidgets.entitlements
          test -f App/Resources/PrivacyInfo.xcprivacy && test -f Widgets/Resources/PrivacyInfo.xcprivacy
          xcodebuild -resolvePackageDependencies -project KlimaBilanz.xcodeproj -scheme KlimaBilanz > /dev/null

      - name: Signatur vorbereiten (temporäres Zertifikat + App-Store-Profile)
        id: sign
        env:
          ASC_KEY_P8: ${{ secrets.ASC_KEY_P8 }}
          ASC_KEY_BASE64: ${{ secrets.ASC_KEY_BASE64 }}
          RUN_TAG: ${{ github.run_id }}-${{ github.run_attempt }}
        run: |
          set -euo pipefail
          S="$RUNNER_TEMP/sign"; mkdir -p "$S"; chmod 700 "$S"
          export ASC_KEY_PATH="$RUNNER_TEMP/AuthKey_${ASC_KEY_ID}.p8"
          python3 scripts/asc_api.py key --out "$ASC_KEY_PATH"
          echo "ASC_KEY_PATH=$ASC_KEY_PATH" >> "$GITHUB_ENV"
          /usr/bin/openssl req -new -newkey rsa:2048 -nodes -keyout "$S/key.pem" -out "$S/csr.pem" \
            -subj "/CN=KlimaBilanz CI $RUN_TAG/C=AT" 2>/dev/null
          CERT_ID=$(python3 scripts/asc_api.py dist-cert-create --csr "$S/csr.pem" --out "$S/cert.cer") \
            || { echo "::error title=Zertifikat::Apple hat kein Distribution-Zertifikat ausgestellt (Admin-Schlüssel? Limit?)"; exit 1; }
          echo "cert_id=$CERT_ID" >> "$GITHUB_OUTPUT"
          IDS=""
          for KIND in app widget; do
            if [ "$KIND" = app ]; then BID="$APP_BUNDLE_ID"; else BID="$WIDGET_BUNDLE_ID"; fi
            NAME="KlimaBilanz CI $KIND $RUN_TAG"
            PID=$(python3 scripts/asc_api.py profile-create --bundle-id "$BID" --cert "$CERT_ID" --name "$NAME" --out "$S/$KIND.mobileprovision")
            IDS="$IDS $PID"
            echo "profile_ids=${IDS# }" >> "$GITHUB_OUTPUT"
            echo "KB_$(echo "$KIND" | tr a-z A-Z)_PROFILE=$NAME" >> "$GITHUB_ENV"
            security cms -D -i "$S/$KIND.mobileprovision" > "$S/$KIND.plist"
            /usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.security.application-groups' "$S/$KIND.plist" 2>/dev/null \
              | grep -q "$APP_GROUP" || { echo "::error title=App Group fehlt::$BID hat die Gruppe $APP_GROUP nicht – Entwicklerportal, docs/APP_STORE.md Schritt 5"; exit 1; }
            U=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$S/$KIND.plist")
            for D in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
              mkdir -p "$D"; cp "$S/$KIND.mobileprovision" "$D/$U.mobileprovision"
            done
          done
          KC="$RUNNER_TEMP/kb-signing.keychain-db"; PW=$(/usr/bin/openssl rand -hex 24)
          security create-keychain -p "$PW" "$KC"
          security set-keychain-settings -lut 21600 "$KC"
          security unlock-keychain -p "$PW" "$KC"
          /usr/bin/openssl x509 -inform der -in "$S/cert.cer" -out "$S/cert.pem"
          /usr/bin/openssl pkcs12 -export -inkey "$S/key.pem" -in "$S/cert.pem" -out "$S/id.p12" -passout pass:"$PW"
          security import "$S/id.p12" -k "$KC" -P "$PW" -T /usr/bin/codesign -T /usr/bin/security > /dev/null
          curl -fsSL https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer -o "$S/wwdr.cer" \
            && security import "$S/wwdr.cer" -k "$KC" > /dev/null 2>&1 || true
          security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PW" "$KC" > /dev/null
          security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
          rm -f "$S/key.pem" "$S/id.p12" "$S/csr.pem"
          security find-identity -v -p codesigning "$KC" | grep -q "Apple Distribution" \
            || { echo "::error::Signier-Identität nicht im Schlüsselbund"; exit 1; }
          echo "KB_KEYCHAIN=$KC" >> "$GITHUB_ENV"

      - name: Archivieren
        run: |
          set -euo pipefail
          mkdir -p build
          NATIVE=$([ "$ACCOUNTS" = "true" ] && echo YES || echo NO)
          xcodebuild archive -project KlimaBilanz.xcodeproj -scheme KlimaBilanz -configuration Release \
            -destination 'generic/platform=iOS' -archivePath build/KlimaBilanz.xcarchive \
            DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
            OTHER_CODE_SIGN_FLAGS="--keychain $KB_KEYCHAIN" \
            KB_APP_PROFILE="$KB_APP_PROFILE" KB_WIDGET_PROFILE="$KB_WIDGET_PROFILE" \
            KB_FLAVOR_CONDITIONS="$COND" KB_NATIVE_APPLE_SIGNIN="$NATIVE" \
            MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
            > build/archive.log 2>&1 || { python3 scripts/appstore_hints.py build/archive.log; exit 1; }

      - name: Exportieren und prüfen
        run: |
          set -euo pipefail
          for DEST in export upload; do
            python3 scripts/appstore_export_options.py --destination "$DEST" --team "$APPLE_TEAM_ID" \
              --profile "$APP_BUNDLE_ID=$KB_APP_PROFILE" --profile "$WIDGET_BUNDLE_ID=$KB_WIDGET_PROFILE" \
              --internal-only "$INTERNAL_ONLY" --out "build/ExportOptions-$DEST.plist"
          done
          xcodebuild -exportArchive -archivePath build/KlimaBilanz.xcarchive -exportOptionsPlist build/ExportOptions-export.plist \
            -exportPath build/export > build/export.log 2>&1 || { python3 scripts/appstore_hints.py build/export.log; exit 1; }
          IPA=$(find build/export -maxdepth 1 -name '*.ipa' | head -1); test -n "$IPA"
          rm -rf build/ipa && mkdir -p build/ipa && unzip -q "$IPA" -d build/ipa
          python3 scripts/check_appstore_build.py --app build/ipa/Payload/KlimaBilanz.app --conditions "$COND" \
            --version "$VERSION" --build "$BUILD" --app-group "$APP_GROUP" --signed
          rm -rf build/ipa build/export   # a signed .ipa names the certificate holder – never an artifact

      - name: Zu App Store Connect hochladen
        id: upload
        run: |
          set -euo pipefail
          xcodebuild -exportArchive -archivePath build/KlimaBilanz.xcarchive -exportOptionsPlist build/ExportOptions-upload.plist \
            -exportPath build/upload -allowProvisioningUpdates \
            -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
            > build/upload.log 2>&1 || { python3 scripts/appstore_hints.py build/upload.log; exit 1; }
          echo "uploaded=true" >> "$GITHUB_OUTPUT"
          echo "| Upload | ✅ $VERSION ($BUILD) – nach Apples Verarbeitung in TestFlight |" >> "$GITHUB_STEP_SUMMARY"

      - name: Aufräumen auf dem Runner
        if: always()
        run: |
          [ -n "${KB_KEYCHAIN:-}" ] && security delete-keychain "$KB_KEYCHAIN" 2>/dev/null || true
          rm -rf "$RUNNER_TEMP/sign" "$RUNNER_TEMP"/AuthKey_*.p8 build/upload build/export build/ipa
          rm -f "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision \
                "$HOME/Library/MobileDevice/Provisioning Profiles"/*.mobileprovision

      - name: dSYM
        if: success()
        uses: actions/upload-artifact@v4
        with:
          name: dSYM-appstore-${{ env.VERSION }}-${{ env.BUILD }}
          path: build/KlimaBilanz.xcarchive/dSYMs
          retention-days: 90

  cleanup:
    name: Zertifikat widerrufen, Profile löschen
    needs: [prepare, build]
    if: always() && needs.build.outputs.cert_id != ''
    runs-on: ubuntu-24.04
    timeout-minutes: 80
    steps:
      - uses: actions/checkout@v5
        with:
          persist-credentials: false
      - name: Warten auf Apple, dann aufräumen
        env:
          ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}
          ASC_ISSUER_ID: ${{ secrets.ASC_ISSUER_ID }}
          ASC_KEY_P8: ${{ secrets.ASC_KEY_P8 }}
          ASC_KEY_BASE64: ${{ secrets.ASC_KEY_BASE64 }}
          APP: ${{ needs.prepare.outputs.app_id }}
          VERSION: ${{ needs.prepare.outputs.version }}
          BUILD: ${{ needs.prepare.outputs.build }}
          UPLOADED: ${{ needs.build.outputs.uploaded }}
          CERT_ID: ${{ needs.build.outputs.cert_id }}
          PROFILE_IDS: ${{ needs.build.outputs.profile_ids }}
        run: |
          set -uo pipefail
          export ASC_KEY_PATH="$RUNNER_TEMP/AuthKey_${ASC_KEY_ID}.p8"; trap 'rm -f "$ASC_KEY_PATH"' EXIT
          python3 scripts/asc_api.py key --out "$ASC_KEY_PATH"
          if [ "$UPLOADED" = "true" ]; then
            python3 scripts/asc_api.py wait-build --app "$APP" --version "$VERSION" --build "$BUILD" --timeout 3600 \
              >> "$GITHUB_STEP_SUMMARY" || echo "::warning::Verarbeitung nicht bestätigt – Zertifikat wird trotzdem widerrufen"
          fi
          for P in $PROFILE_IDS; do python3 scripts/asc_api.py delete-profile --id "$P" || echo "::warning::Profil $P nicht gelöscht"; done
          python3 scripts/asc_api.py revoke-cert --id "$CERT_ID" \
            || { echo "::error title=Zertifikat::$CERT_ID nicht widerrufen – docs/APP_STORE.md, Fehlerhilfe"; exit 1; }
```
- **Verify on Linux:**
  - `python3 scripts/test_asc_api.py` (new commands with stubbed HTTP)
  - tests for appstore_export_options, appstore_hints, appstore_plist and check_appstore_build
  - `actionlint` if available
  - `check_integration.py` asserts appstore.yml has `permissions: contents: read`, never uploads `*.ipa`/`*.xcarchive`, and has the repo guard
- **Verify on CI before secrets:** the unsigned store-flavor build (T1).
- **Only verifiable once the owner has added secrets:**
  - every ASC call
  - whether `csrContent` in PEM form is accepted
  - whether App Store profiles carry the App Group after the owner's portal step
  - whether a manual-signed archive works with `CODE_SIGN_STYLE=Manual` given on the command line (SPM targets should ignore it)
  - upload through `-exportArchive destination=upload` with key flags (fallback: `xcrun altool --upload-app` with the key in `~/.appstoreconnect/private_keys`)
  - whether `testFlightInternalTestingOnly` is honoured
  - the distribution-certificate limit
  - whether revoking the temporary certificate after processing leaves the TestFlight build installable and submittable (assumption: yes, because Apple re-signs; test it once on the first run)
  - whether Apple sends a revocation e-mail each run
- **Dependencies:** T0 (secrets), T1 (flags/profile vars), T5 (an upload without manifests fails with ITMS-91053).
- **First internal TestFlight run needs:** T0, T1, T5, T7, plus T2 so the copy never points to GitHub/AltStore.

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
- If App Store Connect refuses API-created distribution certificates for this key or team, fall back to cloud signing (`scripts/signed_build.sh`-style automatic export with an Admin key). That needs a development archive and therefore a registered device.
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
