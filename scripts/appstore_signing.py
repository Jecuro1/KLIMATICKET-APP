#!/usr/bin/env python3
"""What one App Store build is signed with (.github/workflows/appstore.yml, docs/APP_STORE_PLAN.md T7): an Apple Distribution certificate
and an App Store profile each for the app and the widget extension, made for this run through the App Store Connect API.

  create --dir DIR --label BUILD.ATTEMPT [--app APP] [--keychain]
      The certificate and the two profiles. DIR/state.json names each of them from the moment it exists, so `drop` finds them when a later
      step fails. --app: when Apple's limit of three certificates is reached, the one an earlier run needs least makes room (`replaceable`).
      --keychain (macOS) also makes them usable for xcodebuild: a keychain of its own, the profiles where Xcode looks for
      them, and KB_APP_PROFILE, KB_WIDGET_PROFILE, KB_KEYCHAIN and KB_TEAM in $GITHUB_ENV.
  drop --dir DIR [--unless-uploaded APP BUILD]
      Deletes the profiles and revokes the certificate named in DIR/state.json, and nothing else in the account. --unless-uploaded, for a
      run whose upload failed: keeps them when the build shows up in App Store Connect after all (three minutes to be sure).
  probe --dir DIR --label TEXT
      `create` and `drop` in one, on Linux: may the API key sign, and do both App IDs have the App Group? (No API call says which groups
      an App ID has, only a profile does.)
  overview --dir DIR
      How many distribution certificates there are and which builds they belong to. Changes nothing.

`drop` is for a run that uploaded nothing. The certificate of an uploaded build stays: "Builds already uploaded to App Store Connect but
not yet submitted for App Review may be marked as Invalid Binary if they were signed with a revoked certificate"
(https://developer.apple.com/support/certificates/), and an Apple engineer says in the forums that TestFlight then no longer installs them.
It cannot be misused: its private key was made on the runner, never left it and is gone with it. So a build that is replaced by newer ones
keeps its certificate, too, until Apple refuses a fourth one – only then the oldest of ours goes, and Apple tells the owner by e-mail.

The repository is PUBLIC: the certificate carries the name of the account holder and the Team ID. Both are only written to DIR/redact.json
(for scripts/appstore_hints.py) and as ::add-mask:: to the runner. Environment: as in scripts/asc_api.py."""
import argparse
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_api  # noqa: E402
from asc_api import AscError  # noqa: E402

APP_GROUP = "group.com.knitelarlberg.klimabilanz"
# (short name, bundle id, the variable project.yml takes the profile from)
TARGETS = (("app", "com.knitelarlberg.klimabilanz", "KB_APP_PROFILE"),
           ("widget", "com.knitelarlberg.klimabilanz.widgets", "KB_WIDGET_PROFILE"))
# Every profile starts with this: that is how a later run (and the owner, in the portal) knows what came from here.
PROFILE_PREFIX = "KlimaBilanz CI"
OURS = re.compile(re.escape(PROFILE_PREFIX) + r" (?:(\d+)\.\d+|Probe [\d.]+) \w+")
PROFILE_FOLDERS = ("~/Library/Developer/Xcode/UserData/Provisioning Profiles", "~/Library/MobileDevice/Provisioning Profiles")
LIMIT = 3   # distribution certificates per team, as Apple refuses a fourth
INTERMEDIATE = "https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer"
PORTAL = "developer.apple.com/account › Certificates, Identifiers & Profiles › Identifiers"


