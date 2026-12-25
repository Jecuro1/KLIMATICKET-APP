# Accounts, cloud sync and cloud backup with Supabase: the contract

Binding for the four tracks **server, client, ui, release**. Where the brief and this file differ, this file wins; where this file is wrong,
fix it here in the same push as the code. Marks: **[V]** verified on the local stack on 2026-12-25 (GoTrue v2.200.0, PostgREST 16.8,
Postgres 17, Edge Runtime 1.83), **[D]** from public documentation or source code, **[A]** assumption, to be checked on the real project (§14.3).

## 0. Overview

| Question | Answer |
|---|---|
| What is saved | tickets, trips, favourites, benefits row by row (§5, §6), plus once a day the complete backup file with settings (§7) |
| Where | Postgres of one Supabase project in Frankfurt. Schema `kb` is not exposed; the app only calls the functions `public.kb_*` |
| Who decides which sign-in buttons exist | the server, `kb_config()` (§2). A new method is a console step and one line of SQL, never an app update |
| Configuration of the app | `App/Resources/CloudConfig.json`, committed, empty for now, the same for every build |
| **Empty configuration** | every build is exactly today's app: `app.account` is `NoAccountModel`, `hasCloud == false`, no button, no section, no request |
| Words | the account is a benefit and voluntary; „Ohne Konto fortfahren“ stays; nothing nags |

