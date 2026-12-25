#!/usr/bin/env python3
"""Tests for appstore_hints.py and appstore_export_options.py: python3 -m unittest discover -s scripts -p 'test_*.py'"""
import contextlib
import io
import json
import os
import plistlib
import sys
import tempfile
import unittest
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appstore_export_options as export_options  # noqa: E402
import appstore_hints as hints  # noqa: E402

HOLDER, TEAM = "Erika Mustermann-Öhler", "ABCDE12345"


class HintTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, name, text):
        path = os.path.join(self.tmp.name, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        return path

    def read(self, text, *names, **env):
        """What the command prints for a log, with `names` in the redact file."""
        out = io.StringIO()
        with mock.patch.dict(os.environ, env), contextlib.redirect_stdout(out):
            hints.main([self.write("x.log", text), "--redact", self.write("redact.json", json.dumps(names))])
        return out.getvalue()

    def test_prints_the_lines_that_matter_once_and_what_to_do(self):
        out = self.read("SwiftCompile normal arm64 error: not this one\n    /usr/bin/swiftc -module-name X\n"
                        + "error: exportArchive No profiles for 'com.x' were found\n" * 2 + "** EXPORT FAILED **\n")
        self.assertEqual(out.splitlines()[:3], ["--- x.log", "error: exportArchive No profiles for 'com.x' were found", "** EXPORT FAILED **"])
        self.assertIn("::error title=Signatur::", out)

    def test_nobody_is_named(self):
        text = (f'error: No signing certificate found: Apple Distribution: {HOLDER} ({TEAM})\n'
                'error: "iPhone Distribution: Jemand Anderer (ZZZZZ99999)" is not valid\n'
                f'error: Your team "{HOLDER}" has no devices, write to erika@example.com\n'
                'error: Team ID "YYYYY99999" with key KEYID12345\n')
        out = self.read(text, HOLDER, TEAM, ASC_KEY_ID=" KEYID12345\n")
        for name in (HOLDER, TEAM, "Anderer", "ZZZZZ99999", "YYYYY99999", "erika@", "KEYID12345"):
            self.assertNotIn(name, out)
        self.assertEqual(out.count("error:"), 4)

    def test_a_log_without_an_error_shows_its_end(self):
        out = self.read("\n".join(f"line {n}" for n in range(100)) + f"\n{TEAM} done\n", TEAM)
        self.assertNotIn("line 74\n", out)
        self.assertIn("line 99\n<…> done\n", out)

    def test_looks_into_xcodes_own_logs(self):
        folder = os.path.join(self.tmp.name, "KlimaBilanz 2026-12-25.xcdistributionlogs")
        self.write(os.path.join(folder, "IDEDistribution.critical.log"),
                   'Error Domain=ContentDelivery.Uploader Code=90626 "Invalid Siri Support. App Intent description cannot contain “iphone”"\n')
        out = self.read(f'[MT] IDEDistribution: Created bundle at path "{folder}".\n** EXPORT FAILED **\n')
        self.assertIn("--- IDEDistribution.critical.log", out)
        self.assertIn("::error title=Kurzbefehle::", out)

    def test_every_usual_answer_has_a_hint(self):
        for line, title in (
                ("error: exportArchive No suitable application records were found. Verify your bundle identifier", "App-Eintrag fehlt"),
                ("error: exportArchive A required agreement is missing or has expired. FORBIDDEN.REQUIRED_AGREEMENTS_MISSING_OR_EXPIRED", "Vereinbarung"),
                ("error: PLA Update available: You currently don't have access to this membership resource.", "Vereinbarung"),
                ("error: exportArchive Cloud signing permission error", "API-Schlüssel"),
                ("error: Authentication credentials are missing or invalid. - Provide a properly configured and signed bearer token", "API-Schlüssel"),
                ('error: Provisioning profile "x" doesn\'t include the com.apple.security.application-groups entitlement.', "App-Gruppe"),
                ("error: errSecInternalComponent", "Signatur"),
                ("error: exportArchive ITMS-91053: Missing API declaration", "Datenschutz-Manifest"),
                ("error: exportArchive Missing purpose string in Info.plist. (90683)", "Info.plist"),
                ("error: Invalid Pre-Release Train. The train version '1.5.0' is closed for new build submissions (90186)", "Version"),
                ("error: Redundant Binary Upload. You've already uploaded a build with build number '1003' (90189)", "Build-Nummer"),
                ("error: SDK version issue. This app was built with the iOS 18.5 SDK (90725)", "Xcode"),
                ("error: Invalid bundle. The “UIInterfaceOrientationPortrait” orientations … iPad Multitasking support (90474)", "iPad")):
            with self.subTest(line=line):
                self.assertIn(title, [found for found, _ in hints.hints(line)])
        self.assertEqual(hints.hints("** ARCHIVE SUCCEEDED **"), [])


class ExportOptionsTests(unittest.TestCase):
    def options(self, *argv):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "o.plist")
            self.assertEqual(export_options.main(["--out", path, "--team", TEAM, "--profile", "com.x=KB app", "--profile", "com.x.w=KB widget", *argv]), 0)
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
            with open(path, "rb") as f:
                return plistlib.load(f)

    def test_manual_signing_with_our_numbers(self):
        plist = self.options("--destination", "upload")
        self.assertEqual({key: plist[key] for key in ("method", "destination", "teamID", "signingStyle", "signingCertificate")},
                         {"method": "app-store-connect", "destination": "upload", "teamID": TEAM, "signingStyle": "manual",
                          "signingCertificate": "Apple Distribution"})
        self.assertEqual(plist["provisioningProfiles"], {"com.x": "KB app", "com.x.w": "KB widget"})
        self.assertIs(plist["manageAppVersionAndBuildNumber"], False)

    def test_only_the_variant_for_testers_is_closed_for_review(self):
        self.assertIs(self.options("--destination", "export")["testFlightInternalTestingOnly"], False)
        self.assertIs(self.options("--destination", "export", "--internal-only")["testFlightInternalTestingOnly"], True)

    def test_a_profile_without_a_name_is_refused(self):
        with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
            export_options.main(["--out", "/dev/null", "--destination", "upload", "--team", TEAM, "--profile", "com.x="])


if __name__ == "__main__":
    unittest.main()