class Workspace:
    """DIR: private files of the run (0700) and state.json."""

    def __init__(self, path):
        self.path = path
        os.makedirs(path, mode=0o700, exist_ok=True)
        os.chmod(path, 0o700)
        self.state = {}
        if os.path.exists(self.file("state.json")):
            with open(self.file("state.json"), encoding="utf-8") as f:
                self.state = json.load(f)

    def file(self, name):
        return os.path.join(self.path, name)

    def write(self, name, data):
        fd = os.open(self.file(name), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        return self.file(name)

    def save(self):
        self.write("state.json", json.dumps(self.state, indent=1).encode())


def run(*command, what, env=None, timeout=180):
    """Runs a tool and returns its output. An error names what was tried, never the arguments (one of them can be a password)."""
    try:
        done = subprocess.run(command, capture_output=True, encoding="utf-8", errors="replace", timeout=timeout,
                              env={**os.environ, **(env or {})})
    except subprocess.TimeoutExpired as error:
        raise AscError(f"{what}: keine Antwort nach {timeout} s") from error
    if done.returncode:
        raise AscError(f"{what}: {command[0]} endet mit {done.returncode}: {(done.stderr or done.stdout).strip()[-400:]}")
    return done.stdout


def hide(workspace, client, values):
    """The values never show up in the log of the job, and appstore_hints.py takes them out of what it prints."""
    known = set(workspace.state.get("hidden", ()))
    for value in values:
        value = str(value or "").strip()
        if len(value) < 4 or value in known:
            continue
        known.add(value)
        client.redact.append(value)
        if os.environ.get("GITHUB_ACTIONS") == "true":
            print("::add-mask::" + value.replace("%", "%25"), flush=True)
    workspace.state["hidden"] = sorted(known)
    workspace.write("redact.json", json.dumps(sorted(known), ensure_ascii=False).encode())


def subject_values(text):
    """The values of `openssl x509 -subject -nameopt multiline`: name, organisation, Team ID (without the country)."""
    found = []
    for line in text.splitlines():
        name, separator, value = line.partition("=")
        if separator and name.strip() not in ("countryName", "subject"):
            found.append(value.strip())
            # "Apple Distribution: First Last (TEAMID)": the parts on their own, too.
            found += re.findall(r": (.+?) \(", value) + re.findall(r"\((\w{10})\)", value)
    return found


# ---------------------------------------------------------------- certificate and profiles

def create_certificate(client, workspace, app=None):
    key, csr = workspace.file("key.pem"), workspace.file("csr.pem")
    run(asc_api.OPENSSL, "req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", csr,
        "-subj", "/CN=KlimaBilanz CI/C=AT", what="Schlüssel für das Zertifikat")
    os.chmod(key, 0o600)
    with open(csr, encoding="ascii") as f:
        request = f.read()
    body = {"data": {"type": "certificates", "attributes": {"certificateType": "DISTRIBUTION", "csrContent": request}}}
    status, payload = client.request("POST", "/v1/certificates", body)
    if limit_reached(client, status, payload) and app and make_room(client, app):
        status, payload = client.request("POST", "/v1/certificates", body)
    if limit_reached(client, status, payload):
        raise AscError(f"Apple stellt kein weiteres Verteilungszertifikat aus, es gibt schon {certificate_count(client)} (Grenze: {LIMIT}). "
                       "Im Entwicklerportal unter Certificates ein altes „Apple Distribution“ widerrufen, dann neu starten.", status)
    if status != 201:
        client.fail("Verteilungszertifikat anlegen", status, payload)
    workspace.state["certificate"] = payload["data"]["id"]
    workspace.save()
    attributes = payload["data"].get("attributes", {})
    hide(workspace, client, [attributes.get("name"), attributes.get("displayName")])
    der = workspace.write("certificate.cer", base64.b64decode(attributes["certificateContent"]))
    hide(workspace, client, subject_values(run(asc_api.OPENSSL, "x509", "-inform", "der", "-in", der, "-noout", "-subject",
                                               "-nameopt", "multiline,utf8,-esc_msb", what="Zertifikat lesen")))
    run(asc_api.OPENSSL, "x509", "-inform", "der", "-in", der, "-out", workspace.file("certificate.pem"), what="Zertifikat umwandeln")
    workspace.save()


def limit_reached(client, status, payload):
    """Apple says „You already have a current Distribution certificate …“, and a 409 for other reasons, too. The count speaks for itself."""
    return status == 409 and ("already have a current" in json.dumps(payload) or certificate_count(client) >= LIMIT)


def certificate_count(client):
    return len(client.get_all("/v1/certificates", {"filter[certificateType]": "DISTRIBUTION,IOS_DISTRIBUTION",
                                                   "fields[certificates]": "certificateType", "limit": "200"}))


def create_profile(client, workspace, kind, bundle_id, label):
    """Creates the App Store profile of a target and returns it as a dictionary."""
    bundle = asc_api.bundle_id_resource(client, bundle_id)
    if not bundle:
        raise AscError(f"Die App-ID {bundle_id} gibt es im Entwicklerportal nicht")
    name = f"{PROFILE_PREFIX} {label} {kind}"
    status, payload = client.request("POST", "/v1/profiles", {"data": {
        "type": "profiles", "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle["id"]}},
                          "certificates": {"data": [{"type": "certificates", "id": workspace.state["certificate"]}]}}}})
    if status != 201:
        client.fail(f"App-Store-Profil für {bundle_id} anlegen", status, payload)
    data = payload["data"]
    workspace.state.setdefault("profiles", {})[kind] = {"id": data["id"], "name": name}
    workspace.save()
    content = base64.b64decode(data["attributes"]["profileContent"])
    workspace.write(f"{kind}.mobileprovision", content)
    profile = asc_api.parse_mobileprovision(content)
    hide(workspace, client, [profile.get("TeamName")] + list(profile.get("TeamIdentifier") or []))
    workspace.state["profiles"][kind]["uuid"] = profile.get("UUID")
    workspace.save()
    return profile


