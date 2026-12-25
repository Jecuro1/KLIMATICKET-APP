#!/usr/bin/env python3
"""App Store Connect API helper for direct install (ad-hoc OTA, docs/DIREKT_INSTALLIEREN.md).

Python standard library + the `openssl` command line (ES256 JWT). The repository is PUBLIC: nothing here ever prints
a key, a UDID or a device name – messages from Apple are redacted before they are shown.

Commands:
  key --out FILE
      Writes the API key as a clean PEM .p8 (mode 0600). Accepts ASC_KEY_P8 (the raw text of AuthKey_XXXX.p8, pasted
      on an iPhone – lost line breaks, spaces or "smart" dashes are repaired) or ASC_KEY_BASE64 (base64 of the file).
  register-device --event FILE | --udid-env NAME  [--name NAME]
      Registers an iPhone (platform IOS) – idempotent: an existing device stays, a disabled one is enabled again.
      UDID and name come from the workflow_dispatch event payload (inputs.udid / inputs.name) or an environment
      variable – never from the command line, where a log could show them.
  refresh-adhoc --bundle-id ID [--bundle-id ID ...]
      Deletes ad-hoc profiles of these bundle ids that miss an enabled iPhone, still list a disabled one, are no
      longer valid or expire within
      30 days (an installed ad-hoc app stops launching with its profile), so the next
      `xcodebuild -exportArchive -allowProvisioningUpdates` creates them again – with every registered device.
  devices
      Prints the number of enabled iPhones of the team (an ad-hoc export needs at least one).
  check-ipa FILE
      Compares the devices in the ad-hoc .ipa's profiles with the enabled iPhones of the team (counts only).

For the App Store workflow (.github/workflows/appstore.yml, docs/APP_STORE_PLAN.md T7; the certificate and the profiles are made by
scripts/appstore_signing.py):
  app-id --bundle-id ID
      Prints the id of the app record; exit code 3 when App Store Connect has none.
  check-bundle-id --bundle-id ID [--capability APP_GROUPS …]
      Exit code 3 when the App ID or one of its capabilities is missing.
  next-build --app APP [--at-least N]
      A build number above everything App Store Connect knows, uploads that failed included, and not below N.
  testflight --app APP [--version V --build N [--wait SECONDS] [--assign]]
      The internal groups (how many testers, how far they are) and the builds. With --build: that build, and with --wait until the testers
      have it. --assign also gives it to internal groups that do not get every build by themselves. Exit codes: 0 internal testers have it,
      4 Apple still works on it, 5 Apple refused it, 6 processed, but no internal group gets it.

Environment: ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (a .p8 written by `key`) for the API commands. KB_OPENSSL: another openssl than
the first in PATH. Names, e-mail addresses and the name of a tester group are never asked for or printed.
"""
import argparse
import base64
import datetime
import json
import os
import plistlib
import re
import shutil
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile

API = "https://api.appstoreconnect.apple.com"
# Apple accepts tokens that live at most 20 minutes.
TOKEN_LIFETIME = 15 * 60

# Since 2018 (A12): 8 hex digits, dash, 16 hex digits. Before: 40 hex digits.
UDID_RE = re.compile(r"^(?:[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})$")
DEVICE_NAME_RE = re.compile(r"^[^\x00-\x1f\x7f<>\"\\]{1,50}$")
DASHES = "-‐‑‒–—―−"
PEM_RE = re.compile(
    r"[" + DASHES + r"]+\s*BEGIN ([A-Z ]+?)\s*[" + DASHES + r"]+(.*?)[" + DASHES + r"]+\s*END \1\s*[" + DASHES + r"]+",
    re.S,
)


# The runner images for macOS put a very new OpenSSL first; the workflow names the one of the system.
OPENSSL = os.environ.get("KB_OPENSSL") or "openssl"
EMAIL_RE = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")


class AscError(Exception):
    """`status` and `codes`: Apple's answer, when it was one (403, {"FORBIDDEN_ERROR"})."""

    def __init__(self, message, status=None, codes=()):
        super().__init__(message)
        self.status = status
        self.codes = frozenset(codes)


def notice(kind, message):
    """GitHub annotation (::notice:: / ::warning:: / ::error::) – plain text outside Actions."""
    if os.environ.get("GITHUB_ACTIONS") == "true":
        print(f"::{kind}::{message}", file=sys.stderr)
    else:
        print(f"{kind}: {message}", file=sys.stderr)


# ---------------------------------------------------------------- key

