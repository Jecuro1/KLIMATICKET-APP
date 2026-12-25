"""Unit tests for scripts/privacy_manifest.py (CI: python3 -m unittest discover -s scripts -p 'test_*.py')."""
import copy
import os
import sys
import unittest

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import privacy_manifest as privacy  # noqa: E402

API, WHY = "NSPrivacyAccessedAPIType", "NSPrivacyAccessedAPITypeReasons"


def entry(category, *reasons):
    return {API: "NSPrivacyAccessedAPICategory" + category, WHY: list(reasons)}


GOOD = {"NSPrivacyTracking": False, "NSPrivacyCollectedDataTypes": [],
        "NSPrivacyAccessedAPITypes": [entry("UserDefaults", "CA92.1", "1C8F.1"), entry("FileTimestamp", "C617.1")]}
EMAIL = {"NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeEmailAddress", "NSPrivacyCollectedDataTypeLinked": True,
         "NSPrivacyCollectedDataTypeTracking": False,
         "NSPrivacyCollectedDataTypePurposes": ["NSPrivacyCollectedDataTypePurposeAppFunctionality"]}


class PrivacyManifestTests(unittest.TestCase):
    def problems(self, **changes):
        manifest = copy.deepcopy(GOOD)
        manifest.update(changes)
        return privacy.format_problems({key: value for key, value in manifest.items() if value is not None})

    def test_the_shipped_manifests(self):
        app = privacy.load(os.path.join(ROOT, "App", "Resources", privacy.MANIFEST))
        widgets = privacy.load(os.path.join(ROOT, "Widgets", "Resources", privacy.MANIFEST))
        self.assertEqual((privacy.format_problems(app), privacy.format_problems(widgets)), ([], []))
        self.assertEqual(privacy.declared(app), {privacy.USER_DEFAULTS: ["CA92.1", "1C8F.1"], privacy.FILE_TIMESTAMP: ["C617.1"]})
        self.assertEqual(privacy.declared(widgets), {privacy.USER_DEFAULTS: ["CA92.1", "1C8F.1"]})
        self.assertEqual(privacy.describe(app), "UserDefaults CA92.1 1C8F.1, FileTimestamp C617.1; erhobene Daten: keine")

    # --- what App Store Connect calls invalid (TN3181) -----------------------------------------------------

    def test_a_valid_manifest(self):
        self.assertEqual(self.problems(), [])
        self.assertEqual(self.problems(NSPrivacyCollectedDataTypes=[EMAIL]), [])

    def test_unknown_keys_and_tracking(self):
        self.assertEqual(self.problems(NSPrivacyTypes=[]), ["unbekannter Schlüssel NSPrivacyTypes"])
        for value in (True, None, "false", 0):
            with self.subTest(value=value):
                self.assertEqual(len(self.problems(NSPrivacyTracking=value)), 1)
        self.assertIn("NSPrivacyTrackingDomains", self.problems(NSPrivacyTrackingDomains=[])[0])
        self.assertEqual(privacy.format_problems([]), ["kein Dictionary"])

    def test_accessed_apis(self):
        cases = [(None, "nicht leere Liste"), ([], "nicht leere Liste"), ({}, "nicht leere Liste"),
                 ([{API: "NSPrivacyAccessedAPICategoryUserDefaults"}], "braucht genau"),
                 ([entry("Clipboard", "CA92.1")], "unbekannte Kategorie"),
                 ([entry("UserDefaults")], "mindestens einen Grund"),
                 ([entry("UserDefaults", "C617.1")], "C617.1 ist kein Grund für UserDefaults"),
                 ([entry("UserDefaults", "CA92.1 ")], "ist kein Grund"),
                 ([entry("UserDefaults", "C56D.1")], "nur SDKs"), ([entry("FileTimestamp", "0A2A.1")], "nur SDKs"),
                 ([entry("UserDefaults", "CA92.1"), entry("UserDefaults", "1C8F.1")], "zweimal")]
        for value, expected in cases:
            with self.subTest(value=value):
                found = self.problems(NSPrivacyAccessedAPITypes=value)
                self.assertEqual(len(found), 1, found)
                self.assertIn(expected, found[0])

    def test_collected_data(self):
        cases = [("NSPrivacyCollectedDataType", "NSPrivacyCollectedDataTypeTrips", "unbekannte Datenart"),
                 ("NSPrivacyCollectedDataTypeLinked", "yes", "Linked"), ("NSPrivacyCollectedDataTypeTracking", True, "Tracking"),
                 ("NSPrivacyCollectedDataTypePurposes", [], "Purposes"), ("NSPrivacyCollectedDataTypePurposes", ["AppFunctionality"], "Purposes")]
        for key, value, expected in cases:
            with self.subTest(key=key, value=value):
                found = self.problems(NSPrivacyCollectedDataTypes=[dict(EMAIL, **{key: value})])
                self.assertEqual(len(found), 1, found)
                self.assertIn(expected, found[0])
        self.assertEqual(len(self.problems(NSPrivacyCollectedDataTypes=[{}])), 1)
        self.assertEqual(len(self.problems(NSPrivacyCollectedDataTypes=None)), 1)

    def test_every_category_has_its_apis(self):
        self.assertEqual(set(privacy.REASONS), set(privacy.IN_SOURCE))
        self.assertEqual(set(privacy.REASONS), set(privacy.IN_BINARY))

    # --- what the code uses --------------------------------------------------------------------------------

    def test_apis_in_swift(self):
        cases = {privacy.FILE_TIMESTAMP: ["try? url.resourceValues(forKeys: [.contentModificationDateKey])", "values.contentModificationDate",
                                          "attributes[.modificationDate]", "attributes[.creationDate]", "[URLResourceKey.creationDateKey]",
                                          "var info = stat()", "lstat(path, &info)", "document.fileModificationDate"],
                 privacy.BOOT_TIME: ["ProcessInfo.processInfo.systemUptime", "let t = mach_absolute_time()"],
                 privacy.DISK_SPACE: ["attributes[.systemFreeSize]", "[.volumeAvailableCapacityForImportantUsageKey]",
                                      "values.volumeAvailableCapacity", "statfs(path, &info)", "statvfs(path, &info)"],
                 privacy.KEYBOARDS: ["UITextInputMode.activeInputModes"],
                 privacy.USER_DEFAULTS: ["UserDefaults.standard", "UserDefaults(suiteName: id)", '@AppStorage("x") private var x = 1']}
        for category, snippets in cases.items():
            for snippet in snippets:
                with self.subTest(snippet=snippet):
                    self.assertEqual(list(privacy.used_in_source(snippet)), [category])

    def test_our_own_names_are_not_apis(self):
        for snippet in ('stat(label: "Ticketpreis", value: Format.euro(price))', "private func stat(symbol: String, value: String) -> some View {",
                        "CACurrentMediaTime()", "ContinuousClock.now", "fm.attributesOfItem(atPath: path)[.size]", "values.fileSize",
                        "trip.createdAt", "ManualUpdate.fileName(for: manifest)", "case .talstation: .gondola"):
            with self.subTest(snippet=snippet):
                self.assertEqual(privacy.used_in_source(snippet), {})

    def test_apis_in_a_binary(self):
        data = b"\xcf\xfa\0_OBJC_CLASS_$_NSUserDefaults\0_NSURLContentModificationDateKey\0init\0systemUptime\0_my_statfs\0"
        self.assertEqual(privacy.used_in_binary(data), {privacy.USER_DEFAULTS: ["NSUserDefaults"], privacy.BOOT_TIME: ["systemUptime"],
                                                        privacy.FILE_TIMESTAMP: ["NSURLContentModificationDateKey"]})
        self.assertEqual(privacy.used_in_binary(b"\0_statistics\0systemUptimeLabel\0"), {})

    def test_both_directions_of_a_mismatch(self):
        used = {privacy.USER_DEFAULTS: "a", privacy.FILE_TIMESTAMP: "b"}
        self.assertEqual((privacy.missing_reasons(GOOD, used), privacy.unused_reasons(GOOD, used)), ([], []))
        used = {privacy.USER_DEFAULTS: "a", privacy.DISK_SPACE: "X.swift:3"}
        self.assertEqual(privacy.missing_reasons(GOOD, used), ["DiskSpace fehlt im Manifest, benutzt in X.swift:3"])
        self.assertEqual(privacy.unused_reasons(GOOD, used), ["FileTimestamp steht im Manifest, wird aber nicht benutzt"])


if __name__ == "__main__":
    unittest.main()