def group_hint(bundle_id):
    return (f"Der App-ID {bundle_id} ist die App-Gruppe {APP_GROUP} nicht zugewiesen. So geht es: {PORTAL} › {bundle_id} öffnen › bei "
            "„App Groups“ auf Configure (oder Edit) › Häkchen bei der Gruppe › Continue › Save › Confirm. Danach hier neu starten.")


def profile_problems(profile, bundle_id):
    """What would make a build with this profile useless, as sentences for the owner."""
    entitlements = profile.get("Entitlements") or {}
    if not str(entitlements.get("application-identifier", "")).endswith("." + bundle_id):
        return [f"Das Profil gehört nicht zu {bundle_id}"]
    problems = []
    if APP_GROUP not in (entitlements.get("com.apple.security.application-groups") or []):
        problems.append(group_hint(bundle_id))
    if profile.get("ProvisionedDevices") or entitlements.get("get-task-allow"):
        problems.append(f"Das Profil für {bundle_id} ist keines für den App Store")
    return problems


def create(client, workspace, label, app=None):
    """Certificate and profiles, checked. Raises AscError; what already exists by then is in the state."""
    create_certificate(client, workspace, app)
    print("Verteilungszertifikat angelegt.", flush=True)
    problems, teams = [], set()
    for kind, bundle_id, _ in TARGETS:
        profile = create_profile(client, workspace, kind, bundle_id, label)
        found = profile_problems(profile, bundle_id)
        problems += found
        teams.update(profile.get("TeamIdentifier") or [])
        print(f"App-Store-Profil für {bundle_id}: " + ("Problem" if found else "in Ordnung, die App-Gruppe ist dabei"), flush=True)
    if problems:
        raise AscError(" – ".join(problems))
    if len(teams) != 1:
        raise AscError("Die Profile nennen kein eindeutiges Team")
    workspace.state["team"] = teams.pop()
    workspace.save()
    wanted = os.environ.get("APPLE_TEAM_ID", "").strip()
    if wanted and wanted != workspace.state["team"]:
        asc_api.notice("warning", "Das Secret APPLE_TEAM_ID ist nicht das Team des API-Schlüssels – der Build nimmt das Team des Schlüssels")


def drop(client, workspace):
    """Revokes the certificate and deletes the profiles of this run. Returns what did not work. The certificate goes first: as long as the
    profiles are there, a later run can still tell whose it is."""
    problems = []
    certificate = workspace.state.get("certificate")
    if certificate:
        status, _ = client.request("DELETE", f"/v1/certificates/{certificate}")
        if status not in (200, 204, 404):
            workspace.save()
            return [f"Das Verteilungszertifikat dieses Laufs ließ sich nicht widerrufen (HTTP {status})"]
        del workspace.state["certificate"]
    for kind, profile in sorted(workspace.state.get("profiles", {}).items()):
        status, _ = client.request("DELETE", f"/v1/profiles/{profile['id']}")
        if status in (200, 204, 404):
            del workspace.state["profiles"][kind]
        else:
            problems.append(f"Das Profil „{profile['name']}“ ließ sich nicht löschen (HTTP {status})")
    workspace.save()
    return problems


# ---------------------------------------------------------------- room for a new certificate

# Apple on a revoked certificate: "your existing apps on the App Store won't be affected".
IN_THE_STORE = ("READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION")