def normalize_p8(raw):
    """Returns the key as PEM text with 64-column lines, from pasted PEM text or base64 of the .p8 file."""
    text = (raw or "").replace("\r", "").replace("﻿", "").strip()
    if not text:
        raise AscError("Der API-Schlüssel ist leer")
    if not PEM_RE.search(text):
        compact = re.sub(r"\s+", "", text)
        try:
            decoded = base64.b64decode(compact + "=" * (-len(compact) % 4), validate=True)
        except ValueError as error:
            raise AscError("Der API-Schlüssel ist weder .p8-Text noch Base64") from error
        if b"BEGIN" in decoded:
            text = decoded.decode("utf-8", "replace")
        elif decoded[:1] == b"\x30":
            # Only the base64 body was pasted (without BEGIN/END lines): it is the PKCS#8 key itself.
            text = "-----BEGIN PRIVATE KEY-----\n" + base64.b64encode(decoded).decode() + "\n-----END PRIVATE KEY-----"
        else:
            raise AscError("Der API-Schlüssel ist weder .p8-Text noch Base64")
    match = PEM_RE.search(text)
    if not match:
        raise AscError("Im API-Schlüssel fehlt „BEGIN PRIVATE KEY“ … „END PRIVATE KEY“")
    label = re.sub(r"\s+", " ", match.group(1)).strip()
    body = re.sub(r"\s+", "", match.group(2))
    try:
        der = base64.b64decode(body, validate=True)
    except ValueError as error:
        raise AscError("Der API-Schlüssel enthält ungültige Zeichen") from error
    if not der or der[:1] != b"\x30":
        raise AscError("Der API-Schlüssel ist beschädigt")
    body = base64.b64encode(der).decode()
    lines = [body[i:i + 64] for i in range(0, len(body), 64)]
    return f"-----BEGIN {label}-----\n" + "\n".join(lines) + f"\n-----END {label}-----\n"


def key_from_env(env=os.environ):
    raw = env.get("ASC_KEY_P8", "").strip() or env.get("ASC_KEY_BASE64", "").strip()
    if not raw:
        raise AscError("Weder ASC_KEY_P8 noch ASC_KEY_BASE64 ist gesetzt")
    return normalize_p8(raw)


def write_key(pem, path):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(pem)
    os.chmod(path, 0o600)
    openssl = shutil.which(OPENSSL)
    if openssl:
        proc = subprocess.run([openssl, "pkey", "-in", path, "-noout"], capture_output=True)
        if proc.returncode != 0:
            raise AscError("openssl kann den API-Schlüssel nicht lesen – bitte die .p8-Datei vollständig einfügen")


# ---------------------------------------------------------------- JWT (ES256)

def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _der_length(der, i):
    first = der[i]
    if first < 0x80:
        return first, i + 1
    count = first & 0x7F
    if count == 0 or count > 2:
        raise AscError("ungültige DER-Länge")
    return int.from_bytes(der[i + 1:i + 1 + count], "big"), i + 1 + count


def der_to_raw_signature(der, size=32):
    """ECDSA signature: DER SEQUENCE { INTEGER r, INTEGER s } (openssl) → r || s, as JWS ES256 wants it."""
    if len(der) < 8 or der[0] != 0x30:
        raise AscError("unerwartete Signatur von openssl")
    length, i = _der_length(der, 1)
    if i + length != len(der):
        raise AscError("unerwartete Signaturlänge")
    out = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise AscError("unerwartete Signatur von openssl")
        n, i = _der_length(der, i + 1)
        value = der[i:i + n].lstrip(b"\x00")
        i += n
        if len(value) > size:
            raise AscError("Signaturwert zu lang")
        out += value.rjust(size, b"\x00")
    if i != len(der):
        raise AscError("unerwartete Daten nach der Signatur")
    return out


def raw_to_der_signature(raw):
    """r || s → DER (for verifying with `openssl dgst -verify` in tests)."""
    def integer(b):
        b = b.lstrip(b"\x00") or b"\x00"
        if b[0] & 0x80:
            b = b"\x00" + b
        return b"\x02" + bytes([len(b)]) + b
    half = len(raw) // 2
    body = integer(raw[:half]) + integer(raw[half:])
    return b"\x30" + bytes([len(body)]) + body


