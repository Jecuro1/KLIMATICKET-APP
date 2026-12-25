"""Unit tests for scripts/appstore_plist.py (CI: python3 -m unittest discover -s scripts -p 'test_*.py')."""
import contextlib
import copy
import io
import os
import plistlib
import re
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import appstore_plist as plist  # noqa: E402
import check_appstore_build  # noqa: E402

STORE = ("APPSTORE", "NOLIVE", "NOACCOUNTS")
INTERN = ("APPSTORE", "NOACCOUNTS")

# The keys of project.yml that matter here, as XcodeGen writes them.
INFO = {
    "CFBundleDisplayName": "KlimaBilanz",
    "CFBundleShortVersionString": "$(MARKETING_VERSION)",
    "NSLocationWhenInUseUsageDescription": "Zeigt Abfahrten in deiner Nähe, sendet an die ÖBB, Aussteige-Wecker, Zug-Radar",
    "NSLocationAlwaysAndWhenInUseUsageDescription": "Aussteige-Wecker: Mit „Immer“ weckt er dich",
    "NSLocationTemporaryUsageDescriptionDictionary": {"TripRecording": "Für die genaue Aufzeichnung"},
    "NSSupportsLiveActivities": True,
    "UIBackgroundModes": ["fetch", "location"],
    "NSAlarmKitUsageDescription": "Der Aussteige-Wecker klingelt",
    "NSCalendarsFullAccessUsageDescription": "Kalender-Vorschläge",
    "BGTaskSchedulerPermittedIdentifiers": ["com.knitelarlberg.klimabilanz.follow-refresh"],
    "LSApplicationQueriesSchemes": ["altstore", "sidestore", "itms-beta", "itms-services"],
    "KBAppGroup": "group.com.knitelarlberg.klimabilanz",
}


class AppStorePlistTests(unittest.TestCase):
    def adapted(self, conditions, info=None):
        info = copy.deepcopy(INFO if info is None else info)
        return info, plist.adapt_info(info, conditions)

    def test_the_store_variant(self):
        info, done = self.adapted(STORE)
        for key in ("LSApplicationQueriesSchemes", "BGTaskSchedulerPermittedIdentifiers", "NSAlarmKitUsageDescription"):
            self.assertNotIn(key, info)
        self.assertEqual(info["UIBackgroundModes"], ["location"], "„Fahrt aufzeichnen“ still runs in the background")
        for key, text in plist.NOLIVE_TEXTS.items():
            self.assertEqual(info[key], text)
        self.assertEqual(len(done), 6, done)

    def test_what_the_store_variant_still_does_keeps_its_keys(self):
        info, _ = self.adapted(STORE)
        for key in ("NSLocationTemporaryUsageDescriptionDictionary", "NSSupportsLiveActivities", "NSCalendarsFullAccessUsageDescription",
                    "KBAppGroup", "CFBundleDisplayName", "CFBundleShortVersionString"):
            self.assertEqual(info[key], INFO[key])

    def test_the_internal_variant_keeps_the_live_features(self):
        info, done = self.adapted(INTERN)
        self.assertEqual(info, {key: value for key, value in INFO.items() if key != "LSApplicationQueriesSchemes"})
        self.assertEqual(len(done), 1)

    def test_a_second_run_changes_nothing(self):
        info, _ = self.adapted(STORE)
        again, done = self.adapted(STORE, info)
        self.assertEqual((again, done), (info, []))

    def test_a_permission_the_app_does_not_ask_for_is_not_added(self):
        info, _ = self.adapted(STORE, {"CFBundleDisplayName": "KlimaBilanz"})
        self.assertEqual(info, {"CFBundleDisplayName": "KlimaBilanz"})

    def test_the_texts_promise_no_live_feature(self):
        for key, text in plist.NOLIVE_TEXTS.items():
            self.assertIsNone(check_appstore_build.LIVE_WORDS.search(text), key)
            self.assertNotIn("Beta", text)
        # The originals do – so the test above can fail.
        self.assertIsNotNone(check_appstore_build.LIVE_WORDS.search(INFO["NSLocationWhenInUseUsageDescription"]))

    def test_project_yml_still_has_what_the_script_takes_out(self):
        # If project.yml renames a key, the script would quietly do nothing.
        with open(os.path.join(ROOT, "project.yml"), encoding="utf-8") as f:
            yml = f.read()
        for key in ("LSApplicationQueriesSchemes", "BGTaskSchedulerPermittedIdentifiers", "NSAlarmKitUsageDescription", "UIBackgroundModes",
                    *plist.NOLIVE_TEXTS, plist.SIGN_IN_WITH_APPLE):
            self.assertRegex(yml, rf"(?m)^\s+{re.escape(key)}:")

    def test_sign_in_with_apple_goes_with_the_accounts(self):
        rights = {plist.SIGN_IN_WITH_APPLE: ["Default"], "com.apple.security.application-groups": ["group.x"]}
        for conditions, left in ((STORE, ["com.apple.security.application-groups"]), (("APPSTORE", "NOLIVE"), sorted(rights))):
            entitlements = dict(rights)
            plist.adapt_entitlements(entitlements, conditions)
            self.assertEqual(sorted(entitlements), left)

    # --- the command ---------------------------------------------------------------------------------------

    def run_main(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = plist.main(list(argv))
        return code, out.getvalue(), err.getvalue()

    def test_the_files_are_rewritten(self):
        with tempfile.TemporaryDirectory() as folder:
            info, rights = os.path.join(folder, "Info.plist"), os.path.join(folder, "App.entitlements")
            for path, content in ((info, INFO), (rights, {plist.SIGN_IN_WITH_APPLE: ["Default"], "a": [1]})):
                with open(path, "wb") as f:
                    plistlib.dump(content, f, sort_keys=False)
            code, out, _ = self.run_main(info, "--conditions", "APPSTORE NOLIVE NOACCOUNTS", "--entitlements", rights)
            self.assertEqual(code, 0)
            self.assertIn("LSApplicationQueriesSchemes entfernt", out)
            with open(info, "rb") as f:
                written = plistlib.load(f)
            self.assertEqual(written, self.adapted(STORE)[0])
            self.assertEqual(list(written)[:2], ["CFBundleDisplayName", "CFBundleShortVersionString"], "the order stays")
            with open(rights, "rb") as f:
                self.assertEqual(plistlib.load(f), {"a": [1]})

    def test_wrong_calls_fail(self):
        with tempfile.TemporaryDirectory() as folder:
            info = os.path.join(folder, "Info.plist")
            with open(info, "wb") as f:
                plistlib.dump(INFO, f)
            with open(info, "rb") as f:
                before = f.read()
            for conditions in ("APPSTORE NOLIFE", "NOLIVE", ""):
                with self.subTest(conditions=conditions):
                    code, _, err = self.run_main(info, "--conditions", conditions)
                    self.assertEqual(code, 1)
                    self.assertIn("::error", err)
            with open(info, "rb") as f:
                self.assertEqual(f.read(), before)
            self.assertEqual(self.run_main(os.path.join(folder, "none.plist"), "--conditions", "APPSTORE")[0], 1)


if __name__ == "__main__":
    unittest.main()