**Files and owners** (adds to section 4 of the brief; nobody edits another track's file except for the smallest hook)

| Track | Files |
|---|---|
| server | `supabase/**`, `.github/workflows/cloud.yml`, removal of `backend/` and `backend.yml` |
| client | `Packages/KlimaCloud/**`, `App/Sources/Services/Cloud/**` (except `DemoAccountModel`: ui may extend it), `AuthService`, `SyncService`, `SyncViaBackfill`, `SyncJourneyBackfill` (all four go), `Core/AppConfig.swift`, `Core/AppState.swift` and `AppFlavor.swift` (account lines), `Data/{Backup*,Repository,CommitEffects}.swift`, `KlimaBilanzApp.swift`, `Services/Backup/**`, `Services/Diagnostics/DiagnosticsExport.swift`, `Shared/Models.swift` |
| ui | `Features/Account/**`, `Features/Settings/{SetAccountSection,SetHolderSection,SetDataSection,SettingsView,SetComponents,SetDiagnosticsPage}.swift`, `Features/Onboarding/**`, `Features/Dashboard/{DashHeader,DashboardView}.swift` (cloud lines), `Features/DataHub/**`, `DesignSystem/BrandLogos.swift`, `Core/RootView.swift` (account lines) |
| release | `scripts/**` (incl. `write_app_config.py`), `project.yml`, `App/Supporting/**`, `appstore.yml`, `store-check.yml`, `ios.yml`, `site/**`, `docs/**` except this file and DATA_HUB.md (client), `Core/{LegalLinks,Copy}.swift`, `Data/StoreRecoveryView.swift`, feature registry, and the sentences about accounts in `AutoRulesView`, `FeaturePrivacyView`, `CalendarExplainSheet`, `CalendarSettingsPage`, `TripDetectSettingsView`, `TripDetectExplainView` |

**Order that keeps `main` compiling.** (1) server pushes the migration first. (2) ui's first push replaces every `app.auth` and `app.sync` in its
files by `app.account`. (3) Only then client deletes `AuthService`, `SyncService`, the two backfill files, `AppState.auth/sync` and the Worker client in the
package (until then it adds next to them). (4) release switches accounts on for `intern` and `store` at any time: with the empty file nothing changes.
(5) `backend/` can go at any time, but in one push with what reads it: `E2ETests.swift`, `FullFlowE2ETests.swift`, `FixtureTests.swift` (they open `backend/test/fixtures/contract-rows.json`) and
`Packages/KlimaCloud/E2E/`. They test the old client against the old Worker and nothing else; whoever of server and client comes first deletes them. The job „Cloud E2E“ of `ios.yml` is gone already, `cloud.yml` takes its place.
Until (1) is on main, load the reference SQL: `psql postgresql://postgres:postgres@127.0.0.1:54322/postgres -f <scratchpad>/exp/proto2.sql`.

**The seam on main:** `CloudProject`, `SignInMethodID`, `AccountProblem` (package, with tests), `AccountModel` and its values, `NoAccountModel`, `DemoAccountModel`,
`AccountModels.make`, `AccountHost`, `CloudScenes`, `supabase/` with the test stack and the mock provider, passkeys in the type-check stubs.

---

## 1. Every HTTP request

### 1.1 Rules for all of them

| | |
|---|---|
| Base | `projectURL` of `CloudConfig.json`; test stack `http://127.0.0.1:54321` |
| Always | `apikey: <publishableKey>`, `Content-Type: application/json`, `Accept: application/json` |
| Signed in | `Authorization: Bearer <access token>`. **Signed out no `Authorization` header at all**: the publishable key is no JWT [D] |
| Auth server | also `X-Supabase-Api-Version: 2024-01-01`; then errors are `{"code":"<error_code>","message":"…"}`, without it `{"code":403,"error_code":"…","msg":"…"}`. `x-sb-error-code` carries the code in both cases [V] |
| Session | ephemeral `URLSession`, no cookies, no cache, `waitsForConnectivity = false`; timeout 20 s, push, pull and backups 60 s |
| Never | tokens, codes, addresses or bodies in a log, a breadcrumb or the diagnosis file |

### 1.2 Auth server, `/auth/v1` (all [V])

| Purpose | Request | Answer |
|---|---|---|
| Send a code | `POST /otp` `{"email","create_user":true}` | 200 `{}` |
| Check the code | `POST /verify` `{"type":"email","email","token"}` | 200 token answer |
| Browser sign-in | open `GET /authorize?provider=<name>&redirect_to=klimabilanz://auth-callback&code_challenge=<S256>&code_challenge_method=s256` | callback `klimabilanz://auth-callback?code=<uuid>`; **no `state` comes back**, PKCE binds it |
| … finish | `POST /token?grant_type=pkce` `{"auth_code","code_verifier"}` | 200 token answer |
| ID token (Apple, Google, Microsoft) | `POST /token?grant_type=id_token` `{"provider","id_token","access_token"?,"nonce":<raw>}` | 200 token answer. The token's claim must be `sha256hex(raw)`. Send the provider's `access_token` when there is one: the server checks it against `at_hash` and will require it one day |
| Refresh | `POST /token?grant_type=refresh_token` `{"refresh_token"}` | 200 token answer with a **new** refresh token |
| Who am I | `GET /user` (bearer) | 200 user with `identities[]`. The only true list of linked methods: the one in a token answer can be old |
| Own name | `PUT /user` `{"data":{"kb_name":"…"\|null}}` | 200 user. Survives the next sign-in with the provider. The server sets no length: the app allows 60 characters |
| Add or change the address | `PUT /user` `{"email"}`, then `POST /verify` `{"type":"email_change","email":<new>,"token"}` | 200, one mail to the new address; then 200 token answer |
| Link with an ID token | the ID-token request with `"link_identity":true` and bearer | 200 token answer with a **new session**: store it, then `logout?scope=local` with the old one |
| Link in the browser | `GET /user/identities/authorize?provider&redirect_to&code_challenge&code_challenge_method=s256&skip_http_redirect=true` (bearer) | 200 `{"url"}`, open it, then as the browser sign-in |
| Unlink | `DELETE /user/identities/{identity_id}` (bearer) | 200 `{}` |
| Sign out | `POST /logout?scope=local\|others\|global` (bearer) | 204 |
| Passkeys | §8.2 | |

**Token answer** [V]: `{"access_token","token_type":"bearer","expires_in":3600,"expires_at","refresh_token","user":{"id","email" ("" without one),"email_confirmed_at","app_metadata":{"provider","providers":[]},"user_metadata":{"full_name","name","kb_name",…},"identities":[{"identity_id":<uuid>,"id":<provider's id>,"provider","email","identity_data","created_at"}],"created_at"}}`. Expiry counts from `expires_in` on arrival, never from `expires_at` (the iPhone's clock may be wrong).

### 1.3 Database functions, `/rest/v1/rpc`

`GET /rest/v1/rpc/kb_config` without sign-in. Everything else `POST` with bearer and the body `{"p":{"client":1,…}}`; formats in §4.3. The argument is always one
`jsonb` named `p`, because PostgREST answers 404 `PGRST202` for any other argument name [V]: new fields never break an old app.
`client` is a whole number in KlimaCloud (`CloudVersion.client = 1`, next to `CloudVersion.schema = 1`), raised only by a release that changes or repairs the sync.

### 1.4 Edge function

`POST /functions/v1/account-delete` with bearer and `x-region: eu-central-1` (otherwise it runs near the caller; a fixed region is not rerouted in an outage, so after a 5xx once more without it [D]), `{"apple_authorization_code":"…"?}` → 200 `{"deleted":true,"apple":"revoked|not_linked|not_configured|failed"}` (§9).

### 1.5 The providers' own servers

Only Google and Microsoft, only the two addresses in §3.2. Pictures of profiles are never loaded: the app shows initials.

### 1.6 What each error becomes

`AccountProblem` (KlimaCloud) holds the final German sentence, the button (`remedy`) and `passesByItself`. A row for one request wins over a row for „any“; anything that stands nowhere is `.unexpected(code)`.

| Where | Answer | Problem |
|---|---|---|
| any | `URLError` notConnectedToInternet, networkConnectionLost, dataNotAllowed, internationalRoamingOff | `.offline` |
| any | other `URLError`, status ≥ 500 (also a paused project), HTML instead of JSON, 401 from the gateway for the `apikey` | `.serviceDown` |
| any auth | 429 `over_request_rate_limit` | `.tooManyTries` |
| any auth | `user_banned` | `.accountBlocked` |
| `/otp`, `PUT /user {email}` | 429 `over_email_send_rate_limit` with „after N seconds“ | `.codeTooSoon(seconds: N)` |
| same | 429 without a number, 5xx `unexpected_failure`, `email_address_not_authorized` (built-in mailer) | `.mailNotSent` |
| same | 400 `validation_failed`, `email_address_invalid` | `.addressInvalid` |
| same | 422 `email_exists` | `.addressTaken` |
| `/otp` | `email_provider_disabled`, `otp_disabled`, `signup_disabled` | `.methodOff("E-Mail")` |
| `/verify` | 403 `otp_expired` (wrong, used and old look the same [V]) | `.codeWrong` |
| ID token | 400 `{"error","error_description"}` without a code (nonce, audience, bad token), 500 `unexpected_failure` (§3.4 refused it) | `.methodFailed(name)` |
| ID token | `provider_disabled` | `.methodOff(name)`, then fetch `kb_config` again |
| ID token, callback | `provider_email_needs_verification` | no error: `SignInResult.needsCode(.confirmAddress(method))`, the mail is already out. **The callback does not say to which address** [V]: `CodeRequest.email` is empty and the page asks for it; with an ID token it is the token's `email` |
| callback | `over_email_send_rate_limit` (tried again within a minute) | the same: the code of a moment ago is still good [V] |
| callback | sheet closed, or `error=access_denied` without `error_code` | no error: `.cancelled` |
| callback | `error_code=identity_already_exists` | `.linkedElsewhere(name)` |
| callback | any other `error` in query **or fragment** | `.methodFailed(name)` |
| link | 422 `identity_already_exists` „…to another user“ / otherwise | `.linkedElsewhere(name)` / `.alreadyLinked(name)` |
| unlink | 422 `single_identity_not_deletable` | `.lastMethod` |
| refresh | 400 `refresh_token_not_found`, `refresh_token_already_used`, `session_expired`, `session_not_found`, `validation_failed` | `.sessionEnded` |
| with bearer, after one refresh | 401/403 `bad_jwt`, `session_not_found`, `no_authorization`, `PGRST301`, `PGRST303`, `not_signed_in` | `.sessionEnded` |
| with bearer | 403 `user_not_found`, 410 `account_gone` | `.accountGone` |
| functions | 426 `update_required` | `.updateRequired` |
| functions | 413 `limit_storage` | `.accountFull` |
| functions | 429 `too_many_requests` | `.tooManyTries` |
| functions | 500 `57014` (8 s are over [V]) | halve the batch and repeat; below 10 rows `.serviceDown` |
| functions | 404 `PGRST202`, 406 | `.serviceDown` (the migration is missing) |
| backup | 413 `backup_too_large` / 404 `backup_not_found` / 422 `invalid_backup` | `.backupTooLarge` / `.backupGone` / `.unexpected` |
| passkey sign-in | 400 `webauthn_verification_failed` (deleted, unknown and forged look the same [V]) | `.passkeyUnknown` |
| passkey | 400 `webauthn_challenge_not_found`, `…_expired` | once again with a new challenge, then `.methodFailed("Passkey")` |
| passkey | 422 `too_many_passkeys` / system error `matchedExcludedCredential` or `webauthn_credential_exists` / `passkey_disabled` | `.passkeyLimit` / `.passkeyExists` / `.methodOff("Passkey")` |

**Only the machine-readable codes in the rows `.sessionEnded` and `.accountGone` end a session.** A 403 with HTML (hotel Wi-Fi) is `.serviceDown`.

### 1.7 Repeating

Refresh, pull, push, wipe and `kb_config` may be repeated after a lost answer. `pkce`, `id_token`, `verify` and passkey answers count once: after a lost answer the user starts again.
The sync waits 30 s, 2 min, 10 min after failures and starts anew with the next trigger; after 429 10 min.

---

## 2. Configuration

### 2.1 `App/Resources/CloudConfig.json`

`{"projectURL": "https://<ref>.supabase.co", "publishableKey": "sb_publishable_…"}`; today both are `""`. Read by `CloudProject.bundled()` (`AppConfig.cloudProject`), which accepts only an https origin
(http only for 127.0.0.1) and only a publishable key: a secret key pasted by mistake is refused, and `SeamTests` fails for the committed file.

### 2.2 `kb_config()`

```json
{"v": 1, "schema": 1, "min_client": 0,
 "notice": {"id": "2027-02-wartung", "level": "info", "title": "…", "text": "…", "url": null, "until": "2027-02-01T06:00:00Z"},
 "passkey_domain": null,
 "sign_in": [{"id": "apple", "place": "main"},
             {"id": "google", "place": "main", "client_id": "123-abc.apps.googleusercontent.com", "redirect_uri": "com.googleusercontent.apps.123-abc:/oauthredirect"},
             {"id": "microsoft", "place": "main", "client_id": "<uuid>", "redirect_uri": "msauth.com.knitelarlberg.klimabilanz://auth"},
             {"id": "x", "place": "main"}, {"id": "email", "place": "main"},
             {"id": "github", "place": "more"}, {"id": "zoom", "place": "more", "provider": "zoom", "title": "Zoom"}],
 "limits": {"rows_per_push": 250, "rows_per_pull": 500, "tickets": 500, "trips": 20000, "favorite_routes": 1000, "benefits": 5000,
            "account_bytes": 30000000, "backup_bytes": 2000000, "backups": 5},
 "logos": null}
```

| Field | Meaning |
|---|---|
| `v` | version of this JSON. Greater than the app knows: read what is known, ignore the rest |
| `schema` | which set of columns the server has (§5.6) |
| `min_client` | **instead of a minimum build**: sideload builds count from the run number + 100, store builds from 1000, so one build number cannot fit both. Smaller `client` → 426 for every function except `kb_config` |
| `notice` | `level` `info`\|`warning`; null when there is none or `until` has passed (the server checks). Closed by the user: `id` remembered |
| `passkey_domain` | passkeys appear only if it equals `KBPasskeyDomain` in the app's Info.plist |
| `sign_in` | in the order of the buttons; `place` `main` or `more`. `provider`, `title` only where they differ from the id or the app cannot know them |
| `logos` | what `/v1/config` carried for the sideload build (`LogoPackStore.apply`), null = none. Not read in `APPSTORE` builds |

### 2.3 Which button appears

A method is offered if the server lists it **and** this build can do it: `apple` needs `KBNativeAppleSignIn`; `google` and `microsoft` need `client_id` and an allowed `redirect_uri` (§3.2; otherwise the button is
left out, there is no second way); `passkey` needs the domain; an id the app does not know needs a `title` and gets the plain button and the browser way. Nothing left → `SignInOffer.nothing`.

### 2.4 When it is fetched, and what shows without a network

Raw answer in `UserDefaults` `cloud.config.v2`, time in `cloud.config.v2.date`.

| State | When | What shows |
|---|---|---|
| Signed in | launch and foreground, at most once an hour | cached values at once |
| Signed out | when a page with sign-in or Einstellungen appears, at most once a minute; at launch only without a cache or after 7 days | so an iPhone without an account hardly ever talks to the cloud (privacy) |
| Never fetched, waiting | first start | `offer = .loading`, `hasCloud = true`: the buttons' places are reserved for 3 s, then as offline |
| Never fetched, no network | first start | `offer = .offline`: „Zum Anmelden brauchst du Internet.“, „Erneut versuchen“, „Ohne Konto fortfahren“ |
| Fetch failed, cache there | any time | the cached methods |
| Server lists nothing | | `.nothing`; signed out `hasCloud = false`: today's look |

---

## 3. Signing in

### 3.1 One way per method

| Methods | Way | Secret at Supabase | Why |
|---|---|---|---|
| Apple | native sheet → ID token | none | only where the entitlement is; the browser way would need a secret that expires every 6 months, so the sideload build has no Apple button |
| Google, Microsoft | **direct**: the provider's page in the browser sheet, our own public client, PKCE → ID token | **none, nothing expires** | Microsoft secrets die after 24 months at the latest and nobody would notice; the provider's page names KlimaBilanz instead of `<ref>.supabase.co` |
| X, GitHub, Discord, Facebook, LinkedIn, Spotify, Twitch, Slack, Notion, GitLab, unknown ones | browser through the auth server | client id + secret, none expires by itself [A] | these have no ID token for apps |
| E-Mail | six digits | mail sender | only after the owner has set up SMTP |
| Passkey | WebAuthn | domain | only with a domain |

`SignInMethodID.way` and `.providerName` say it in code (`microsoft` → `azure`, `linkedin` → `linkedin_oidc`, `slack` → `slack_oidc`).

### 3.2 The direct way [V with the mock provider, D for the real ones]

`raw` = 32 random bytes base64url, `nonce = sha256hex(raw)`, `state` and PKCE verifier fresh each time.

| | Google | Microsoft |
|---|---|---|
| Open | `https://accounts.google.com/o/oauth2/v2/auth` | `https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize` |
| Query | `client_id, redirect_uri, response_type=code, scope=openid email profile, code_challenge, code_challenge_method=S256, state, nonce, prompt=select_account` | the same and `response_mode=query` |
| Exchange (form, no secret) | `POST https://oauth2.googleapis.com/token` | `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/token` |
| Body | `client_id, code, code_verifier, redirect_uri, grant_type=authorization_code` | the same and `scope` |
| Then | `id_token` + `access_token` + `raw` → §1.2 with `google` | … with `azure` |
| Redirect | `com.googleusercontent.apps.<id>:/oauthredirect` | `msauth.com.knitelarlberg.klimabilanz://auth` |

`ASWebAuthenticationSession(url:callback: .customScheme(<scheme of redirect_uri>))` catches any scheme without an entry in Info.plist [D], so a client id can come from the server without an app update. Not ephemeral (whoever is signed in at Google in Safari only taps once).
The app refuses a `redirect_uri` whose scheme is not `klimabilanz`, `com.googleusercontent.apps.*` or `msauth.com.knitelarlberg.klimabilanz`, a callback with another `state`, and builds the two endpoints only from its own constants.

Consequences for the owner: no secret to create, copy or renew; at Google one iOS client, at Microsoft one registration for **personal accounts only**. People with nothing but a work or school account at Microsoft use another button; Microsoft's page tells them so.

### 3.3 The browser way [V]

One redirect address everywhere at the providers: `https://<ref>.supabase.co/auth/v1/callback`. The Site URL of the project is `klimabilanz://auth-callback`, so no error ever strands on a web page.
Unknown or switched-off provider: the server shows JSON inside the browser sheet, so the app never opens a method that the last `kb_config` does not list.
„Allow users without an email“ is **on** for all of them: whoever gives no address gets an account without one (all functions work, an address can be added later).
Spotify never confirms an address, Discord and GitHub sometimes not → the code step (`needsCode`). Does that address already have an account, then the server makes a second one without an address, and `arrival .empty` says what to do. With the switch off this case would be a dead end: no mail, no sign-in, and the identity could never be linked again [V].
Linking such a method to an account without an address fails at the server and changes nothing (`unexpected_failure` → `.methodFailed`); with an address it works [V].

### 3.4 Closed: the Microsoft trap (nOAuth)

GoTrue accepts ID tokens of every Microsoft tenant and treats every address in them as confirmed; any tenant's admin could write your address there and would be joined to your account. Two locks:
(1) the registration is „Personal Microsoft accounts only“ and the app only opens the `consumers` authority, so no tenant user gets a token for us at all;
(2) trigger `kb_check_identity` on `auth.identities` refuses provider `azure` unless `identity_data->>'iss'` is `https://login.microsoftonline.com/9188040d-6c67-4c5b-b112-36a304b66dad/v2.0` (Microsoft's tenant for personal accounts). [V]: foreign tenant and missing issuer refused, personal account accepted, no half user stays behind, existing sessions go on.
The migration must **fail loudly** if it may not create the trigger (database image and its settings say it may [A]); then Microsoft stays off. The „before user created“ hook is no substitute: joining an existing account creates no user.

### 3.5 Closed: the password trap

With the e-mail provider on anybody can call `/signup` with your address and a password. Trigger `kb_no_password` on `auth.users` sets `encrypted_password` to null on every write. [V]: the attacker's password is worthless before and after the owner's first code, `PUT /user {password}` stores nothing, codes, sign-ups and address changes go on working.

### 3.6 The session

| | |
|---|---|
| Keychain | `auth.session.sb1` (tokens, expiry, user id, address, name, method), `AfterFirstUnlockThisDeviceOnly`; `auth.last.sb1` = method of the last sign-in for „Zuletzt verwendet“. Old items `auth.session`, `auth.session.cf1`, `auth.profile` are deleted |
| Refresh | 60 s before the end, one at a time (`SessionCoordinator`). **Every** answer with a refresh token replaces the stored session at once, before anything else happens |
| Lost answer | repeat with the same token: the direct predecessor is accepted at any time and gives the same successor [V]; older ones end with `refresh_token_already_used` |
| Launch before the first unlock | the Keychain cannot be read: `isLoaded = false`, retry on `protectedDataDidBecomeAvailable`, never „signed out“ |
| Reinstall | iOS keeps the Keychain: the app is signed in again at the first start and fetches everything |
| New iPhone from a backup | data and settings are there, the Keychain item is not: owner known, no session, not signed out by hand → `interruption = .sessionEnded` |
| Name | `kb_name`, else `full_name`, `name`, the part before „@“, „Dein Konto“. Apple tells the name once, at the first sign-in: send it as `kb_name` right away |
| Apple | at launch and foreground `getCredentialState(forUserID:)`; `.revoked` → sign out here (`.sessionEnded`), data stays |

---

## 4. Database

### 4.1 Ground rules

Schema `kb`, never exposed; RLS on every table; every function `security invoker`, `set search_path = ''`, `set timezone = 'UTC'` where dates leave; **no** `security definer`, no `FORCE ROW LEVEL SECURITY` (it would break the cascades).
A verified reference with everything below is `<scratchpad>/exp/proto2.sql` (test: `e21.py`); the server track turns it into `supabase/migrations/20261225180000_kb.sql` with tests. Migrations only add; one that ran on the real project is never edited.

| Table | Key | Columns |
|---|---|---|
| `kb.settings` | one row | `min_client int 0, sync_epoch int 1, notice jsonb, passkey_domain text, limits jsonb, logos jsonb` |
| `kb.sign_in_methods` | `id text` | `position int, place text main\|more, enabled bool false, provider text, title text, client_id text, redirect_uri text`; all fifteen methods seeded, **all off** |
| `kb.accounts` | `user_id` → `auth.users` on delete cascade | `rev bigint, bytes bigint, push_window timestamptz, push_count int, created_at` |
| `kb.tickets`, `kb.trips`, `kb.favorite_routes`, `kb.benefits` | `(user_id, id)`, unique `(user_id, rev)`, `user_id` cascades | `rev bigint, created_at, updated_at, deleted_at timestamptz` + content |
| `kb.backups` | `(user_id, id)`, cascades | `created_at (server), kind auto\|manual, device_id ≤64, device_name ≤100, app_version ≤40, counts jsonb ≤500 bytes, has_settings bool, encoding 'deflate-raw', sha256, data bytea` (storage external: it is compressed already) |

### 4.2 Content columns

Types `text` with the length in characters, `n` = float8 within ±1e9, `t` = timestamptz 1900 to 9999, `i` = int, `b` = bool; `?` may be null. All others must be there in a living row (`<table>_complete`). Every limit is a check named `<table>_<column>`: the name is the `field` of a rejection.

| Table | Columns |
|---|---|
| tickets | product_id 100, name 200, variant 50, family 50, states 200, price n, start_date t, end_date t, holder_name 200, ticket_number 100, theme 50, reminders 200, is_monthly_payment b, auto_renews b, employer_contribution n, add_on_price n, add_ons 2000 |
| trips | date t, from_name 200, to_name 200, from_station_id 100?, to_station_id 100?, mode 50, distance_km n, fare_eur n, is_fare_manual b, is_round_trip b, travel_class 50, companions i, states 200, note 10000, category 50, is_induced b, via 1000, journey_id 36 (`''` = none), leg_index i, **price_source 50, price_provider 200, price_product 200, price_fetched_at t?, journey_ref 4000, line_summary 500, arrival_at t?, duration_minutes i, delay_minutes i, delay_source 50** |
| favorite_routes | title 200, from_name 200, to_name 200, from_station_id 100?, to_station_id 100?, mode 50, distance_km n, fare_eur n, is_round_trip b, states 200, sort_index i, usage_count i, category 50, via 1000, legs 4000, **schedule 2000** |
| benefits | date t, partner_id 100, title 200, saved_eur n, note 10000 |

Bold = new against the old sync rows (the gap of §6).

### 4.3 Functions

| Function | `p` (always with `client`) | Answer |
|---|---|---|
| `kb_config()` | none, `GET` | §2.2 |
| `kb_push` | `tickets`, `favorite_routes`, `trips`, `benefits`: arrays of rows, together ≤ `rows_per_push` | `{"rev":<account>,"applied":n,"unchanged":n,"stale":n,"rejected":[{"table","id","code":"invalid_row"\|"limit_rows","field":…\|null}]}` |
| `kb_pull` | `after` (0 = everything), `limit` | `{"epoch":1,"rev":<next after>,"more":bool,"tickets":[],"favorite_routes":[],"trips":[],"benefits":[]}`, rows without `user_id` and `rev`, a deleted one only as `id, created_at, updated_at, deleted_at` |
| `kb_wipe` | `at`? | `{"rev","deleted","left"}`: everything (no `at`) or every row changed until `at` becomes a tombstone, backups go too |
| `kb_backup_save` | `meta {id, kind, device_id, device_name, app_version, counts {tickets,trips,favorites,benefits}, has_settings, encoding, sha256}`, `data` base64 | the list |
| `kb_backup_list` | | `{"backups":[{id, created_at, kind, device_id, device_name, app_version, counts, has_settings, encoding, sha256, bytes}]}`, newest first |
| `kb_backup_get` | `id` | `{id, encoding, sha256, data}` |
| `kb_backup_delete` | `id` | the list |

Dates travel as `2026-12-25T07:30:00.123456Z`, are written with microseconds and compared as moments; the server answers `+00:00`. The app removes U+0000 from texts (Postgres refuses the whole request, 400 `22P05` [V]) and never sends NaN or infinity.

### 4.4 What happens to a pushed row (all [V])

1. `updated_at` more than 10 min in the future → now.
2. No stored row → insert. **Stored row newer → it wins** and gets a new `rev` (`stale`), so the loser learns it with its next pull.
3. Pushed row newer: **a missing key keeps the stored value, `null` clears it, an unknown key is ignored**; `user_id`, `created_at`, `rev` never come from the request. A tombstone empties every content column.
4. Same stamp, same content → `unchanged`, no new `rev` (an echo costs nothing).
5. **Same stamp, other content → the stored values win; only columns that are null in the cloud are filled.** Without this an app update that adds a column would push its default over the value another iPhone saved.
6. An invalid row is rejected alone, the others go in.

Each changed row gets its own `rev` from the counter in `kb.accounts`, whose row stays locked until commit: a pull can never skip a late commit [V, six writers at once].

### 4.5 Limits

| Limit | Reached |
|---|---|
| living rows per table (`limits`) | new rows `limit_rows`; changing and deleting go on. Tombstones do not count; beyond three times the limit the oldest tombstones go |
| `account_bytes` 30 MB | 413 `limit_storage`, only if this push made the account bigger. The app pushes deletions first, in batches of their own |
| `rows_per_push` | 413 `too_many_rows` |
| 600 writes in 10 min | 429 `too_many_requests` |
| backup 2 MB compressed | 413 `backup_too_large`. 20 000 trips = 1.5 MB [V] |

Changing a number: `update kb.settings set limits = limits || '{"trips":30000}'`. One active user needs about 300 KB, so the free 500 MB carry some 1 600 of them.

### 4.6 Errors of the functions

`raise exception using errcode = 'PT<status>', message = '<code>', detail = '…'` → HTTP `<status>` with `{"code":"PT413","message":"limit_storage","details":"…","hint":null}`: **read `message`**. `detail` must never be null (400 `22004` [V]). Codes: 401 not_signed_in, 404 backup_not_found, 410 account_gone, 413 too_many_rows, limit_storage, backup_too_large, 422 invalid_backup (`details`: base64, empty, sha256, meta), 426 update_required, 429 too_many_requests.

### 4.7 Rights

`revoke all` from public, anon, authenticated, service_role on everything new, then: anon and authenticated `usage` on `kb`, `select` on `settings` and `sign_in_methods`, `execute` on `kb_config`; authenticated the four privileges on the user tables (policy `user_id = (select auth.uid())` for using and check) and `execute` on the `kb_*` functions and their helpers.
A test asks `has_function_privilege` and `has_table_privilege` for the exact list, so a later default grant is noticed.

### 4.8 What stays how long

Rows until the user deletes them or the account. Tombstones for good (they are empty; §4.5 bounds them). Backups: **the newest of each of the last three days that have one, plus the newest of the week before and of the month before** (Vienna time), 3 to 5 in all [V over 400 days, also with several a day].

### 4.9 Adding a column later

Nullable, not part of `…_complete`, named check, `schema` + 1, DTO field optional with the model's default for null. Old apps keep it (rule 3), updated apps fetch it (§5.6). Never rename, never retype, never drop.

---

## 5. Sync

### 5.1 What the iPhone remembers (`SyncOwnerStore`, `UserDefaults`)

`sync.owner.userID`, `.email`, `.backend = "sb1"`; per user `sync.user.<uid>.` + `lastPush` (start of the last good pass, iPhone's clock), `rev`, `epoch`, `schema`, `lastFull`, `rejected` (`{"trips:<id>": {stamp, code, field}}`), `pendingWipe` (moment); `sync.lastSync`; `sync.signedOut` = signed out by hand.

### 5.2 One pass

One at a time; a trigger during a pass leads to one more. Never cancelled half way; every step can be repeated.

1. No session → nothing. The owner is somebody else and there are living rows (demo rows do not count) → `accountSwitch`, phase `.paused`, stop. Nobody owns the rows → this account does. **Whenever the owner changes, the cursors of both accounts are forgotten**: with an old `rev` a returning account would fetch only what is new and look half empty.
2. `pendingWipe` → `kb_wipe {at}`; `left == 0` → `rev` = answer, else 0.
3. `start = now`; `since = min(lastPush, start) − 120 s`, `.distantPast` for a full pass (§5.6). Send rows with `updatedAt > since` and rejected ones whose stamp changed (each at least once per launch), without demo rows (`DemoDataStore.ids`): first tombstones, then living rows; per request ≤ `rows_per_push` and ≤ 500 KB. Every column is sent, **null written out** (the synthesized `Encodable` leaves nil away: own `encode`, with a test).
4. Pull pages from `rev`. Merge and save page by page, move `rev` after each save. A row that cannot be read is skipped and counted, never fatal. `epoch` differs or `rev < after` → again from 0 as a full pass.
5. `lastPush = start`; refresh analytics, widgets, saved-route reminders if rows changed; cloud backup if due (§7).

**Merge** (`SyncMergeRule`): a local row is *dirty* if it was pushed in this pass and has another stamp now, or was not pushed and `updatedAt > since`, or is in `rejected`. Not dirty → the cloud's row. Dirty → the newer stamp. Same content → nothing. Tombstone of an unknown row → nothing. A key missing in the answer keeps the local value, null means the model's default. What §6 calls „this iPhone only“ (`photoData`) is never touched by a pull.
A tombstone sets `deletedAt` and `updatedAt` and leaves the rest of the local row (the Papierkorb still shows it).

**Numbers for the screens:** `pendingChanges` = rows without demo rows that have `updatedAt > lastPush` (without the 120 s of overlap, otherwise „3 Änderungen warten“ would never go away), plus one for a `pendingWipe`; counted again after every save and every pass.

### 5.3 Triggers

| Trigger | When |
|---|---|
| `.edit` | 1 s after a save (`CommitEffects`, debounced); when the app leaves the foreground at once, with a background assertion |
| `.launch`, `.foreground` | after the store is open; on return from the background |
| `.network` | connection back **and** something waits (`NWPathMonitor` only while `pendingChanges > 0`) |
| `.manual` | „Jetzt abgleichen“, and directly after signing in |

### 5.4 Clocks

`touch()` becomes `updatedAt = max(now, updatedAt + 1 ms)`: an iPhone whose clock is slow still wins over the version it has just edited. A fast clock is clamped by the server and corrected with the next pull. Clock set back (`lastPush > start`) → everything is sent once.

### 5.5 Situations

| Situation | This iPhone | Cloud | What the user reads |
|---|---|---|---|
| First sign-in, only the iPhone has data | stays | gets everything | `arrival .saved` |
| First sign-in, only the account has data (new iPhone, reinstall) | gets everything | stays | `arrival .broughtBack`, settings offered (§7.4) |
| Both have data | both together, nothing is deleted; the same id counts once, the newer version wins | the same | `.broughtBack` with what came from the account, and the hint about doubles (`mayHaveDoubles`) |
| Neither | | | `arrival .empty`: perhaps signed in differently before |
| Data of another account here | nothing moves until the answer: `merge` = all rows get this owner and are sent; `replace` = safety backup, then the account's rows replace them in one go; `cancel` = signed out again | | §11.6 |
| Signing out | everything stays, changes wait until this account signs in again | stays | §11.5 |
| Session ended | everything stays, sync stops | stays | `interruption`, no window in the way |
| Account deleted on another device | everything stays; owner and cursors forgotten | gone | `.accountGone` |
| Account deleted here | everything stays; owner and cursors forgotten | gone at once, with backups | §9 |
| „Alle Daten löschen“, signed in | rows deleted for good, file backup before | `kb_wipe` without `at`; offline: `pendingWipe` = now, sent first at the next pass | `.everywhere` / `.cloudLater` |
| … signed out, rows belong to an account | rows deleted for good; **owner and cursors forgotten**, so the account comes back complete at the next sign-in | stays | „Nur auf diesem iPhone“ |
| App deleted and installed again | everything comes back by itself (§3.6) | stays | `.broughtBack` |
| „Neu beginnen“ after a broken store | `storeWasReset()`: cursors 0, fetch everything | stays | |
| Restoring a file while an account owns the rows | §7.5 | gets the restored state | |

### 5.6 The full pass

`rev = 0` and everything sent: first sign-in, `epoch` changed, `min(app's schema, server's schema)` greater than `sync.user.<uid>.schema` (replaces `SyncViaBackfill` and `SyncJourneyBackfill`), 30 days since the last one. Echoes cost nothing (§4.4); 3 000 trips take about 5 s.

---

## 6. Every stored property

**S** = sync and backup, **B** = backup only, **I** = this iPhone only. `SyncCoverage` in KlimaCloud holds this table; its test reads `Shared/Models.swift` as text (relative to `#filePath`, as `SeamTests` reads `CloudConfig.json`) and fails for a stored `var` that stands in neither list, and for a listed column that the DTO lacks.

| Model | S | I | Reason for I |
|---|---|---|---|
| Ticket | id, productID, name, variantRaw, familyRaw, statesRaw, price, startDate, endDate, holderName, ticketNumber, themeRaw, remindersRaw, isMonthlyPayment, autoRenews, employerContribution, addOnPrice, addOnsRaw, createdAt, updatedAt, deletedAt | **photoData** | a picture of the ticket with name and photo: not needed for the figures, large, and the most sensitive thing in the app |
| Trip | id, date, fromName, toName, fromStationID, toStationID, modeRaw, distanceKm, fareEUR, isFareManual, isRoundTrip, travelClassRaw, companions, statesRaw, note, categoryRaw, isInduced, viaRaw, journeyID, legIndex, **priceSourceRaw, priceProvider, priceProduct, priceFetchedAt, journeyRef, lineSummary, arrivalAt, durationMinutes, delayMinutes, delaySourceRaw**, createdAt, updatedAt, deletedAt | | |
| FavoriteRoute | id, title, fromName, toName, fromStationID, toStationID, modeRaw, distanceKm, fareEUR, isRoundTrip, statesRaw, sortIndex, usageCount, categoryRaw, viaRaw, legsRaw, **scheduleRaw**, createdAt, updatedAt, deletedAt | | |
| Benefit | id, date, partnerID, title, savedEUR, note, createdAt, updatedAt, deletedAt | | |
| TripCandidate (erkannte Fahrten) | | all | suggestions from this iPhone's movement; they become a trip when the user takes them |

Bold = the gap that this round closes. Outside SwiftData: settings, goals, Übersicht, Look & Feel, rules, commute, what-if (**B**, allow-list `BackupSettingsPolicy`); letters with name and address, live-data consent, notices, caches (**I**, denied there with reasons).

`TripTimeBackupFields.apply` keeps `arrivalAt` when the file has none; with the new columns an explicit null clears it. Version 3 stays readable both ways: new keys go into the row, the block `local` is still written, on reading the row's key wins.

---

## 7. Cloud backup

### 7.1 Content
The file of docs/DATA_HUB.md version 3, unchanged: all rows with every column, tombstones, the settings of the allow-list; without demo rows. → raw deflate (`NSData.compressed(using: .zlib)` **is** raw deflate, RFC 1951, so `encoding = "deflate-raw"`) → base64; `sha256` over the compressed bytes, checked on both sides. Compressing happens in the app (Linux has no such API), KlimaCloud takes bytes. 300 trips ≈ 23 KB, 20 000 ≈ 1.5 MB [V].

### 7.2 When
After a good pass, if „Jeden Tag sichern“ is on, this iPhone has not saved one today (Vienna) and something changed since (`AutoBackupService.changeStamp`); right after the first pass of a sign-in; and by hand at any time. Never from an empty app (`.nothingToBackUp`). `device_id` = random UUID in `UserDefaults` `backup.cloud.device`, `device_name` = model name from a small table for `utsname` („iPhone 17 Pro“, unknown → „iPhone“), never a name somebody gave the iPhone.

### 7.3 List and versions
§4.8. In words: „Wir behalten die letzten drei Tage, dazu je eine Sicherung aus der Woche und dem Monat davor.“

### 7.4 The settings on a new iPhone
`arrival.settings` = the newest backup with settings that this installation did not write. „Übernehmen“ → `finishArrival(takingSettings: true)` → load, unpack, `BackupSettingsSnapshot.stage` → they apply at the next start (existing mechanism).

### 7.5 Restoring
`openBackup(id)` → `DataHubRestore.preview(data:title:container:)` → the existing preview → `DataHubRestore.run` (safety backup first). The same rule for files and cloud backups: **if an account owns the rows, every row that the restore inserts or changes gets `updatedAt = now`**, otherwise the newer state in the cloud would silently undo the restore; tombstones of the file for unknown rows are skipped; before it a sync is tried. Without an account as today.

---

## 8. Ways to sign in

### 8.1 Linking
Linked methods come from `GET /user`; `detail` = address or name in `identity_data`; `canRemove = identities.count > 1`. A passkey is no identity: **an account whose only identity goes would keep nothing but passkeys, so the server refuses it** (`.lastMethod`), and so does the button.
Same confirmed address → the server joins by itself (whoever used Google and later Microsoft with the same address lands in the same account [V]). Apple's hidden address makes a second account: that is why „Anmeldungen“ can link by hand. Two accounts are not merged in this round; `.linkedElsewhere` says what to do.
E-mail: `sendCode(newAddress:)` → `confirm`. With an address already there it changes it. „Secure email change“ is off: one code to the new address is enough, because the old one may be the reason for changing.

### 8.2 Passkeys (built and tested, switched off until there is a domain) [V with a software authenticator]

Supabase calls passkeys experimental, their API may change without notice [D]: whoever switches them on runs the passkey tests against the current stack first. They are an extra, never the only way in.

| | Request | Answer |
|---|---|---|
| Register | `POST /passkeys/registration/options` `{}` (bearer) | `{"challenge_id","options":{"rp":{"id","name"},"user":{"id","name","displayName"},"challenge","pubKeyCredParams","timeout","authenticatorSelection","excludeCredentials"?},"expires_at"}` |
| | `POST /passkeys/registration/verify` `{"challenge_id","credential":{"id","rawId","type":"public-key","authenticatorAttachment":"platform","clientExtensionResults":{},"response":{"clientDataJSON","attestationObject"}}}` | `{"id","friendly_name","created_at"}` |
| Sign in | `POST /passkeys/authentication/options` `{}` (no bearer) | `{"challenge_id","options":{"challenge","rpId","timeout","userVerification"},"expires_at"}` |
| | `POST /passkeys/authentication/verify` `{"challenge_id","credential":{…,"response":{"clientDataJSON","authenticatorData","signature","userHandle"}}}` | token answer |
| List, rename, delete | `GET /passkeys` (`last_used_at` once used); `PATCH /passkeys/{id}` `{"friendly_name"}` (1 to 120); `DELETE /passkeys/{id}` | array of `{id, friendly_name, created_at, last_used_at?}`; 200; 204 |

Every binary value is base64url without padding. `userID` for Apple = the decoded bytes of `options.user.id`, `userHandle` = `userID` of the assertion, encoded again. `excludedCredentials` from `excludeCredentials`. At most ten. „Apple Passwords“ is shown as „Apple Passwörter“. The domain becomes part of every passkey: changing it later makes all of them useless.

### 8.3 Other devices
`logout?scope=others`: they cannot refresh any more; an access token lives up to one hour longer. Say so.

---

## 9. Deleting the account

1. The page says what goes and what stays (§11.7) and offers a file backup.
2. Apple is linked and this build has Apple → `ASAuthorizationAppleIDProvider` request without scopes; closed → `.cancelled`, nothing happens; it cannot answer → on without a code. Sideload build → without a code.
3. `POST /functions/v1/account-delete`. The function asks `GET /auth/v1/user` with the caller's token (401 `{"code":"not_signed_in"}`), then with code and key: ES256 client secret (`iss` team, `sub` = `com.knitelarlberg.klimabilanz`, `aud` `https://appleid.apple.com`, 5 min) → `POST https://appleid.apple.com/auth/token` → the `sub` in its `id_token` must be the linked identity → `POST /auth/revoke`. **An error at Apple never stops the deletion.** Then `DELETE /auth/v1/admin/users/{id}` with the secret key in `apikey`; everything in `kb` goes by cascade (0.04 s [V]). 405 other methods, 500 `{"code":"delete_failed"}`.
4. The app removes session, owner, cursors, pending wipe, cached lists. The rows stay on the iPhone.
5. `apple` = `not_configured` or `failed` → `.doneAppleByHand`.

`verify_jwt = false` (publishable keys are no JWTs, the function checks by itself). Environment: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEYS`, `SUPABASE_SECRET_KEYS` (JSON, entry `default`) come from the platform [V]; `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` are the owner's secrets; `APPLE_BASE_URL` only for the mock. No Apple token is ever stored. Another device learns it with its next request (§5.5).

---

## 10. The Swift surface

`App/Sources/Services/Cloud/AccountModel.swift` is normative (types with comments). `app.account: any AccountModel`, `@MainActor`, `Observable`.

| | |
|---|---|
| State | `hasCloud, isLoaded, profile, offer, lastMethod, activity, interruption, sync, accountSwitch, arrival, notice, methods, linkable, passkeys, canUsePasskeys, backups, backsUpDaily` |
| Signing in | `refreshOffer()`, `signIn(with:) -> SignInResult`, `sendCode(to:) -> CodeRequest`, `resendCode(_:)`, `confirm(_:for:)` |
| Account | `rename(_:)`, `signOut()`, `signOutOtherDevices()`, `deleteAccount() -> AccountDeletion` |
| Ways | `loadMethods()`, `link(_:)`, `sendCode(newAddress:)`, `unlink(_:)`, `loadPasskeys()`, `addPasskey()`, `renamePasskey(_:to:)`, `deletePasskey(_:)` |
| Data | `syncNow()`, `resolveSwitch(_:)`, `finishArrival(takingSettings:)`, `loadBackups()`, `backUpNow()`, `openBackup(_:) -> Data`, `deleteBackup(_:)`, `setBacksUpDaily(_:)`, `dismissNotice()` |
| Data layer only | `attach(_:app:)`, `sync(_:)`, `storeWasReset()`, `wipe(local:)` |

Rules: actions throw `AccountProblem` for the page that asked, `activity` is nil by then; closing a system sheet is a result, not an error; the model presents Apple's sheets, the browser sheet and passkeys itself (screens never import AuthenticationServices, except for the look of Apple's button, §11.1); `sync` never throws and never shows anything by itself.
`signOut()` also ends an `interruption` („Ohne Konto weiter“).

| Model | When (`AccountModels.make`) |
|---|---|
| `NoAccountModel` | no project |
| `CloudAccountModel` | client track; put it where the factory says so. Its logic (requests, session, pass, batching, merge decisions) lives in KlimaCloud and is tested on Linux; the class only connects SwiftData, sheets and state |
| `DemoAccountModel(scene)` | only `DEBUG \|\| !APPSTORE`: scenes of §11.9, or the running app with `-KBCloud <scene>`. Every action works after 0.7 s; code `000000` is wrong; `fails` makes the next action fail |

---

## 11. Screens and words

The ui track may improve design and wording, not the meaning. Errors: always `AccountProblem.message` next to the control that failed, with the button of its `remedy`; no alerts for errors, no red screens. Every busy button keeps its place, shows a spinner and disables its neighbours. VoiceOver reads names, not logos.

### 11.1 Signing in (sheet from Einstellungen; the same buttons on the welcome page)

| | |
|---|---|
| Title | **Deine Fahrten sind sicher** |
| Text | Mit einem Konto liegen deine Tickets, Fahrten und Favoriten auch in der Cloud. Neues iPhone? Anmelden, und alles ist wieder da. |
| Buttons | Mit Apple anmelden · Mit Google anmelden · Mit Microsoft anmelden · Mit X anmelden · Mit E-Mail anmelden · Mit Passkey anmelden · **Weitere Möglichkeiten** (opens `more`: Mit GitHub anmelden …) |
| Mark | Zuletzt verwendet (`lastMethod`) |
| Below | **Ohne Konto fortfahren** (welcome page, always visible, never smaller than a text button) / Schließen (sheet) |
| Small print | Mit der Anmeldung akzeptierst du die Nutzungsbedingungen. Was wir speichern, steht in der Datenschutzerklärung. |
| Loading | places of the buttons, no text; after 3 s as offline |
| Offline | **Zum Anmelden brauchst du Internet.** Du kannst gleich loslegen und dich später anmelden. · Erneut versuchen |
| Waiting | Warte auf Google … |

Apple's button stands first and is as large as the largest (App Review 4.8). It is `ASAuthorizationAppleIDButton`, drawn by iOS in the language of the app and wrapped once in `Features/Account` (the only screen file that imports AuthenticationServices); its tap calls `signIn(with: .apple)`. `apple` must be on before other companies' buttons go to review (§14).

### 11.2 E-Mail and code

| State | Words |
|---|---|
| Address | **Deine E-Mail-Adresse** · Wir schicken dir einen Code mit sechs Ziffern. Ein Passwort brauchst du nicht. · field `name@example.com` · Code schicken |
| Code | **Code eingeben** · Wir haben ihn an *lena.hofer@example.com* geschickt. Er gilt 10 Minuten. · Neuen Code schicken (waiting: Neuer Code in 42 s) · Andere Adresse · Keine Mail da? Schau im Spam-Ordner nach. |
| Confirm (Spotify) | **Noch ein Schritt** · Spotify sagt uns nicht, ob dir deine Adresse gehört. Darum haben wir dir gerade einen Code geschickt. · field „Deine Adresse bei Spotify“ (only while `email` is empty) · six boxes · Neuen Code schicken (to the address in the field) |
| New address | **Neue E-Mail-Adresse** · Wir schicken den Code an die neue Adresse. Danach meldest du dich mit ihr an. |

Six boxes, `.oneTimeCode`, sent by itself after the sixth digit, wrong code: boxes shake and empty, the sentence stays.

### 11.3 After the first pass (`arrival`, a sheet once, from `AccountHost`)

Only when nobody owned the rows of this iPhone before (first sign-in, reinstall). Signing in again after an ended session, or after the question of §11.6, shows the state and nothing else.

| Kind | Words |
|---|---|
| `.broughtBack` | **Willkommen zurück, Lena** · Deine Daten sind wieder da. · „2 Tickets · 214 Fahrten · 6 Favoriten · 4 Vorteile“ · if `settings`: **Auch deine Einstellungen?** Von deinem iPhone 14, gesichert am 24. Dezember. Sie gelten ab dem nächsten Start der App. · Übernehmen · Nein, so lassen · if `mayHaveDoubles`: Auf diesem iPhone war auch schon etwas. Schau kurz nach, ob ein Ticket oder eine Fahrt doppelt ist. |
| `.saved` | **Alles gesichert** · Deine Tickets und Fahrten liegen jetzt auch in deinem Konto. Ab jetzt geht das von selbst. · Fertig |
| `.empty` | **Dieses Konto ist noch leer** · Hast du dich früher anders angemeldet, zum Beispiel mit Apple? Dann melde dich ab und nimm diese Anmeldung. · Loslegen · Anders anmelden |

While the first pass runs: „Deine Daten kommen … 128“ (`sync.received`), the app stays usable. In the welcome a `.broughtBack` ends the setup; RootView's toast „Willkommen zurück“ then stays away, the sheet says it better.

### 11.4 Where the state shows

| Place | Signed out, offered | Signed in | Needs you |
|---|---|---|---|
| Einstellungen, first card | **Anmelden** · Deine Fahrten sicher in der Cloud und auf jedem iPhone | initials, name, state line | ended: **Bitte neu anmelden** · Deine Daten auf diesem iPhone sind noch da. |
| Übersicht, header | nothing | small cloud: `checkmark.icloud`, running `arrow.triangle.2.circlepath.icloud`, waiting `icloud.slash`, needs you `exclamationmark.icloud`; tap → Konto | the same |
| Daten | Auf diesem iPhone | Auf diesem iPhone und in deinem Konto; section **In der Cloud**: Letzte Sicherung: heute, 08:12 › | |
| Card on top of Einstellungen and Konto | `notice` | `notice` | `notice`, closable; `warning` in the warning colour |

State line and sync card:

| `sync.phase` | Title · text |
|---|---|
| `.ready`, `.running` | Wird abgeglichen … |
| `.done` | **Alles gesichert** · Zuletzt vor 3 Minuten |
| `.waiting(.offline)` | **Offline** · 3 Änderungen warten auf diesem iPhone. Sobald du wieder Internet hast, geht es von selbst weiter. |
| `.waiting(other)` | **Die Cloud antwortet nicht** · Wir versuchen es von selbst wieder. Deine Daten sind auf diesem iPhone sicher. |
| `.stopped(.updateRequired)` | **Neue Version nötig** · message · App aktualisieren (App Store or Updates page) |
| `.stopped(.accountFull)` | **Dein Konto ist voll** · message · Was fehlt |
| `.paused` | **Wartet auf dich** · Auf diesem iPhone liegen Daten eines anderen Kontos. · Jetzt entscheiden |
| `rejected` not empty | **2 Einträge sind nur auf diesem iPhone** · list with title and reason: Zu lang für die Cloud. Kürze die Notiz. / Das Konto ist voll. |

### 11.5 Konto

Header: initials, name (tap to change: **Wie sollen wir dich nennen?**), address or „Über Apple verborgene Adresse“ or „Angemeldet mit X“. Sync card with **Jetzt abgleichen**. Then: Anmeldungen · Passkeys (`canUsePasskeys`) · Sicherungen in der Cloud · Auf anderen Geräten abmelden · Abmelden · Konto löschen.

| | Words |
|---|---|
| Abmelden | **Abmelden?** Deine Daten bleiben auf diesem iPhone und in deinem Konto. Neues wird erst wieder gesichert, wenn du dich anmeldest. (waiting changes: 3 Änderungen sind noch nicht in der Cloud. Sie bleiben auf diesem iPhone.) · Abmelden · Abbrechen → toast **Abgemeldet** · Deine Daten bleiben auf diesem iPhone |
| Other devices | **Überall sonst abmelden?** Andere iPhones sind innerhalb einer Stunde abgemeldet. Ihre Daten bleiben dort. Hier bleibst du angemeldet. |
| Anmeldungen | **Anmeldungen** · Mit jeder davon kommst du in dasselbe Konto. Verbinde eine zweite, dann kommst du auch hinein, wenn du eine verlierst. · row: Google · lena.hofer@example.com · Entfernen / Deine einzige Anmeldung · **Verbinden**: the linkable ones |
| Entfernen | **Google entfernen?** Du kommst dann nicht mehr mit Google in dein Konto. Deine Daten bleiben. |
| Passkeys | **Passkeys** · Mit Face ID anmelden, ohne Code und ohne Passwort. · Passkey anlegen · Umbenennen · **Passkey löschen?** Du kannst dich damit nicht mehr anmelden. In der App „Passwörter“ bleibt ein Eintrag, den du dort selbst löschst. |
| Backups | **Sicherungen in der Cloud** · Jeden Tag sichern (switch) · Jetzt sichern · row: Heute, 08:12 · iPhone 17 Pro · 2 Tickets, 214 Fahrten · marks Dieses iPhone, Von Hand · actions Ansehen und wiederherstellen, In Dateien speichern, Löschen · empty: **Noch keine Sicherung** Die erste entsteht beim nächsten Abgleich. · below: §7.3 and Fotos von Tickets sind nicht dabei, sie bleiben auf diesem iPhone. |

### 11.6 Another account's data (alert, exists in `AccountHost`)

**Anderes Konto angemeldet** · Auf diesem iPhone liegen 214 Einträge von *max…*. Du bist jetzt mit *lena…* angemeldet. Sollen sie in dieses Konto übernommen oder durch die Daten des Kontos ersetzt werden? (+ 3 Änderungen wurden noch nicht gesichert und gehen beim Ersetzen verloren.) · Daten dieses iPhones übernehmen · Durch Daten des Kontos ersetzen · Abbrechen und abmelden

### 11.7 Deleting

| | Words |
|---|---|
| Konto löschen | **Das wird gelöscht:** dein Konto, alle Tickets, Fahrten, Favoriten und Vorteile in der Cloud und alle Sicherungen dort. Sofort und für immer. **Das bleibt:** alles auf diesem iPhone. Andere iPhones behalten, was sie haben, gleichen aber nichts mehr ab. · Vorher alles in Dateien speichern · **Konto endgültig löschen** |
| with Apple | Apple fragt dich gleich noch einmal. So wird auch die Verbindung bei Apple gelöscht. |
| `.done` | **Dein Konto ist gelöscht** · In der Cloud ist nichts mehr von dir. Auf diesem iPhone ist alles noch da. |
| `.doneAppleByHand` | … · **Noch ein Schritt bei Apple:** Öffne die Einstellungen des iPhones, tippe auf deinen Namen, dann auf „Mit Apple anmelden“, auf KlimaBilanz und auf „Löschen“. |
| Alle Daten löschen, signed in | **Wirklich alles löschen?** Alle Tickets, Fahrten, Favoriten und Vorteile werden auf diesem iPhone, in deinem Konto und auf deinen anderen Geräten gelöscht, auch die Sicherungen in der Cloud. Vorher legt KlimaBilanz eine Sicherung in Dateien an. |
| … signed out | … werden auf diesem iPhone gelöscht. (+ In deinem Konto bleiben sie.) |
| … offline | Auf diesem iPhone gelöscht · Dein Konto folgt, sobald du wieder Internet hast |

### 11.8 Welcome page
Sign-in buttons above „Ohne Konto fortfahren“ when `offer` has methods; `.nothing` = today's page. Signed in already (reinstall): **Willkommen zurück, Lena** · Deine Daten kommen … · Nicht du? Abmelden.

### 11.9 Scenes for screenshots
`-KBScreenshot <name> -KBDemo YES`; names and their account state are in `CloudScenes.screens`. In CI by hand: `gh api -X POST …/workflows/ios.yml/dispatches -f ref=main -f 'inputs[screenshots]=true' -f 'inputs[screens]=cloudSignIn,cloudCode,…'`. Every one light and dark, looked at, also at a large text size for sign-in, code and account.

---

## 12. Variants

| | Sideload (`ios.yml`) | `intern` | `store` | `APPSTORE_ACCOUNTS=false` |
|---|---|---|---|---|
| Conditions | none | `APPSTORE` | `APPSTORE NOLIVE` | + `NOACCOUNTS` |
| Empty `CloudConfig.json` | today | today | today | today |
| Filled | sign-in, sync, backups | same | same | nothing about accounts in the binary |
| Apple button | no (`KB_NATIVE_APPLE_SIGNIN=NO`) | yes | yes | – |
| Google, Microsoft, X, more, E-Mail | yes | yes | yes | – |
| Passkey | no | only with a domain | only with a domain | – |
| Entitlement `applesignin` | no | yes | yes | no |
| `associated-domains` `webcredentials:<domain>` | no | only with a domain | only with a domain | no |
| `logos` of `kb_config` | read | no | no | – |

`CloudConfig.json` stays in the bundle of a `NOACCOUNTS` build too; nothing reads it there, and `check_appstore_build.py` accepts it.

- `appstore_flavor.py`: accounts **on by default**; only `false` switches them off. Repository variable `APPSTORE_ACCOUNTS`.
- Repository variable `PASSKEY_DOMAIN` → build setting `KB_PASSKEY_DOMAIN` → Info.plist `KBPasskeyDomain` and the entitlement; empty → neither.
- What is decided **at runtime** (`app.hasCloud`, `app.syncsToAccount`; `AppConfig.shared.cloudProject != nil` where there is no `app`): every sentence and every section about accounts. So the texts are in every binary with accounts, and in `NOACCOUNTS` builds only what stands in `App/Sources/Services/Cloud`, `Features/Account` and the sign-in part of the welcome page is compiled out. `check_appstore_build.py`: `FORBIDDEN["NOACCOUNTS"]` shrinks to phrases of those files („Mit Google anmelden“, „Mit Microsoft anmelden“, „Mit der Anmeldung akzeptierst“, „Konto endgültig löschen“) and the types `CloudAccountModel` and `AccountHost`; „GitHub-Secrets“ and „Cloud-Sync einrichten“ go with `SetCloudSetupPage` (in `SetAccountSection.swift`).
- **`FORBIDDEN` mirrors the source**: `scripts/test_check_appstore_build.py` fails when a phrase or type of the list is in no source file any more, and when a sentence of a package contains one (package texts stay in every binary). Whoever removes or rewords such a sentence or type (`AuthService`, `SyncService`, „Mit Google anmelden“, „Cloud-Synchronisierung“ …) changes its line in the same push, although the file belongs to release.
- App ID `com.knitelarlberg.klimabilanz` needs the capability „Sign in with Apple“ and a new provisioning profile.
- Privacy manifest and App Privacy (accounts compiled in): name, e-mail address, user id, other user content; linked to the user, only for app functionality, no tracking. The privacy page also names the one request that happens without an account: the list of sign-in methods (§2.4), it carries nothing but the IP address.

---

## 13. Threats and tests

### 13.1 Test stack
`npx --yes supabase@3.8.0 start` in the root of the repository (under `flock <scratchpad>/sb.lock` here); API 54321, database 54322, mails 54324, publishable key from `status -o json`. Mock provider `node supabase/tests/mock-idp.mjs` on 54390 (start it if the port is closed): GoTrue knows it as `keycloak`; `POST /mint {claims}` makes any ID token; it also plays Apple's `/auth/token` (code `good-code`) and `/auth/revoke`. `supabase/config.toml` is for the stack only, **never `supabase config push`**. After a change of the configuration: `stop`, then `start`; after a new migration: `db reset` (6 s [V]). macOS runners have no Docker: everything against the stack runs on Linux.
Swift end-to-end tests run when `KB_E2E_URL` is set (`KB_E2E_KEY`, `KB_E2E_MAIL`, `KB_E2E_IDP`), otherwise they skip; `cloud.yml` sets them. Test users are `<random>@example.com` and are deleted.

### 13.2 What could go wrong, and the test that proves it does not

| # | Threat | Answer | Test (track) |
|---|---|---|---|
| 1 | Foreign Microsoft tenant claims your address | §3.4 | insert as `supabase_auth_admin`: foreign `iss`, no `iss`, personal `iss` (server) |
| 2 | Password set before you sign up | §3.5 | `/signup` + victim's code + password grant; `PUT /user {password}` (server) |
| 3 | Reading or writing somebody else's rows | RLS | every function as another user and without one; foreign `user_id` in a row; tables and helpers over HTTP; `Accept-Profile: kb` (server) |
| 4 | A later grant opens something | §4.7 | exact list of rights (server) |
| 5 | A late commit is skipped by a pull | counter row locked | six writers, one reader that pages (server) |
| 6 | An old or a freshly updated app erases values | §4.4 rules 3 and 5 | missing key, null, same stamp (server); encoder writes null (client) |
| 7 | One account fills the database | §4.5 | each limit, and that deleting still works (server) |
| 8 | Wrong clock | clamp, `touch()` | future stamp (server); slow, fast and set-back clock (client) |
| 9 | Lost refresh answer signs people out | §3.6 | proxy that drops the answer (client, end to end) |
| 10 | Two accounts mix | owner guard | merge, replace, cancel, account deleted elsewhere (client) |
| 11 | Restore undone by the sync | §7.5 | two devices, restore an old file (client) |
| 12 | New property forgotten | §6 | coverage check, fails when a `var` is added (client) |
| 13 | A secret in the public repository | reader refuses it | `SeamTests`; `check_integration.py` looks for `sb_secret_[A-Za-z0-9_-]{10,}` and `-----BEGIN [A-Z ]*PRIVATE KEY` in every tracked file (release) |
| 14 | Stolen callback, replayed ID token | PKCE, `state`, nonce | wrong verifier, wrong state, wrong nonce, wrong audience (client, end to end) |
| 15 | Deletion for somebody else, or half a deletion | token checked, Apple never blocks | no token, foreign token, Apple down, wrong Apple account; afterwards every table empty (server) |
| 16 | Tokens or addresses in logs or in the diagnosis | §1.1 | diagnosis contains neither (client) |
| 17 | Free project falls asleep after a week without requests | `cloud.yml` asks `kb_config` a few times twice a day, skipped while the file is empty; failure mails the owner. Supabase also warns by mail a week before [D]. GitHub stops timers after 60 days without a commit [D] | run by hand once (server) |
| 18 | Guessing codes | 6 digits, 10 min, 30 tries per 5 min and address (server's limit); accepted | |
| 19 | Mails to strangers in the owner's name | 60 s per address, hourly cap; nothing in the mail but the code; accepted | |

### 13.3 Per track

Everybody, before every push: type check of all variants, `scripts/check_integration.py`, `tools/check_no_brand_logos.py .` and **all** `scripts/test_*.py` (seconds): several compare the source with the phrase lists of the variants and with the texts of the store page.

| Track | Before „done“ |
|---|---|
| server | `supabase/tests/run.sh` (standard Python or node, no packages): rows 1 to 8 and 15 over HTTP and SQL, migration on an empty database, twice `db reset`; green in `cloud.yml` |
| client | `swift test` in KlimaCloud (requests against fixtures from §1 and §4, session, pass with a fake server, merge, batching, errors table row by row) and end to end: code, PKCE, ID token, refresh, link and unlink, two devices with conflicts, deletions, 1 200 rows, wipe, backup and restore, deletion, passkeys with a software authenticator; type check of all variants |
| ui | type check of all variants; every scene light and dark; empty configuration compared with today (onboarding, settings, dashboard, data) |
| release | script tests; `store-check.yml` for `intern` and `store` with accounts and for `NOACCOUNTS`; the texts „kein Konto“, „bleibt auf dem iPhone“ found and decided one by one |

---

## 14. What the owner does

German guide with every click: `docs/CLOUD_EINRICHTEN.md` (release track), in this order. `<ref>` = the project's reference. **After each step the orchestrator runs one line of SQL; until then nothing appears in the app.**

### 14.1 Steps

| # | Where | Values |
|---|---|---|
| 1 | **Supabase**, project „KlimaBilanz“, Frankfurt (eu-central-1) | created by the orchestrator after the owner says yes, then migration, function, `CloudConfig.json` |
| 1a | Authentication → URL Configuration | Site URL `klimabilanz://auth-callback`; Redirect URLs: the same line, nothing else |
| 1b | Authentication → Sign In / Providers, top | Allow new users to sign up **on** · Allow manual linking **on** · Allow anonymous sign-ins **off** · Confirm email **on** |
| 1c | … → Email | enabled **on** · Secure email change **off** · Email OTP expiration `600` · Email OTP length `6` |
| 2 | **Apple** Developer → Identifiers → `com.knitelarlberg.klimabilanz` | Sign in with Apple **on** (Enable as a primary App ID), Save; new profile (the release track says how) |
| 2a | Apple → Keys → + | name `KlimaBilanz Anmeldung`, Sign in with Apple → Configure → the App ID → Register → Download (`.p8`, only once), note Key ID and Team ID |
| 2b | Supabase → Providers → Apple | enabled · Client IDs `com.knitelarlberg.klimabilanz` · Secret Key empty · Allow users without an email **on** |
| 2c | Supabase → Edge Functions → Secrets | `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` (whole content of the `.p8`). Without them deleting works, Apple's part is then done by hand |
| 3 | **Google** Cloud → new project „KlimaBilanz“ → Google Auth Platform | app name `KlimaBilanz`, support address, External, then Audience → **Publish app** · Data access: openid, email, profile (no review) |
| 3a | … → Clients → Create client | type **iOS**, Bundle ID `com.knitelarlberg.klimabilanz` → copy the client id |
| 3b | Supabase → Providers → Google | enabled · Client IDs = that id · Client Secret empty · Skip nonce checks **off** |
| 4 | **Microsoft** Entra (needs a directory: a Microsoft 365 of the company or a free Azure account [D]) → App registrations → New | name `KlimaBilanz` · **Personal Microsoft accounts only** · Redirect URI: *Public client/native (mobile & desktop)* `msauth.com.knitelarlberg.klimabilanz://auth` → copy Application (client) ID. **No secret** |
| 4a | Supabase → Providers → Azure | enabled · Application ID = that id · Secret Value: the form wants something, write `unused` · Tenant URL empty |
| 5 | **X** developer portal → app → User authentication settings | Web App · Callback `https://<ref>.supabase.co/auth/v1/callback` · Website = the app's page · Request email from users **on** → copy **OAuth 2.0** Client ID and Client Secret (not API key) |
| 5a | Supabase → Providers → **X / Twitter (OAuth 2.0)** | id, secret, Allow users without an email **on** |
| 6 | **Mail sender** (own domain at any SMTP service) → Supabase → Authentication → Emails → SMTP Settings | host, port 465 or 587, user, password, sender `KlimaBilanz` · then Rate Limits → emails per hour `100` |
| 6a | … → Templates (only editable once SMTP is set [D]) | Confirm sign up, Magic link, Change email address, Reset password: subject `Dein Code für KlimaBilanz: {{ .Token }}`, body = `supabase/templates/code.html` in all four |
| 7 | **Domain for passkeys** | file `https://<domain>/.well-known/apple-app-site-association` (JSON, no redirect): `{"webcredentials":{"apps":["<TeamID>.com.knitelarlberg.klimabilanz"]}}` · Supabase → Authentication → Passkeys [D]: Enable Passkey authentication **on**, Display Name `KlimaBilanz`, Relying Party ID `<domain>`, Origins `https://<domain>` · repository variable `PASSKEY_DOMAIN` · new build. Never change it afterwards |
| 8 | **Auftragsverarbeitungsvertrag** | `https://supabase.com/legal/dpa` [D] → request, sign, keep the PDF. The rows lie in Frankfurt; Supabase itself and its helpers sit outside the EU too: the privacy page says so |
| later | GitHub, Discord, Facebook, LinkedIn (OIDC), Spotify, Twitch, Slack (OIDC), Notion, GitLab | create an app there, callback as in 5, id and secret into the provider's form, „Allow users without an email“ on |

Apple (2) comes before the others: an app that offers Google or X in the App Store has to offer Apple too.

### 14.2 The orchestrator's lines

```sql
update kb.sign_in_methods set enabled = true where id in ('apple');                       -- 2
update kb.sign_in_methods set enabled = true, client_id = '<id>.apps.googleusercontent.com',
  redirect_uri = 'com.googleusercontent.apps.<id>:/oauthredirect' where id = 'google';     -- 3
update kb.sign_in_methods set enabled = true, client_id = '<uuid>',
  redirect_uri = 'msauth.com.knitelarlberg.klimabilanz://auth' where id = 'microsoft';     -- 4
update kb.sign_in_methods set enabled = true where id in ('x');                            -- 5, 6 'email', 7 'passkey' + settings.passkey_domain
```

### 14.3 To be checked on the real project (all [A])
Both triggers can be created by `postgres` · the form takes `klimabilanz://auth-callback` as the Site URL (if not: the web page of the app; only sign-ins that are broken anyway end there) · an app without a sign-in gets `kb_config` · the gateway's answer for a wrong key · each provider once with a real account, twice (second time the same user) · Google's page says KlimaBilanz · the function sees `SUPABASE_SECRET_KEYS` · mail arrives in Gmail, Outlook and GMX and shows the code in the subject · deleting an account that is linked with Apple. Hosted limits per address: codes and sign-ups 30 in 5 min, tokens 150 in 5 min [D].

---

## 15. What the Worker did, and where it goes

| Worker | Now |
|---|---|
| sign-in, sessions, one-time codes | GoTrue (§1.2) |
| `/v1/sync/push`, `/pull`, clamping, echo, soft deletes, limits | `kb_push`, `kb_pull` (§4) |
| `/v1/config` features, `logos` | `kb_config` (§2); the feature flags of the sync are gone (`schema`) |
| `DELETE` account | `account-delete` (§9) |
| logo pack download | a file at a public address named in `logos`; until the owner has one: null, the sideload build shows what it shows today without a server |
| `/v1/udid*`, `/v1/ota/*` for „Direkt installieren“ | nothing: docs/DIREKT_INSTALLIEREN.md already names a public UDID page and GitHub for the files |

**Disappear** (server unless named): `backend/**`, `.github/workflows/backend.yml`, `docs/CLOUDFLARE_BACKEND.md`; `Packages/KlimaCloud/E2E/**`, `E2ETests.swift`, `FullFlowE2ETests.swift`, `FixtureTests.swift` (whoever comes first, §0), `CloudAPIClient` and what only it uses, `AuthService`, `SyncService` (its row mappings move to `Services/Cloud/`), `SyncViaBackfill`, `SyncJourneyBackfill`, `apiBaseURL` (client); `SetCloudSetupPage`, `AuthButtonStack` in its old form, `SetDemo` (ui); `API_BASE_URL`, `CLOUDFLARE_*` in the workflows, `write_app_config.py`, README, SETUP §3, LOGO_SPEC §3.2, LOGO_ROLLOUT, DIREKT_INSTALLIEREN, ARCHITECTURE (release).