def make_token(key_path, key_id, issuer_id, now=None, lifetime=TOKEN_LIFETIME, openssl=OPENSSL):
    if not key_id or not issuer_id:
        raise AscError("ASC_KEY_ID und ASC_ISSUER_ID müssen gesetzt sein")
    now = int(time.time() if now is None else now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {"iss": issuer_id, "iat": now, "exp": now + lifetime, "aud": "appstoreconnect-v1"}
    signing_input = (b64url(json.dumps(header, separators=(",", ":")).encode()) + "."
                     + b64url(json.dumps(payload, separators=(",", ":")).encode()))
    proc = subprocess.run([openssl, "dgst", "-sha256", "-sign", key_path], input=signing_input.encode(),
                          capture_output=True)
    if proc.returncode != 0 or not proc.stdout:
        raise AscError("openssl konnte das Token nicht signieren (ist der Schlüssel ein EC-Schlüssel aus App Store Connect?)")
    return signing_input + "." + b64url(der_to_raw_signature(proc.stdout))


# ---------------------------------------------------------------- HTTP

def open_url(request, timeout):
    """urlopen, also with a Python that came without root certificates (macOS keeps a list of its own)."""
    context = ssl.create_default_context()
    if os.path.exists("/etc/ssl/cert.pem"):
        context.load_verify_locations("/etc/ssl/cert.pem")
    return urllib.request.urlopen(request, timeout=timeout, context=context)


class Client:
    """Minimal JSON:API client. `opener(request, timeout)` is injectable for tests; secrets are redacted in errors."""

    def __init__(self, token_factory, opener=None, base=API, redact=()):
        self.token_factory = token_factory
        self.opener = opener or open_url
        self.base = base
        self.redact = [r for r in redact if r]
        self._token = None
        self._token_at = 0.0

    def _auth(self):
        if self._token is None or time.time() - self._token_at > TOKEN_LIFETIME - 120:
            self._token = self.token_factory()
            self._token_at = time.time()
        return self._token

    def scrub(self, text):
        for secret in self.redact:
            text = re.sub(re.escape(secret), "<…>", text, flags=re.I)
        return EMAIL_RE.sub("<…>", text)

    def request(self, method, path, body=None, query=None):
        url = path if path.startswith("https://") else self.base + path
        if query:
            url += ("&" if "?" in url else "?") + urllib.parse.urlencode(query, safe="[],")
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", "Bearer " + self._auth())
        req.add_header("Accept", "application/json")
        if data is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with self.opener(req, timeout=60) as resp:
                raw = resp.read()
                return resp.status, (json.loads(raw) if raw else {})
        except urllib.error.HTTPError as error:
            raw = error.read() or b""
            try:
                payload = json.loads(raw)
            except ValueError:
                payload = {}
            return error.code, payload
        except urllib.error.URLError as error:
            raise AscError(f"App Store Connect nicht erreichbar ({error.reason})") from error

    def fail(self, what, status, payload):
        details, codes = [], set()
        for err in (payload or {}).get("errors", [])[:3]:
            details.append(" – ".join(str(x) for x in (err.get("title"), err.get("detail")) if x))
            codes.add(str(err.get("code") or ""))
        hint = ""
        if status == 401:
            hint = " (Schlüssel-ID, Issuer-ID oder Schlüssel passen nicht zusammen)"
        elif any("AGREEMENT" in code for code in codes):
            hint = " (in App Store Connect wartet eine Vereinbarung auf deine Zustimmung)"
        elif status == 403:
            hint = " (der API-Schlüssel braucht die Rolle „Admin“)"
        raise AscError(self.scrub(f"{what}: HTTP {status}{hint}" + (": " + "; ".join(details) if details else "")), status, codes)

    def get_all(self, path, query=None):
        items = []
        status, payload = self.request("GET", path, query=query)
        while True:
            if status != 200:
                self.fail(f"GET {path}", status, payload)
            items.extend(payload.get("data", []))
            nxt = (payload.get("links") or {}).get("next")
            if not nxt:
                return items
            status, payload = self.request("GET", nxt)


def client_from_env(env=os.environ, opener=None, redact=()):
    key_path = env.get("ASC_KEY_PATH", "")
    if not key_path or not os.path.isfile(key_path):
        raise AscError("ASC_KEY_PATH fehlt – zuerst `asc_api.py key --out …` ausführen")
    key_id, issuer = env.get("ASC_KEY_ID", "").strip(), env.get("ASC_ISSUER_ID", "").strip()
    known = [value for value in (key_id, issuer, env.get("APPLE_TEAM_ID", "").strip()) if len(value) > 3]
    return Client(lambda: make_token(key_path, key_id, issuer), opener=opener, redact=[*redact, *known])


# ---------------------------------------------------------------- devices

def normalize_udid(value):
    udid = (value or "").strip().replace(" ", "")
    if not UDID_RE.match(udid):
        raise AscError("Das ist keine gültige UDID (8 Hex-Zeichen, Bindestrich, 16 Hex-Zeichen – oder bei älteren iPhones 40 Hex-Zeichen)")
    return udid.upper()


def normalize_name(value):
    name = re.sub(r"\s+", " ", (value or "").strip()) or "iPhone"
    if not DEVICE_NAME_RE.match(name):
        raise AscError("Gerätename: höchstens 50 Zeichen, ohne < > \" \\")
    return name


def ios_devices(client):
    return client.get_all("/v1/devices", {"filter[platform]": "IOS", "limit": "200"})


def register_device(client, udid, name):
    """Returns "created", "enabled" or "exists"."""
    udid = normalize_udid(udid)
    name = normalize_name(name)
    for device in ios_devices(client):
        attrs = device.get("attributes", {})
        if str(attrs.get("udid", "")).upper() != udid:
            continue
        if attrs.get("status") == "ENABLED":
            return "exists"
        body = {"data": {"type": "devices", "id": device["id"], "attributes": {"status": "ENABLED", "name": name}}}
        status, payload = client.request("PATCH", f"/v1/devices/{device['id']}", body)
        if status != 200:
            client.fail("Gerät aktivieren", status, payload)
        return "enabled"
    body = {"data": {"type": "devices", "attributes": {"name": name, "platform": "IOS", "udid": udid}}}
    status, payload = client.request("POST", "/v1/devices", body)
    if status == 409 and any(str(d.get("attributes", {}).get("udid", "")).upper() == udid for d in ios_devices(client)):
        # Registered meanwhile – Apple answers 409 ENTITY_ERROR. Any other 409 (e.g. the yearly device limit) fails.
        return "exists"
    if status != 201:
        client.fail("Gerät registrieren", status, payload)
    return "created"


def enabled_udids(client):
    return {str(d.get("attributes", {}).get("udid", "")).upper()
            for d in ios_devices(client) if d.get("attributes", {}).get("status") == "ENABLED"}


# ---------------------------------------------------------------- ad-hoc profiles

# An installed ad-hoc app stops launching when its profile expires – each release renews profiles this close to it.
RENEW_BEFORE = datetime.timedelta(days=30)


def expires_soon(value, now=None):
    """True when an ISO 8601 expirationDate lies within RENEW_BEFORE (unknown or unreadable dates: False)."""
    if not isinstance(value, str) or not value:
        return False
    try:
        # Apple writes "2027-10-09T12:34:56.000+0000"; older Pythons want "+00:00".
        text = re.sub(r"([+-]\d{2})(\d{2})$", r"\1:\2", value.strip().replace("Z", "+00:00"))
        expires = datetime.datetime.fromisoformat(text)
    except ValueError:
        return False
    if expires.tzinfo is None:
        expires = expires.replace(tzinfo=datetime.timezone.utc)
    now = now or datetime.datetime.now(datetime.timezone.utc)
    return expires - now < RENEW_BEFORE


def refresh_adhoc(client, bundle_ids, now=None):
    """Deletes stale IOS_APP_ADHOC profiles of the given bundle ids (a registered iPhone missing, a disabled one still
    listed, not active, or expiring within 30 days). Returns a list of (bundle id, action) lines."""
    wanted = enabled_udids(client)
    report = []
    for identifier in bundle_ids:
        matches = [b for b in client.get_all("/v1/bundleIds", {"filter[identifier]": identifier, "limit": "200"})
                   if b.get("attributes", {}).get("identifier") == identifier]
        if not matches:
            report.append((identifier, "noch nicht registriert – der Export legt die App-ID an"))
            continue
        for bundle in matches:
            profiles = [p for p in client.get_all(f"/v1/bundleIds/{bundle['id']}/profiles", {"limit": "200"})
                        if p.get("attributes", {}).get("profileType") == "IOS_APP_ADHOC"]
            if not profiles:
                report.append((identifier, "kein Ad-hoc-Profil – der Export erstellt eines"))
            for profile in profiles:
                attrs = profile.get("attributes", {})
                devices = {str(d.get("attributes", {}).get("udid", "")).upper()
                           for d in client.get_all(f"/v1/profiles/{profile['id']}/devices", {"limit": "200"})}
                missing = len(wanted - devices)
                # A disabled (removed) iPhone must leave the published .ipa with the next release: its UDID is in it.
                extra = len(devices - wanted)
                expiring = expires_soon(attrs.get("expirationDate"), now)
                if attrs.get("profileState") == "ACTIVE" and missing == 0 and extra == 0 and not expiring:
                    report.append((identifier, f"Ad-hoc-Profil aktuell ({len(devices)} Geräte)"))
                    continue
                status, payload = client.request("DELETE", f"/v1/profiles/{profile['id']}")
                if status not in (200, 204):
                    client.fail("Veraltetes Ad-hoc-Profil löschen", status, payload)
                reason = (f"{missing} Gerät(e) fehlten" if missing
                          else f"{extra} deaktivierte(s) Gerät(e) enthalten" if extra
                          else "Profil ungültig" if attrs.get("profileState") != "ACTIVE" else "Profil läuft bald ab")
                report.append((identifier, f"veraltetes Ad-hoc-Profil gelöscht ({reason}) – der Export erstellt es neu"))
    return report


# ---------------------------------------------------------------- .ipa inspection

def parse_mobileprovision(data):
    start = data.find(b"<?xml")
    end = data.rfind(b"</plist>")
    if start < 0 or end < 0:
        raise AscError("embedded.mobileprovision enthält keine Property-List")
    return plistlib.loads(data[start:end + len(b"</plist>")])


def ipa_profiles(ipa_path):
    """{bundle path inside the .ipa: profile dict} for the app and every extension."""
    out = {}
    with zipfile.ZipFile(ipa_path) as zf:
        for name in zf.namelist():
            if name.endswith("/embedded.mobileprovision"):
                out[name[: -len("/embedded.mobileprovision")]] = parse_mobileprovision(zf.read(name))
    return out


def check_ipa(ipa_path, wanted=None):
    """Returns (lines, ok). `wanted` = enabled UDIDs of the team (None = unknown)."""
    profiles = ipa_profiles(ipa_path)
    if not profiles:
        return ["Die .ipa enthält kein Provisioning-Profil"], False
    lines, ok = [], True
    for path, profile in sorted(profiles.items()):
        name = path.split("/")[-1]
        devices = {str(u).upper() for u in profile.get("ProvisionedDevices", [])}
        if not devices or profile.get("ProvisionsAllDevices"):
            lines.append(f"{name}: kein Ad-hoc-Profil (keine Geräteliste)")
            ok = False
            continue
        if (profile.get("Entitlements") or {}).get("get-task-allow"):
            lines.append(f"{name}: Entwicklungsprofil statt Ad-hoc")
            ok = False
        line = f"{name}: {len(devices)} Gerät(e) im Profil"
        if wanted is not None:
            missing = len(set(wanted) - devices)
            line += f", {missing} registrierte(s) iPhone(s) fehlen" if missing else ", alle registrierten iPhones enthalten"
            ok = ok and missing == 0
        lines.append(line)
    return lines, ok


# ---------------------------------------------------------------- App Store / TestFlight

def app_id(client, bundle_id):
    """The id of the app record with exactly this bundle id, or None (Apple's filter also finds longer ones)."""
    for app in client.get_all("/v1/apps", {"filter[bundleId]": bundle_id, "fields[apps]": "bundleId", "limit": "200"}):
        if app.get("attributes", {}).get("bundleId") == bundle_id:
            return app["id"]
    return None


def bundle_id_resource(client, identifier):
    """The App ID with exactly this identifier, or None."""
    for item in client.get_all("/v1/bundleIds", {"filter[identifier]": identifier, "limit": "200"}):
        if item.get("attributes", {}).get("identifier") == identifier:
            return item
    return None


def capabilities(client, bundle):
    """{"APP_GROUPS", …} of an App ID. Which groups are assigned is not in the API – only a profile tells. (Apple refuses `limit` here,
    although its reference lists it.)"""
    items = client.get_all(f"/v1/bundleIds/{bundle['id']}/bundleIdCapabilities")
    return {item.get("attributes", {}).get("capabilityType") for item in items}


def build_number(text):
    """The number of a CFBundleVersion („1001“, or the first part of „1001.2“); 0 when it is none."""
    match = re.match(r"\d+", str(text or ""))
    return int(match.group(0)) if match else 0


def highest_build(client, app):
    """The highest build number App Store Connect has seen for the app. `buildUploads` also lists the ones Apple refused: their numbers are
    used up, but they are no builds."""
    builds = client.get_all("/v1/builds", {"filter[app]": app, "fields[builds]": "version", "limit": "200"})
    uploads = client.get_all(f"/v1/apps/{app}/buildUploads", {"fields[buildUploads]": "cfBundleVersion", "limit": "200"})
    return max([0] + [build_number(b.get("attributes", {}).get("version")) for b in builds]
               + [build_number(u.get("attributes", {}).get("cfBundleVersion")) for u in uploads])


def related(payload):
    """{(type, id): resource} of the resources a JSON:API answer brings along."""
    return {(item["type"], item["id"]): item for item in payload.get("included", [])}


def find_builds(client, app, version=None, build=None, limit=5):
    """The newest builds as dictionaries: id, version, build, state, audience, internal (InternalBetaState), expired, store (the state of the
    App Store version it belongs to, or None)."""
    query = {"filter[app]": app, "sort": "-uploadedDate", "limit": str(limit), "include": "preReleaseVersion,buildBetaDetail,appStoreVersion",
             "fields[builds]": "version,uploadedDate,processingState,buildAudienceType,expired,preReleaseVersion,buildBetaDetail,appStoreVersion",
             "fields[preReleaseVersions]": "version", "fields[buildBetaDetails]": "internalBuildState",
             "fields[appStoreVersions]": "appVersionState"}
    if version:
        query["filter[preReleaseVersion.version]"] = version
    if build:
        query["filter[version]"] = build
    status, payload = client.request("GET", "/v1/builds", query=query)
    if status != 200:
        client.fail("Builds abfragen", status, payload)
    known, found = related(payload), []
    for item in payload.get("data", []):
        def linked(name):
            data = (item.get("relationships", {}).get(name) or {}).get("data")
            return known.get((data["type"], data["id"]), {}).get("attributes", {}) if data else None
        attrs, store = item.get("attributes", {}), linked("appStoreVersion")
        found.append({"id": item["id"], "version": (linked("preReleaseVersion") or {}).get("version", "?"), "build": attrs.get("version", "?"),
                      "state": attrs.get("processingState", "?"), "audience": attrs.get("buildAudienceType"),
                      "internal": (linked("buildBetaDetail") or {}).get("internalBuildState"), "expired": bool(attrs.get("expired")),
                      "store": None if store is None else store.get("appVersionState", "?")})
    return found


def upload_problems(client, app, build):
    """(state, [lines]) of the upload with this build number: what Apple would write in its e-mail. State None: Apple knows no such upload."""
    status, payload = client.request("GET", f"/v1/apps/{app}/buildUploads", query={
        "filter[cfBundleVersion]": build, "fields[buildUploads]": "cfBundleVersion,state,uploadedDate", "limit": "5"})
    if status != 200:
        client.fail("Uploads abfragen", status, payload)
    state, lines = None, []
    for item in payload.get("data", []):
        detail = item.get("attributes", {}).get("state") or {}
        state = detail.get("state") or state
        for kind, label in (("errors", "Fehler"), ("warnings", "Hinweis"), ("infos", "Info")):
            for entry in detail.get(kind) or []:
                lines.append(client.scrub(f"{label} von Apple, {entry.get('code', '')}: {entry.get('description', '')}".strip()))
    return state, lines


def internal_groups(client, app):
    """[{id, all_builds, testers: {state: count}}] – neither the name of the group nor anything about the testers but how far they are."""
    groups = client.get_all("/v1/betaGroups", {"filter[app]": app, "filter[isInternalGroup]": "true",
                                               "fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds", "limit": "200"})
    found = []
    for group in groups:
        testers = {}
        for tester in client.get_all(f"/v1/betaGroups/{group['id']}/betaTesters", {"fields[betaTesters]": "state", "limit": "200"}):
            state = tester.get("attributes", {}).get("state") or "?"
            testers[state] = testers.get(state, 0) + 1
        found.append({"id": group["id"], "all_builds": bool(group.get("attributes", {}).get("hasAccessToAllBuilds")), "testers": testers})
    return found


BUILD_STATES = {"PROCESSING": "Apple verarbeitet ihn noch", "VALID": "verarbeitet", "INVALID": "von Apple abgelehnt", "FAILED": "von Apple abgelehnt"}
INTERNAL_STATES = {
    "PROCESSING": "noch nicht bereit", "PROCESSING_EXCEPTION": "Fehler bei Apple", "MISSING_EXPORT_COMPLIANCE": "Angabe zur Verschlüsselung fehlt",
    "READY_FOR_BETA_TESTING": "bereit, aber keiner internen Gruppe zugeteilt", "IN_BETA_TESTING": "bei den internen Testern",
    "EXPIRED": "abgelaufen", "IN_EXPORT_COMPLIANCE_REVIEW": "Prüfung der Verschlüsselung läuft"}
TESTER_STATES = {"NOT_INVITED": "noch nicht eingeladen", "INVITED": "eingeladen", "ACCEPTED": "Einladung angenommen", "INSTALLED": "installiert",
                 "REVOKED": "entfernt"}


def describe_build(build):
    parts = [f"{build['version']} ({build['build']})", BUILD_STATES.get(build["state"], build["state"])]
    if build["state"] == "VALID":
        parts.append(INTERNAL_STATES.get(build["internal"], str(build["internal"])))
        if build["audience"] == "INTERNAL_ONLY":
            parts.append("nur für interne Tester")
    return " · ".join(parts)


def describe_groups(groups):
    if not groups:
        return "Interne Testergruppe: noch keine"
    lines = []
    for group in groups:
        testers = ", ".join(f"{count} {TESTER_STATES.get(state, state)}" for state, count in sorted(group["testers"].items())) or "noch niemand darin"
        lines.append(f"Interne Testergruppe: {testers} · " + ("bekommt jeden Build von selbst" if group["all_builds"] else "Builds werden einzeln zugeteilt"))
    return "\n".join(lines)


def assign_build(client, groups, build):
    """Gives a build to the internal groups that do not get every build by themselves (those refuse an assignment)."""
    for group in groups:
        if not group["all_builds"]:
            status, payload = client.request("POST", f"/v1/betaGroups/{group['id']}/relationships/builds",
                                             {"data": [{"type": "builds", "id": build["id"]}]})
            if status not in (204, 409):   # 409: it is already there
                client.fail("Build der internen Testergruppe zuteilen", status, payload)


def wait_for_build(client, app, version, build, seconds, say, assign=None, sleep=time.sleep, clock=time.monotonic, pause=30, settle=900):
    """Polls until the internal testers have the build, or until it is clear that they will not. Returns the build (or None: never seen) and
    says every change once. Apple hands a processed build to the groups a little later (the first one after half a minute), so „ready, but
    in no group“ only counts after `settle` seconds. `assign(build)` is called once when it is ready."""
    deadline, last = clock() + seconds, None
    while True:
        found = find_builds(client, app, version, build, limit=1)
        current = found[0] if found else None
        line = describe_build(current) if current else f"{version} ({build}) · Apple hat ihn noch nicht in der Liste"
        if line != last:
            say(line)
            last = line
        if current and current["state"] in ("INVALID", "FAILED"):
            return current
        if current and current["state"] == "VALID" and current["internal"] not in (None, "PROCESSING"):
            if current["internal"] != "READY_FOR_BETA_TESTING":
                return current
            if assign:
                assign(current)
                assign = None
            deadline, settle = min(deadline, clock() + settle), float("inf")
        if not current and upload_problems(client, app, build)[0] == "FAILED":
            return None
        if clock() >= deadline:
            return current
        sleep(pause)


def testflight(client, app, version=None, build=None, wait=0, assign=False, say=print):
    """Prints the internal groups and the builds; returns the exit code described at the top."""
    groups = internal_groups(client, app)
    say(describe_groups(groups))
    if not build:
        builds = find_builds(client, app, version)
        for item in builds:
            say(describe_build(item))
        if not builds:
            say("Noch kein Build in App Store Connect")
        return 0
    current = wait_for_build(client, app, version, build, wait, say, (lambda ready: assign_build(client, groups, ready)) if assign else None)
    state, lines = upload_problems(client, app, build)
    for line in lines:
        say(line)
    if current is None:
        return 5 if state == "FAILED" else 4
    if current["state"] in ("INVALID", "FAILED"):
        return 5
    if current["state"] != "VALID" or current["internal"] in (None, "PROCESSING"):
        return 4
    return 0 if current["internal"] == "IN_BETA_TESTING" else 6


# ---------------------------------------------------------------- CLI

def device_from_args(args):
    """(raw UDID, name) from the event payload or the environment; --name wins over inputs.name."""
    if args.event:
        with open(args.event, encoding="utf-8") as f:
            inputs = json.load(f).get("inputs") or {}
        return str(inputs.get("udid") or ""), args.name or str(inputs.get("name") or "")
    return os.environ.get(args.udid_env or "", ""), args.name or ""


def main(argv=None, opener=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p_key = sub.add_parser("key")
    p_key.add_argument("--out", required=True)
    p_reg = sub.add_parser("register-device")
    src = p_reg.add_mutually_exclusive_group(required=True)
    src.add_argument("--event", help="workflow_dispatch event payload (GITHUB_EVENT_PATH)")
    src.add_argument("--udid-env", help="name of the environment variable holding the UDID")
    p_reg.add_argument("--name", help="device name (default: inputs.name of the event, else iPhone)")
    p_ref = sub.add_parser("refresh-adhoc")
    p_ref.add_argument("--bundle-id", action="append", required=True)
    sub.add_parser("devices")
    p_chk = sub.add_parser("check-ipa")
    p_chk.add_argument("ipa")
    p_chk.add_argument("--offline", action="store_true", help="do not ask the API for the registered devices")
    p_app = sub.add_parser("app-id")
    p_app.add_argument("--bundle-id", required=True)
    p_bid = sub.add_parser("check-bundle-id")
    p_bid.add_argument("--bundle-id", required=True)
    p_bid.add_argument("--capability", action="append", default=[])
    p_next = sub.add_parser("next-build")
    p_next.add_argument("--app", required=True)
    p_next.add_argument("--at-least", type=int, default=1)
    p_tf = sub.add_parser("testflight")
    p_tf.add_argument("--app", required=True)
    p_tf.add_argument("--version")
    p_tf.add_argument("--build")
    p_tf.add_argument("--wait", type=int, default=0, metavar="SECONDS")
    p_tf.add_argument("--assign", action="store_true")
    args = parser.parse_args(argv)

    try:
        if args.command == "key":
            write_key(key_from_env(), args.out)
            print("API-Schlüssel gelesen.")
            return 0
        if args.command == "register-device":
            raw, raw_name = device_from_args(args)
            udid = normalize_udid(raw)
            name = normalize_name(raw_name)
            client = client_from_env(opener=opener, redact=(raw.strip(), udid, name))
            result = register_device(client, udid, name)
            print({"created": "iPhone registriert.",
                   "enabled": "iPhone war deaktiviert und ist wieder aktiv.",
                   "exists": "iPhone war schon registriert – nichts zu tun."}[result])
            return 0
        if args.command == "refresh-adhoc":
            client = client_from_env(opener=opener)
            for identifier, action in refresh_adhoc(client, args.bundle_id):
                print(f"{identifier}: {action}")
            return 0
        if args.command == "devices":
            print(len(enabled_udids(client_from_env(opener=opener))))
            return 0
        if args.command == "check-ipa":
            wanted = None
            if not args.offline:
                try:
                    wanted = enabled_udids(client_from_env(opener=opener))
                except AscError as error:
                    notice("warning", f"Registrierte Geräte nicht abrufbar: {error}")
            lines, ok = check_ipa(args.ipa, wanted)
            for line in lines:
                print(line)
            if wanted is not None:
                print(f"Registrierte, aktive iPhones im Team: {len(wanted)}")
            return 0 if ok else 2
        if args.command == "app-id":
            found = app_id(client_from_env(opener=opener), args.bundle_id)
            if not found:
                notice("error", f"In App Store Connect gibt es keine App mit der Bundle-ID {args.bundle_id}")
                return 3
            print(found)
            return 0
        if args.command == "check-bundle-id":
            client = client_from_env(opener=opener)
            bundle = bundle_id_resource(client, args.bundle_id)
            if not bundle:
                notice("error", f"Die App-ID {args.bundle_id} gibt es im Entwicklerportal nicht")
                return 3
            missing = sorted(set(args.capability) - capabilities(client, bundle))
            print(f"App-ID {args.bundle_id}: vorhanden" + (f", es fehlt: {', '.join(missing)}" if missing else f", mit {', '.join(args.capability)}" if args.capability else ""))
            return 3 if missing else 0
        if args.command == "next-build":
            print(max(highest_build(client_from_env(opener=opener), args.app) + 1, args.at_least))
            return 0
        if args.command == "testflight":
            return testflight(client_from_env(opener=opener), args.app, args.version, args.build, args.wait, args.assign,
                              say=lambda line: print(line, flush=True))
    except AscError as error:
        notice("error", str(error))
        return 1
    return 1


if __name__ == "__main__":
    sys.exit(main())