def certificates_of_runs(client):
    """{certificate id: (build number, [profile ids])} of earlier runs. Certificates have no name of their own, so their profiles tell: ours
    are named after the build. A certificate that any other profile uses, or none, is not ours to touch."""
    users = {}
    for profile in client.get_all("/v1/profiles", {"include": "certificates", "fields[profiles]": "name,certificates",
                                                   "fields[certificates]": "certificateType", "limit": "200"}):
        name = profile.get("attributes", {}).get("name") or ""
        for certificate in (profile.get("relationships", {}).get("certificates") or {}).get("data") or []:
            users.setdefault(certificate["id"], []).append((profile["id"], OURS.fullmatch(name)))
    return {certificate: (max(int(match.group(1) or 0) for _, match in profiles), [identifier for identifier, _ in profiles])
            for certificate, profiles in users.items() if all(match for _, match in profiles)}


def replaceable(builds, numbers):
    """The build number of `numbers` whose certificate is needed least, or None. `builds`: asc_api.find_builds. Never the newest build, the
    newest one that may go to the App Store, or one that belongs to a version on its way there. First the runs that left no usable build
    (never uploaded, refused by Apple, expired), then the oldest."""
    known = {asc_api.build_number(build["build"]): build for build in builds}
    usable = {number for number, build in known.items() if build["state"] in ("PROCESSING", "VALID") and not build["expired"]}
    keep = {max(usable, default=None), max((n for n in usable if known[n]["audience"] != "INTERNAL_ONLY"), default=None)}
    keep |= {number for number, build in known.items() if build["store"] and build["store"] not in IN_THE_STORE}
    free = [(number in usable, number) for number in numbers if number not in keep]
    return min(free)[1] if free else None


def overview(client):
    """One line for the owner: a certificate that belongs to a build should not be revoked by hand."""
    builds = ", ".join(f"Build {number}" if number else "ein Probelauf" for number, _ in sorted(certificates_of_runs(client).values())) or "keines"
    return f"Verteilungszertifikate: {certificate_count(client)} (Apple erlaubt {LIMIT}) · von hier: {builds}"


def make_room(client, app):
    """Revokes one certificate of an earlier run (`replaceable`) and deletes its profiles. False when none may go."""
    certificates = certificates_of_runs(client)
    number = replaceable(asc_api.find_builds(client, app, limit=200), [number for number, _ in certificates.values()])
    if number is None:
        return False
    certificate, profiles = next((c, p) for c, (n, p) in certificates.items() if n == number)
    status, payload = client.request("DELETE", f"/v1/certificates/{certificate}")
    if status not in (200, 204, 404):
        client.fail("Altes Verteilungszertifikat widerrufen", status, payload)
    for profile in profiles:
        client.request("DELETE", f"/v1/profiles/{profile}")
    print(f"Apple erlaubt {LIMIT} Verteilungszertifikate. Das von Build {number or 'ohne Nummer'} ist abgelöst und jetzt widerrufen, Apple schickt "
          "dazu eine E-Mail.", flush=True)
    return True


