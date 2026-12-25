#!/usr/bin/env python3
"""Tests for appstore_signing.py: a made-up App Store Connect that issues real (throwaway) certificates, stubs for the macOS tools.
python3 -m unittest discover -s scripts -p 'test_*.py'"""
import base64
import contextlib
import io
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
import urllib.error
import urllib.parse
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appstore_signing as signing  # noqa: E402
import asc_api  # noqa: E402

OPENSSL = shutil.which("openssl")
HOLDER, TEAM = "Erika Mustermann-Öhler", "ABCDE12345"
APP, WIDGET = "com.knitelarlberg.klimabilanz", "com.knitelarlberg.klimabilanz.widgets"


def openssl(*arguments, **options):
    return subprocess.run([OPENSSL, *arguments], check=True, capture_output=True, **options).stdout


class Answer:
    def __init__(self, status, payload=None):
        self.status, self.body = status, json.dumps(payload).encode() if payload is not None else b""

    def read(self):
        return self.body

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class FakePortal:
    """Certificates, profiles and what App Store Connect knows about builds. `limit`: how many certificates Apple allows."""

    def __init__(self, folder, with_group=(APP, WIDGET), refuse=None, builds=(), upload=None, limit=99):
        self.folder, self.with_group, self.refuse, self.builds, self.upload = folder, with_group, refuse or {}, builds, upload
        self.certificates, self.profiles, self.calls = {"OWNER": "the owner's own"}, {"OWNERS": "Owner's profile"}, []
        self.limit, self.signed_with = limit, {"OWNERS": "OWNER"}

    def earlier_run(self, label, certificate):
        """What an uploaded build left in the account."""
        self.certificates[certificate] = "earlier run"
        for kind in ("app", "widget"):
            self.profiles[f"{certificate}-{kind}"] = f"{signing.PROFILE_PREFIX} {label} {kind}"
            self.signed_with[f"{certificate}-{kind}"] = certificate

    def refused(self, request, status, detail):
        body = json.dumps({"errors": [{"code": "X", "title": "No", "detail": detail}]}).encode()
        raise urllib.error.HTTPError(request.full_url, status, "err", {}, io.BytesIO(body))

    def certificate(self, csr):
        """A certificate like Apple's for the key of the request: the name of the holder and the Team ID are in the subject."""
        path = lambda name: os.path.join(self.folder, name)  # noqa: E731
        with open(path("request"), "w") as f:
            f.write(csr)
        with open(path("public"), "wb") as f:
            f.write(openssl("req", "-in", path("request"), "-noout", "-pubkey"))
        subject = f"/UID={TEAM}/CN=Apple Distribution: {HOLDER} ({TEAM})/OU={TEAM}/O={HOLDER}/C=AT"
        with open(path("other"), "wb") as f:
            f.write(openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout"))
        openssl("req", "-new", "-key", path("other"), "-out", path("subject"), "-utf8", "-subj", subject)
        return openssl("x509", "-req", "-in", path("subject"), "-force_pubkey", path("public"), "-signkey", path("other"), "-days", "30",
                       "-outform", "der")

    def __call__(self, request, timeout=None):
        url, method = urllib.parse.urlsplit(request.full_url), request.get_method()
        body = json.loads(request.data) if request.data else None
        self.calls.append((method, url.path, body))
        if (method, url.path) in self.refuse:
            self.refused(request, *self.refuse[(method, url.path)])
        if method == "DELETE":
            kind, identifier = url.path.split("/")[2:]
            if getattr(self, kind).pop(identifier, None) is None:
                self.refused(request, 404, "not found")
            return Answer(204)
        if (method, url.path) == ("POST", "/v1/certificates"):
            if len(self.certificates) >= self.limit:
                self.refused(request, 409, "You already have a current Distribution certificate or a pending certificate request.")
            identifier = f"CERT{len(self.calls)}"
            self.certificates[identifier] = "run"
            return Answer(201, {"data": {"type": "certificates", "id": identifier, "attributes": {
                "name": f"Apple Distribution: {HOLDER}", "displayName": HOLDER,
                "certificateContent": base64.b64encode(self.certificate(body["data"]["attributes"]["csrContent"])).decode()}}})
        if (method, url.path) == ("GET", "/v1/certificates"):
            return Answer(200, {"data": [{"type": "certificates", "id": i, "attributes": {}} for i in self.certificates]})
        if (method, url.path) == ("GET", "/v1/profiles"):
            return Answer(200, {"data": [{"type": "profiles", "id": i, "attributes": {"name": name}, "relationships": {"certificates": {
                "data": [{"type": "certificates", "id": self.signed_with[i]}]}}} for i, name in self.profiles.items()]})
        if (method, url.path) == ("GET", "/v1/bundleIds"):
            wanted = urllib.parse.parse_qs(url.query)["filter[identifier]"][0]
            return Answer(200, {"data": [{"type": "bundleIds", "id": f"ID-{b}", "attributes": {"identifier": b}}
                                         for b in (WIDGET, APP) if b.startswith(wanted)]})
        if (method, url.path) == ("POST", "/v1/profiles"):
            bundle_id = body["data"]["relationships"]["bundleId"]["data"]["id"][3:]
            entitlements = {"application-identifier": f"{TEAM}.{bundle_id}", "get-task-allow": False, "beta-reports-active": True}
            if bundle_id in self.with_group:
                entitlements["com.apple.security.application-groups"] = [signing.APP_GROUP]
            name, identifier = body["data"]["attributes"]["name"], f"PROFILE{len(self.profiles)}"
            self.profiles[identifier] = name
            self.signed_with[identifier] = body["data"]["relationships"]["certificates"]["data"][0]["id"]
            content = plistlib.dumps({"Name": name, "UUID": f"uuid-{bundle_id}", "TeamName": HOLDER, "TeamIdentifier": [TEAM],
                                      "Entitlements": entitlements})
            return Answer(201, {"data": {"type": "profiles", "id": identifier, "attributes": {
                "name": name, "profileContent": base64.b64encode(b"\x30\x82" + content + b"\xa0").decode()}}})
        if (method, url.path) == ("GET", "/v1/builds"):
            return Answer(200, {"data": [{"type": "builds", "id": str(n), "attributes": {
                "version": str(1001 + n), "processingState": state, "buildAudienceType": "INTERNAL_ONLY"}} for n, state in enumerate(self.builds)]})
        if (method, url.path) == ("GET", "/v1/apps/A1/buildUploads"):
            return Answer(200, {"data": [{"type": "buildUploads", "id": "1", "attributes": {"state": {"state": self.upload}}}] if self.upload else []})
        return self.refused(request, 404, url.path)


@unittest.skipUnless(OPENSSL, "openssl not installed")
class SigningTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.keys = tempfile.TemporaryDirectory()
        cls.key = os.path.join(cls.keys.name, "AuthKey.p8")
        with open(cls.key, "wb") as f:
            f.write(openssl("pkcs8", "-topk8", "-nocrypt", input=openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout")))

    @classmethod
    def tearDownClass(cls):
        cls.keys.cleanup()

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = os.path.join(self.tmp.name, "sign")
        self.portal_dir = os.path.join(self.tmp.name, "portal")
        os.mkdir(self.portal_dir)

    def tearDown(self):
        self.tmp.cleanup()

    def portal(self, **options):
        return FakePortal(self.portal_dir, **options)

    def run_main(self, portal, *argv, **env):
        out, err = io.StringIO(), io.StringIO()
        env = {"ASC_KEY_PATH": self.key, "ASC_KEY_ID": "KEYID12345", "ASC_ISSUER_ID": "69a6de70-aaaa-47e3-e053-5b8c7c11a4d1",
               "APPLE_TEAM_ID": TEAM, "GITHUB_ACTIONS": "true", **env}
        with mock.patch.dict(os.environ, env), contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = signing.main([argv[0], "--dir", self.dir, *argv[1:]], opener=portal)
        return code, out.getvalue(), err.getvalue()

    def assertNamesHidden(self, *texts):
        """Outside of the mask commands (the runner swallows those) nobody is named."""
        for text in texts:
            for line in text.splitlines():
                if not line.startswith("::add-mask::"):
                    self.assertNotIn(TEAM, line)
                    self.assertNotIn("Mustermann", line)

    def test_probe_leaves_nothing_behind_but_what_was_there(self):
        portal = self.portal()
        code, out, err = self.run_main(portal, "probe", "--label", "Probe 1.1")
        self.assertEqual((code, err), (0, ""))
        self.assertIn(f"App-Store-Profil für {WIDGET}: in Ordnung, die App-Gruppe ist dabei", out)
        self.assertEqual((set(portal.certificates), set(portal.profiles)), ({"OWNER"}, {"OWNERS"}))
        created = [body["data"] for method, path, body in portal.calls if method == "POST"]
        self.assertEqual(created[0]["attributes"]["certificateType"], "DISTRIBUTION")
        self.assertTrue(created[0]["attributes"]["csrContent"].startswith("-----BEGIN CERTIFICATE REQUEST-----"))
        self.assertEqual([c["attributes"] for c in created[1:]],
                         [{"name": f"KlimaBilanz CI Probe 1.1 {kind}", "profileType": "IOS_APP_STORE"} for kind in ("app", "widget")])
        self.assertEqual([c["relationships"]["certificates"]["data"] for c in created[1:]], [[{"type": "certificates", "id": portal.signed_with["PROFILE1"]}]] * 2)

    def test_the_holder_and_the_team_are_masked_and_never_printed(self):
        code, out, err = self.run_main(self.portal(), "create", "--label", "1001.1")
        self.assertEqual(code, 0)
        masked = {line[12:] for line in out.splitlines() if line.startswith("::add-mask::")}
        self.assertLessEqual({HOLDER, TEAM, f"Apple Distribution: {HOLDER} ({TEAM})"}, masked)
        self.assertNamesHidden(out, err)
        # The masks come before anything else is said about the certificate.
        self.assertTrue(out.startswith("::add-mask::"))
        with open(os.path.join(self.dir, "redact.json"), encoding="utf-8") as f:
            self.assertLessEqual({HOLDER, TEAM}, set(json.load(f)))
        self.assertEqual(os.stat(self.dir).st_mode & 0o777, 0o700)
        for name in ("key.pem", "state.json", "redact.json"):
            self.assertEqual(os.stat(os.path.join(self.dir, name)).st_mode & 0o777, 0o600, name)

    def test_a_missing_app_group_is_said_with_the_clicks(self):
        portal = self.portal(with_group=(WIDGET,))
        code, out, err = self.run_main(portal, "probe", "--label", "Probe 1.1")
        self.assertEqual(code, 1)
        self.assertIn(f"Der App-ID {APP} ist die App-Gruppe {signing.APP_GROUP} nicht zugewiesen", err)
        self.assertIn("Configure", err)
        self.assertNotIn(f"Der App-ID {WIDGET}", err)
        self.assertEqual((set(portal.certificates), set(portal.profiles)), ({"OWNER"}, {"OWNERS"}))

    def test_what_exists_is_known_when_a_later_step_fails(self):
        portal = self.portal(refuse={("POST", "/v1/profiles"): (500, f"Team {TEAM} of {HOLDER}: try again")})
        code, out, err = self.run_main(portal, "create", "--label", "1001.1")
        self.assertEqual(code, 1)
        self.assertNamesHidden(out, err)
        self.assertEqual(len(portal.certificates), 2)
        code, out, _ = self.run_main(portal, "drop")
        self.assertEqual(code, 0)
        self.assertEqual(set(portal.certificates), {"OWNER"})

    def test_reasons_apple_gives_for_no_certificate(self):
        for status, detail, expected in ((409, "You already have a current Distribution certificate or a pending certificate request.", "Grenze: 3"),
                                         (409, "The CSR is invalid", "The CSR is invalid"), (403, "Forbidden", "Rolle „Admin“")):
            with self.subTest(detail=detail):
                code, _, err = self.run_main(self.portal(refuse={("POST", "/v1/certificates"): (status, detail)}), "create", "--label", "1.1")
                self.assertEqual(code, 1)
                self.assertIn(expected, err)

    def test_the_certificate_of_a_build_that_arrived_stays(self):
        for options, stays, waited in (({"builds": ["PROCESSING"]}, True, 0), ({"builds": ["VALID"]}, True, 0), ({"upload": "PROCESSING"}, True, 0),
                                       ({"upload": "FAILED"}, False, 0), ({"builds": ["INVALID"], "upload": "FAILED"}, False, 0),
                                       ({"upload": "AWAITING_UPLOAD"}, False, 180), ({}, False, 180)):
            with self.subTest(**options), mock.patch.object(signing.time, "sleep") as sleep:
                portal = self.portal(**options)
                self.assertEqual(self.run_main(portal, "create", "--label", "1001.1")[0], 0)
                with mock.patch.object(signing.arrived, "__defaults__", (180, 20, sleep)):
                    code, _, err = self.run_main(portal, "drop", "--unless-uploaded", "A1", "1001")
                self.assertEqual(code, 0)
                self.assertEqual(len(portal.certificates), 2 if stays else 1)
                self.assertEqual("bleiben" in err, stays)
                self.assertEqual(sum(call.args[0] for call in sleep.call_args_list), waited)
                shutil.rmtree(self.dir)

    def test_a_build_that_shows_up_late_counts(self):
        portal, looks = self.portal(), []

        def sleep(seconds):
            looks.append(seconds)
            if len(looks) == 3:
                portal.builds = ["PROCESSING"]
        client = asc_api.Client(lambda: "TOKEN", opener=portal)
        self.assertTrue(signing.arrived(client, "A1", "1001", sleep=sleep))
        self.assertEqual(looks, [20, 20, 20])

    def test_what_could_not_be_taken_back_stays_in_the_state(self):
        portal = self.portal()
        self.run_main(portal, "create", "--label", "1001.1")
        ours = (set(portal.certificates) - {"OWNER"}).pop()
        portal.refuse[("DELETE", f"/v1/certificates/{ours}")] = (500, "later")
        code, _, err = self.run_main(portal, "drop")
        self.assertEqual(code, 1)
        self.assertIn("ließ sich nicht widerrufen (HTTP 500)", err)
        with open(os.path.join(self.dir, "state.json"), encoding="utf-8") as f:
            state = json.load(f)
        self.assertEqual((state["certificate"], set(state["profiles"])), (ours, {"app", "widget"}))
        self.assertEqual(len(portal.profiles), 3, "the profiles stay: they tell whose certificate it is")
        portal.refuse.clear()
        self.assertEqual(self.run_main(portal, "drop")[0], 0)
        self.assertEqual((set(portal.certificates), set(portal.profiles)), ({"OWNER"}, {"OWNERS"}))
        self.assertEqual(self.run_main(portal, "drop")[0], 0, "a second time there is nothing left to do")

    def test_a_fourth_certificate_takes_the_place_of_the_oldest_replaced_build(self):
        portal = self.portal(builds=["VALID", "VALID"], limit=3)
        portal.earlier_run("1001.1", "OLD")
        portal.earlier_run("1002.1", "NEWEST")
        code, out, err = self.run_main(portal, "create", "--label", "1003.1", "--app", "A1")
        self.assertEqual((code, err), (0, ""))
        self.assertIn("Das von Build 1001 ist abgelöst", out)
        self.assertLessEqual({"OWNER", "NEWEST"}, set(portal.certificates))
        self.assertNotIn("OLD", portal.certificates)
        self.assertEqual({name for name in portal.profiles.values() if "1001" in name}, set())
        self.assertEqual(len([name for name in portal.profiles.values() if "1002.1" in name]), 2)

    def test_the_overview_says_which_builds_need_their_certificate(self):
        portal = self.portal()
        self.assertEqual(self.run_main(portal, "overview")[:2], (0, "Verteilungszertifikate: 1 (Apple erlaubt 3) · von hier: keines\n"))
        portal.earlier_run("1003.1", "A")
        portal.earlier_run("1001.2", "B")
        portal.earlier_run("Probe 51784962139.1", "C")
        self.assertEqual(self.run_main(portal, "overview")[1],
                         "Verteilungszertifikate: 4 (Apple erlaubt 3) · von hier: ein Probelauf, Build 1001, Build 1003\n")
        self.assertEqual({method for method, _, _ in portal.calls}, {"GET"})

    def test_the_limit_is_known_by_the_count_when_apple_words_it_differently(self):
        portal = self.portal(builds=["VALID", "VALID"], refuse={("POST", "/v1/certificates"): (409, "Maximum number of certificates generated")})
        portal.earlier_run("1001.1", "OLD")
        code, _, err = self.run_main(portal, "create", "--label", "1003.1", "--app", "A1")
        self.assertEqual(code, 1)
        self.assertIn("Maximum number", err, "two of three: something else is wrong")
        self.assertIn("OLD", portal.certificates)
        portal.earlier_run("1002.1", "NEWEST")
        code, _, err = self.run_main(portal, "create", "--label", "1003.1", "--app", "A1")
        self.assertNotIn("OLD", portal.certificates)
        self.assertIn("NEWEST", portal.certificates)

    def test_no_certificate_goes_without_need(self):
        portal = self.portal(builds=["VALID", "VALID"])
        portal.earlier_run("1001.1", "OLD")
        self.assertEqual(self.run_main(portal, "create", "--label", "1003.1", "--app", "A1")[0], 0)
        self.assertIn("OLD", portal.certificates)

    def test_the_newest_build_and_the_owners_certificates_never_make_room(self):
        portal = self.portal(builds=["VALID"], limit=2)
        portal.earlier_run("1001.1", "NEWEST")
        code, _, err = self.run_main(portal, "create", "--label", "1002.1", "--app", "A1")
        self.assertEqual(code, 1)
        self.assertIn("es gibt schon 2 (Grenze: 3)", err)
        self.assertEqual(set(portal.certificates), {"OWNER", "NEWEST"})
        # Replaced by build 1002, but the owner uses its certificate in a profile of his own: not ours to touch.
        portal.builds = ["VALID", "VALID"]
        portal.profiles["X"], portal.signed_with["X"] = "Ein Profil des Besitzers", "NEWEST"
        self.assertEqual(self.run_main(portal, "create", "--label", "1003.1", "--app", "A1")[0], 1)
        self.assertEqual(set(portal.certificates), {"OWNER", "NEWEST"})

    def test_which_build_is_needed_least(self):
        def build(number, state="VALID", audience="INTERNAL_ONLY", expired=False, store=None):
            return {"build": str(number), "state": state, "audience": audience, "expired": expired, "store": store}
        for builds, numbers, expected in (
                ([build(3), build(2), build(1)], [1, 2, 3], 1),
                ([build(3), build(2, expired=True), build(1)], [1, 2, 3], 2),
                ([build(3), build(2, state="INVALID"), build(1)], [1, 2, 3], 2),
                ([build(3), build(1)], [0, 1, 3], 0),                                           # a run that never uploaded
                ([build(3), build(2), build(1, audience="APP_STORE_ELIGIBLE")], [1, 2, 3], 2),       # the newest one for the store
                ([build(3), build(2), build(1, store="WAITING_FOR_REVIEW")], [1, 2, 3], 2),
                ([build(3, store="IN_REVIEW"), build(2, store="PENDING_DEVELOPER_RELEASE")], [2, 3], None),
                ([build(3), build(2, store="READY_FOR_DISTRIBUTION")], [2, 3], 2),                 # live: Apple says it is not affected
                ([build(3)], [3], None), ([], [], None)):
            with self.subTest(builds=[(b["build"], b["state"], b["store"]) for b in builds], numbers=numbers):
                self.assertEqual(signing.replaceable(builds, numbers), expected)

    def test_the_team_of_the_key_wins_over_a_wrong_secret(self):
        code, _, err = self.run_main(self.portal(), "create", "--label", "1001.1", APPLE_TEAM_ID="ZZZZZ99999")
        self.assertEqual(code, 0)
        self.assertIn("nicht das Team des API-Schlüssels", err)
        self.assertNotIn("ZZZZZ99999", err)

    def tools(self):
        """Stubs for `security`, `codesign` and `curl` that write down how they were called. `import` opens the .p12 with its password."""
        folder, log = os.path.join(self.tmp.name, "bin"), os.path.join(self.tmp.name, "calls")
        os.mkdir(folder)
        scripts = {
            "security": 'case "$1 $2" in "find-identity -v") echo "  1) AB \\"Apple Distribution: x\\"";; "list-keychains -d") [ -n "$5" ] '
                        '|| echo "    \\"/Users/runner/login.keychain-db\\"";; import*) case "$2" in *.p12) openssl pkcs12 -in "$2" '
                        '-passin "pass:$6" -noout || exit 9;; esac;; esac\n',
            "codesign": '[ -z "$BROKEN_KEY" ] || { echo "errSecInternalComponent" >&2; exit 1; }\n', "curl": "exit 22\n"}
        for name, body in scripts.items():
            path = os.path.join(folder, name)
            with open(path, "w") as f:
                f.write(f'#!/bin/bash\necho "{name} $*" >> "{log}"\n{body}')
            os.chmod(path, 0o755)
        home = os.path.join(self.tmp.name, "home")
        os.mkdir(home)
        return {"PATH": folder + os.pathsep + os.environ["PATH"], "HOME": home, "GITHUB_ENV": os.path.join(self.tmp.name, "env")}, log

    def test_ready_for_xcodebuild(self):
        env, log = self.tools()
        code, out, err = self.run_main(self.portal(), "create", "--label", "1001.1", "--keychain", **env)
        self.assertEqual((code, err), (0, ""))
        with open(env["GITHUB_ENV"], encoding="utf-8") as f:
            settings = dict(line.rstrip("\n").split("=", 1) for line in f)
        self.assertEqual(settings, {"KB_APP_PROFILE": "KlimaBilanz CI 1001.1 app", "KB_WIDGET_PROFILE": "KlimaBilanz CI 1001.1 widget",
                                    "KB_KEYCHAIN": os.path.join(self.dir, "signing.keychain-db"), "KB_TEAM": TEAM})
        for folder in signing.PROFILE_FOLDERS:
            self.assertEqual(sorted(os.listdir(folder.replace("~", env["HOME"]))), [f"uuid-{APP}.mobileprovision", f"uuid-{WIDGET}.mobileprovision"])
        left = set(os.listdir(self.dir))
        self.assertFalse(left & {"key.pem", "identity.p12", "csr.pem"}, "the private key is only in the keychain")
        with open(log, encoding="utf-8") as f:
            calls = f.read()
        self.assertIn(f"list-keychains -d user -s {settings['KB_KEYCHAIN']} /Users/runner/login.keychain-db", calls, "the other keychains stay")
        self.assertIn("codesign --force --sign Apple Distribution", calls)

    def test_a_key_codesign_may_not_use_shows_before_the_build(self):
        env, _ = self.tools()
        code, _, err = self.run_main(self.portal(), "create", "--label", "1001.1", "--keychain", BROKEN_KEY="1", **env)
        self.assertEqual(code, 1)
        self.assertIn("Probe-Signatur", err)
        self.assertIn("errSecInternalComponent", err)
        self.assertFalse(os.path.exists(env["GITHUB_ENV"]))

    def test_an_error_never_shows_the_arguments(self):
        with self.assertRaises(asc_api.AscError) as context:
            signing.run("false", "-p", "PASSWORD", what="Schlüsselbund anlegen")
        self.assertNotIn("PASSWORD", str(context.exception))
        with self.assertRaises(asc_api.AscError) as context:
            signing.run("sleep", "5", what="Probe-Signatur", timeout=0.05)
        self.assertIn("keine Antwort", str(context.exception))


if __name__ == "__main__":
    unittest.main()