def arrived(client, app, build, patience=180, pause=20, sleep=time.sleep):
    """Did this build number get to Apple, although the upload seemed to fail? Also while Apple works on it, but not when Apple refused it.
    A new build shows up after half a minute or so: „no“ takes `patience` seconds."""
    for attempt in range(patience // pause + 1):
        if attempt:
            sleep(pause)
        if any(found["state"] in ("PROCESSING", "VALID") for found in asc_api.find_builds(client, app, build=build)):
            return True
        state, _ = asc_api.upload_problems(client, app, build)
        if state in ("PROCESSING", "COMPLETE"):
            return True
        if state == "FAILED":
            return False
    return False


# ---------------------------------------------------------------- macOS

def install(workspace, environment_file):
    """Keychain and profiles for xcodebuild. The keychain is new, has a random password and is the only place of the private key."""
    password = base64.b16encode(os.urandom(24)).decode()
    secret = {"KB_P12_PASSWORD": password}
    p12, keychain = workspace.file("identity.p12"), workspace.file("signing.keychain-db")
    run(asc_api.OPENSSL, "pkcs12", "-export", "-inkey", workspace.file("key.pem"), "-in", workspace.file("certificate.pem"), "-out", p12,
        "-name", "KlimaBilanz CI", "-passout", "env:KB_P12_PASSWORD", env=secret, what="Schlüssel und Zertifikat verbinden")
    run("security", "create-keychain", "-p", password, keychain, what="Schlüsselbund anlegen")
    workspace.state["keychain"] = keychain
    workspace.save()
    run("security", "set-keychain-settings", "-lut", "21600", keychain, what="Schlüsselbund einstellen")
    run("security", "unlock-keychain", "-p", password, keychain, what="Schlüsselbund öffnen")
    run("security", "import", p12, "-k", keychain, "-P", password, "-T", "/usr/bin/codesign", "-T", "/usr/bin/security",
        what="Zertifikat in den Schlüsselbund legen")
    for name in ("key.pem", "identity.p12", "csr.pem"):
        os.remove(workspace.file(name))
    # The certificate is trusted through Apple's intermediate. Xcode brings it along; if the image does not have it, this does.
    intermediate = workspace.file("intermediate.cer")
    if shutil.which("curl") and subprocess.run(["curl", "-fsSL", "--max-time", "30", INTERMEDIATE, "-o", intermediate]).returncode == 0:
        subprocess.run(["security", "import", intermediate, "-k", keychain], capture_output=True)
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", password, keychain,
        what="codesign den Schlüssel erlauben")
    searched = re.findall(r'"([^"]+)"', run("security", "list-keychains", "-d", "user", what="Schlüsselbunde auflisten"))
    run("security", "list-keychains", "-d", "user", "-s", keychain, *searched, what="Schlüsselbund einreihen")
    if "Apple Distribution" not in run("security", "find-identity", "-v", "-p", "codesigning", keychain, what="Identität suchen"):
        raise AscError("Im Schlüsselbund ist keine gültige Identität „Apple Distribution“")
    # Signs a copy of a small program: a wrong key permission would otherwise only show after ten minutes of compiling.
    sample = shutil.copy("/usr/bin/true", workspace.file("sample"))
    run("codesign", "--force", "--sign", "Apple Distribution", "--keychain", keychain, "--timestamp=none", sample,
        what="Probe-Signatur", timeout=60)
    for kind, profile in workspace.state["profiles"].items():
        for folder in map(os.path.expanduser, PROFILE_FOLDERS):
            os.makedirs(folder, exist_ok=True)
            shutil.copy(workspace.file(f"{kind}.mobileprovision"), os.path.join(folder, f"{profile['uuid']}.mobileprovision"))
    with open(environment_file, "a", encoding="utf-8") as f:
        for kind, _, variable in TARGETS:
            f.write(f"{variable}={workspace.state['profiles'][kind]['name']}\n")
        f.write(f"KB_KEYCHAIN={keychain}\nKB_TEAM={workspace.state['team']}\n")
    print("Schlüsselbund und Profile sind bereit, die Probe-Signatur hat geklappt.", flush=True)


# ---------------------------------------------------------------- CLI

def main(argv=None, opener=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("create", "drop", "probe", "overview"))
    parser.add_argument("--dir", required=True)
    parser.add_argument("--label", default="")
    parser.add_argument("--app")
    parser.add_argument("--keychain", action="store_true")
    parser.add_argument("--unless-uploaded", nargs=2, metavar=("APP", "BUILD"))
    args = parser.parse_args(argv)
    if args.command in ("create", "probe") and not re.fullmatch(r"[\w. -]{1,40}", args.label):
        parser.error("--label: 1 to 40 letters, digits, dots, dashes or spaces")
    workspace = Workspace(args.dir)
    try:
        client = asc_api.client_from_env(opener=opener, redact=workspace.state.get("hidden", ()))
        if args.command == "overview":
            print(overview(client))
            return 0
        if args.command == "create":
            create(client, workspace, args.label, args.app)
            if args.keychain:
                install(workspace, os.environ["GITHUB_ENV"])
            return 0
        if args.unless_uploaded and arrived(client, *args.unless_uploaded):
            asc_api.notice("warning", "Der Build ist bei Apple angekommen, obwohl der Lauf abbrach: Zertifikat und Profile bleiben")
            return 0
        failed = None
        if args.command == "probe":
            try:
                create(client, workspace, args.label)
            except AscError as error:
                failed = error
        problems = drop(client, workspace)
        for problem in problems:
            asc_api.notice("warning", client.scrub(problem))
        if not problems:
            print("Profile gelöscht und Zertifikat widerrufen – nur die dieses Laufs.", flush=True)
        if failed:
            raise failed
        return 1 if problems else 0
    except AscError as error:
        text = str(error)
        for value in workspace.state.get("hidden", ()):
            text = text.replace(value, "<…>")
        asc_api.notice("error", " ".join(text.split()))
        return 1


if __name__ == "__main__":
    sys.exit(main())
