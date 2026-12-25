"""Unit tests for scripts/check_appstore_build.py with small made-up apps (CI: python3 -m unittest discover -s scripts -p 'test_*.py')."""
import contextlib
import copy
import glob
import io
import json
import os
import plistlib
import re
import struct
import sys
import tempfile
import unittest
from unittest import mock

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import check_appstore_build as check  # noqa: E402

STORE = "APPSTORE NOLIVE NOACCOUNTS"
GROUP = "group.com.knitelarlberg.klimabilanz"
APP_INFO = {
    "CFBundleIdentifier": "com.knitelarlberg.klimabilanz", "CFBundleExecutable": "KlimaBilanz", "CFBundleShortVersionString": "1.6.0",
    "CFBundleVersion": "734", "UIDeviceFamily": [1], "UIBackgroundModes": ["location"], "KBNativeAppleSignIn": "NO",
    "NSLocationWhenInUseUsageDescription": "Nächstgelegene Haltestelle, nur auf dem iPhone",
}
WIDGET_INFO = {
    "CFBundleIdentifier": "com.knitelarlberg.klimabilanz.widgets", "CFBundleExecutable": "KlimaBilanzWidgets",
    "CFBundleShortVersionString": "1.6.0", "CFBundleVersion": "734", "UIDeviceFamily": [1],
}
PRIVACY = {
    "NSPrivacyTracking": False, "NSPrivacyCollectedDataTypes": [],
    "NSPrivacyAccessedAPITypes": [{"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
                                   "NSPrivacyAccessedAPITypeReasons": ["CA92.1", "1C8F.1"]}],
}
IMPORTS = b"\0_OBJC_CLASS_$_NSUserDefaults\0_CACurrentMediaTime\0"   # what the binaries take from iOS
CONFIG = {"apiBaseURL": "", "updateManifestURL": "", "tariffsURL": "https://example.org/tariffs.json", "liveConfigURL": "",
          "siteURL": "https://seite.at/app/", "supportEmail": "hallo@klimabilanz-probe.at"}


def macho(sections, symbols=IMPORTS, fat=False):
    """A minimal arm64 Mach-O file: [(segment, section, bytes)] and a __LINKEDIT segment with `symbols`."""
    count = len(sections)
    commands = 72 * (count + 1) + 80 * count
    header = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x0100000C, 0, 2, count + 1, commands, 0, 0)
    offset, table, body = 32 + commands, b"", b""
    for segment, name, data in sections:
        flags = 0x1 if name == "__bss" else 0
        start = 0 if flags else offset + len(body)
        table += struct.pack("<II16sQQQQiiII", 0x19, 152, segment.encode(), 0, len(data), start, len(data), 5, 5, 1, 0)
        table += struct.pack("<16s16sQQIIIIIIII", name.encode(), segment.encode(), 0, len(data), start, 0, 0, 0, flags, 0, 0, 0)
        body += b"" if flags else data
    table += struct.pack("<II16sQQQQiiII", 0x19, 72, b"__LINKEDIT", 0, len(symbols), offset + len(body), len(symbols), 1, 1, 0, 0)
    thin = header + table + body + symbols
    if not fat:
        return thin
    return struct.pack(">II", 0xCAFEBABE, 1) + struct.pack(">IIIII", 0x0100000C, 0, 4096, len(thin), 12) + b"\0" * (4096 - 28) + thin


class AppStoreBuildTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.app = os.path.join(self.tmp.name, "KlimaBilanz.app")
        self.widget = os.path.join(self.app, "PlugIns", "KlimaBilanzWidgets.appex")
        os.makedirs(self.widget)
        for folder, info in ((self.app, APP_INFO), (self.widget, WIDGET_INFO)):
            self.plist(folder, "Info.plist", info)
            self.plist(folder, "PrivacyInfo.xcprivacy", PRIVACY)
            self.write(folder, info["CFBundleExecutable"], macho([("__TEXT", "__cstring", b"Fahrt erfassen\0")]))
        self.write(self.app, "AppConfig.json", json.dumps(CONFIG).encode())

    def tearDown(self):
        self.tmp.cleanup()

    @staticmethod
    def write(folder, name, data):
        path = os.path.join(folder, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data)

    def plist(self, folder, name, content):
        self.write(folder, name, plistlib.dumps(content))

    def check(self, conditions=STORE, **options):
        return check.check(self.app, tuple(conditions.split()), **options)

    def errors(self, conditions=STORE, **options):
        return self.check(conditions, **options)[0]

    # --- a build that is fine ------------------------------------------------------------------------------

    def test_a_clean_store_build_passes(self):
        errors, warnings, fine = self.check(version="1.6.0", build="734")
        self.assertEqual((errors, warnings), ([], []))
        self.assertIn("KlimaBilanz.app/PrivacyInfo.xcprivacy: UserDefaults CA92.1 1C8F.1; erhobene Daten: keine", fine)
        self.assertIn("KlimaBilanzWidgets.appex/PrivacyInfo.xcprivacy: UserDefaults CA92.1 1C8F.1; erhobene Daten: keine", fine)

    # --- privacy manifests ---------------------------------------------------------------------------------

    def test_each_bundle_needs_its_privacy_manifest(self):
        for folder, name in ((self.app, "KlimaBilanz.app"), (self.widget, "KlimaBilanzWidgets.appex")):
            with self.subTest(name=name):
                path = os.path.join(folder, "PrivacyInfo.xcprivacy")
                with open(path, "rb") as f:
                    before = f.read()
                os.remove(path)
                self.assertEqual(self.errors(), [f"{name}: PrivacyInfo.xcprivacy fehlt"])
                self.write(folder, "PrivacyInfo.xcprivacy", b"<plist><dict>")
                self.assertIn("ist keine Property List", self.errors()[0])
                self.write(folder, "PrivacyInfo.xcprivacy", before)

    def test_the_manifest_matches_the_binary(self):
        text = ("__TEXT", "__cstring", b"Fahrt\0")
        self.binary(text, symbols=IMPORTS + b"_NSFileSystemFreeSize\0")
        self.assertEqual(self.errors(), ["KlimaBilanz.app/PrivacyInfo.xcprivacy: DiskSpace fehlt im Manifest, benutzt in NSFileSystemFreeSize"])
        self.binary(text, ("__TEXT", "__objc_methname", b"init\0systemUptime\0"), folder=self.widget)
        self.assertIn("KlimaBilanzWidgets.appex/PrivacyInfo.xcprivacy: SystemBootTime fehlt im Manifest, benutzt in systemUptime", self.errors())
        # A reason nobody needs is untidy, but Apple does not refuse it.
        self.binary(text)
        self.binary(text, folder=self.widget, symbols=b"\0_CACurrentMediaTime\0")
        errors, warnings, _ = self.check()
        self.assertEqual((errors, warnings), ([], ["KlimaBilanzWidgets.appex/PrivacyInfo.xcprivacy: UserDefaults steht im Manifest, wird aber nicht benutzt"]))

    def test_an_invalid_manifest_is_an_error(self):
        self.plist(self.widget, "PrivacyInfo.xcprivacy", dict(PRIVACY, NSPrivacyTrackingDomains=[]))
        found = self.errors()
        self.assertEqual(len(found), 1, found)
        self.assertIn("KlimaBilanzWidgets.appex/PrivacyInfo.xcprivacy: NSPrivacyTrackingDomains", found[0])

    def test_accounts_and_live_data_ask_for_collected_data(self):
        # Fine for the internal variant, but a hint before somebody submits such a build.
        for conditions, names in (("APPSTORE NOACCOUNTS", "Live-Daten"), ("APPSTORE NOLIVE", "Konten"), ("APPSTORE", "Konten und Live-Daten")):
            errors, warnings, _ = self.check(conditions)
            self.assertEqual((errors, len(warnings)), ([], 1))
            self.assertIn(f"die Variante hat aber {names} –", warnings[0])

    # --- Info.plist ----------------------------------------------------------------------------------------

    def info(self, **changes):
        info = dict(copy.deepcopy(APP_INFO), **changes)
        self.plist(self.app, "Info.plist", {key: value for key, value in info.items() if value is not None})

    def test_keys_the_conditions_rule_out(self):
        cases = [("LSApplicationQueriesSchemes", ["altstore"], "APPSTORE"),
                 ("BGTaskSchedulerPermittedIdentifiers", ["com.example.refresh"], "NOLIVE"),
                 ("NSAlarmKitUsageDescription", "Klingelt", "NOLIVE"),
                 ("UIBackgroundModes", ["fetch", "location"], "NOLIVE"),
                 ("KBNativeAppleSignIn", "YES", "NOACCOUNTS")]
        for key, value, condition in cases:
            with self.subTest(key=key):
                self.info(**{key: value})
                found = self.errors()
                self.assertEqual(len(found), 1, found)
                self.assertIn(key, found[0])
                if condition != "APPSTORE":   # allowed where the feature exists
                    self.assertEqual(self.errors(" ".join(name for name in STORE.split() if name != condition)), [])

    def test_a_permission_text_must_not_promise_a_live_feature(self):
        for text in ("sendet den Standort an die ÖBB", "Der Aussteige-Wecker", "im Zug-Radar", "zeigt Abfahrten", "Für Live-Verbindungen"):
            with self.subTest(text=text):
                self.info(NSLocationWhenInUseUsageDescription=text)
                self.assertEqual(len(self.errors()), 1)
                self.assertEqual(self.errors("APPSTORE NOACCOUNTS"), [])
        self.info(NSLocationTemporaryUsageDescriptionDictionary={"TripRecording": "Für das Zug-Radar"})
        self.assertIn("NSLocationTemporaryUsageDescriptionDictionary.TripRecording", self.errors()[0])

    def test_the_store_variant_is_for_the_iphone(self):
        self.info(UIDeviceFamily=[1, 2])
        self.assertEqual(len(self.errors()), 1)
        self.assertIn("TARGETED_DEVICE_FAMILY=1", self.errors()[0])
        self.info()
        self.plist(self.widget, "Info.plist", dict(WIDGET_INFO, UIDeviceFamily=[1, 2]))
        self.assertIn("KlimaBilanzWidgets.appex: UIDeviceFamily", self.errors()[0])

    def test_one_version_for_app_and_widgets(self):
        self.plist(self.widget, "Info.plist", dict(WIDGET_INFO, CFBundleVersion="733"))
        self.assertEqual(self.errors(), ["KlimaBilanzWidgets.appex: Build 733 statt 734"])
        self.plist(self.widget, "Info.plist", WIDGET_INFO)
        found = self.errors(version="1.7.0", build="800")
        self.assertEqual(len(found), 4, found)

    def test_unresolved_settings_and_foreign_ids(self):
        self.info(CFBundleDisplayName="$(PRODUCT_NAME)")
        self.assertIn("CFBundleDisplayName ist nicht aufgelöst", self.errors()[0])
        self.info(CFBundleIdentifier="com.knitelarlberg.klimabilanz.TEAM")
        self.assertIn("statt com.knitelarlberg.klimabilanz", self.errors()[0])
        self.info()
        self.plist(self.widget, "Info.plist", dict(WIDGET_INFO, CFBundleIdentifier="com.example.widgets"))
        self.assertIn("gehört nicht zu", self.errors()[0])

    def test_a_bundle_without_its_binary_is_not_fine(self):
        # Every look into the binary would find nothing to complain about.
        for path in (os.path.join(self.app, "KlimaBilanz"), os.path.join(self.widget, "KlimaBilanzWidgets")):
            with self.subTest(path=path):
                os.rename(path, path + ".gone")
                found = self.errors()
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"das Programm {os.path.basename(path)} fehlt", found[0])
                os.rename(path + ".gone", path)

    def test_extensions_in_either_folder_are_checked(self):
        os.makedirs(os.path.join(self.app, "Extensions"))
        os.rename(self.widget, os.path.join(self.app, "Extensions", "KlimaBilanzWidgets.appex"))
        self.widget = os.path.join(self.app, "Extensions", "KlimaBilanzWidgets.appex")
        self.assertEqual(self.errors(), [])
        self.binary(("__TEXT", "__cstring", b"altstore://source?url=\0"), folder=self.widget)
        self.assertEqual(len(self.errors()), 1, "found once, not again as a file of the app")

    def test_the_widgets_must_be_there(self):
        os.rename(self.widget, os.path.join(self.tmp.name, "gone"))
        self.assertIn("die Widget-Erweiterung fehlt in PlugIns/", self.errors()[0])

    # --- AppConfig.json ------------------------------------------------------------------------------------

    def test_no_address_of_a_service_the_variant_does_not_have(self):
        for key, without in (("updateManifestURL", "APPSTORE"), ("liveConfigURL", "NOLIVE"), ("apiBaseURL", "NOACCOUNTS")):
            with self.subTest(key=key):
                self.write(self.app, "AppConfig.json", json.dumps(dict(CONFIG, **{key: "https://example.org"})).encode())
                found = self.errors()
                self.assertEqual(len(found), 1, found)
                self.assertIn(key, found[0])
                if without != "APPSTORE":
                    self.assertEqual(self.errors(" ".join(name for name in STORE.split() if name != without)), [])

    def test_the_app_links_its_pages_and_has_somebody_to_write_to(self):
        for key, value, wanted in (("siteURL", "", "verlinkt weder Datenschutzerklärung"), ("siteURL", "https://seite.at/app", "siteURL"),
                                   ("siteURL", "https://{{SEITE}}/", "siteURL"), ("supportEmail", "", "KONTAKT_EMAIL"),
                                   ("supportEmail", "{{EMAIL}}", "KONTAKT_EMAIL"), ("supportEmail", "ich@example.com", "KONTAKT_EMAIL")):
            with self.subTest(key=key, value=value):
                self.write(self.app, "AppConfig.json", json.dumps(dict(CONFIG, **{key: value})).encode())
                errors, warnings, _ = self.check()
                self.assertEqual((len(errors), warnings), (1, []), errors)
                self.assertIn(wanted, errors[0])
                if key == "supportEmail" and value:
                    self.assertNotIn(value, errors[0], "the log is public")
                errors, warnings, _ = self.check(allow_pending=True)
                self.assertEqual((errors, len(warnings)), ([], 1), "a build for internal testers may go without")

    # --- Assets.car ----------------------------------------------------------------------------------------

    def test_no_landeswappen_in_a_store_build(self):
        self.write(self.app, "Assets.car", b"BOMStore\0AppIconPreview-Alpin\0")
        errors, _, fine = self.check()
        self.assertEqual(errors, [])
        self.assertIn("KlimaBilanz.app/Assets.car: keine Landeswappen", fine)
        self.write(self.app, "Assets.car", b"BOMStore\0Wappen/AT-7-chip\0\0Wappen/AT-7\0Wappen/AT-7\0")
        found = self.errors()
        self.assertEqual(len(found), 1, found)
        self.assertIn("2 Landeswappen (Wappen/AT-7 …)", found[0])
        self.assertIn("EXCLUDED_SOURCE_FILE_NAMES=Wappen.xcassets", found[0])

    def test_the_log_says_whether_live_addresses_are_still_linked(self):
        none = "Live-Dienste: keine ihrer Adressen steht im Programm"
        self.assertIn(none, self.check()[2])
        self.write(self.app, "KlimaBilanz", macho([("__TEXT", "__cstring", b"https://fahrplan.oebb.at/gate\0https://anachb.vor.at/hamm/gate\0")]))
        errors, warnings, fine = self.check()
        self.assertEqual((errors, warnings), ([], []), "KlimaCore is linked in every variant")
        self.assertNotIn(none, fine)
        self.assertTrue(any("im Programm stehen noch fahrplan.oebb.at, anachb.vor.at (" in line for line in fine), fine)
        self.assertFalse(any(line.startswith("Live-Dienste") for line in self.check("APPSTORE NOACCOUNTS")[2]), "intern has live data")

    def test_no_file_of_the_live_features_without_live_data(self):
        none = "KlimaBilanz.app: keine Dateien der Live-Funktionen"
        self.write(self.app, "hinweis.wav", b"RIFF")
        self.write(self.app, "tariffs.json", b"{}")
        errors, _, fine = self.check()
        self.assertEqual(errors, [])
        self.assertIn(none, fine)
        for name in ("coverage_rules.json", "exitalarm-sanft.wav", "exitalarm-glocke.wav"):
            self.write(self.app, name, b"{}")
        found, _, fine = self.check()
        self.assertEqual(len(found), 1, found)
        self.assertIn("Dateien der Live-Funktionen (coverage_rules.json, exitalarm-glocke.wav, exitalarm-sanft.wav)", found[0])
        self.assertIn("EXCLUDED_SOURCE_FILE_NAMES mit exitalarm-*.wav coverage_rules.json", found[0])
        self.assertNotIn(none, fine)
        errors, _, fine = self.check("APPSTORE NOACCOUNTS")
        self.assertEqual(errors, [], "the internal variant has the live features")
        self.assertNotIn(none, fine)

    # --- leftover texts ------------------------------------------------------------------------------------

    def binary(self, *sections, folder=None, **options):
        self.write(folder or self.app, "KlimaBilanz" if folder is None else "KlimaBilanzWidgets", macho(list(sections), **options))

    def test_a_leftover_text_is_an_error_and_shows_its_literal(self):
        self.binary(("__TEXT", "__cstring", "Fahrt\0Tipp auf „In AltStore aktualisieren“\0Ende\0".encode()))
        self.assertEqual(self.errors(), ["APPSTORE: „AltStore“ 1× in KlimaBilanz.app (Texte über AltStore) – Tipp auf „In AltStore aktualisieren“"])
        self.binary(("__TEXT", "__cstring", b"\0"))
        self.binary(("__TEXT", "__cstring", "Mit Google anmelden\0".encode()), folder=self.widget)
        self.assertIn("NOACCOUNTS: „Mit Google anmelden“ 1× in KlimaBilanzWidgets.appex", self.errors()[0])
        self.assertEqual(self.errors("APPSTORE NOLIVE"), [])

    def test_only_loaded_data_counts(self):
        # The symbol table is stripped from an archive, and four letters in machine code are no text.
        self.binary(("__TEXT", "__text", b"AltStore"), ("__DATA", "__bss", b"AltStore"), symbols=IMPORTS + b"_$s11KlimaBilanz13AltStoreView\0")
        self.assertEqual(self.errors(), [])
        self.binary(("__TEXT", "__const", b"\0AltStoreView\0"), ("__DATA", "__data", b"SideStore"))
        self.assertEqual(len(self.errors()), 2)

    def test_universal_binaries_are_read_too(self):
        self.binary(("__TEXT", "__cstring", b"altstore://source?url=\0"), fat=True)
        self.assertEqual(len(self.errors()), 1)

    def test_text_files_of_the_bundle_are_searched(self):
        # JSON may escape what the source writes plainly.
        titles = json.dumps({"title": "Nächste Abfahrten", "path": "a/b"}).replace("/", "\\/").encode("ascii")
        self.write(self.app, "Metadata.appintents/extract.actionsdata", titles)
        self.assertIn("in KlimaBilanz.app/Metadata.appintents/extract.actionsdata", self.errors()[0])
        self.write(self.app, "Metadata.appintents/extract.actionsdata", b"{}")
        self.write(self.widget, "Metadata.appintents/root.ssu.yaml", "- metadata:\n    name: PlanConnectionIntent_3\n".encode())
        found = self.errors()
        self.assertEqual(len(found), 1, found)
        self.assertIn("KlimaBilanzWidgets.appex/Metadata.appintents/root.ssu.yaml", found[0])

    def test_pending_compile_outs_are_warnings_only_when_asked(self):
        self.binary(("__TEXT", "__cstring", "AltStore\0Nächste Abfahrten\0".encode()))
        with mock.patch.dict(check.PENDING, {"APPSTORE": "T2"}, clear=True):
            self.assertEqual(len(self.errors()), 2, "the upload does not go through with leftovers")
            errors, warnings, _ = self.check(allow_pending=True)
            self.assertEqual((len(errors), len(warnings)), (1, 1))
            self.assertIn("NOLIVE", errors[0])
            self.assertTrue(warnings[0].endswith("[offen: T2]"), warnings)

    def test_a_finished_condition_asks_for_its_line_to_go(self):
        with mock.patch.dict(check.PENDING, {"NOLIVE": "T3"}, clear=True):
            fine = self.check()[2]
        self.assertTrue(any("NOLIVE" in line and "Zeile in PENDING löschen (T3)" in line for line in fine), fine)
        self.assertFalse(any("APPSTORE" in line and "PENDING" in line for line in fine), fine)

    def test_every_phrase_can_be_seen_in_a_binary(self):
        """Swift keeps literals of up to 15 bytes in the machine code: such a phrase would never be found, and the check would always
        pass. Each phrase has to be in a longer literal (between interpolations) or be the name of a type."""
        literals, types = {"code": [], "packages": []}, set()
        for place, folders in (("code", ("App/Sources", "Shared", "Widgets/Sources")), ("packages", ("Packages/*/Sources",))):
            for folder in folders:
                for path in glob.glob(os.path.join(ROOT, folder, "**", "*.swift"), recursive=True):
                    with open(path, encoding="utf-8") as f:
                        source = f.read()
                    types.update(re.findall(r"\b(?:struct|class|enum|actor) (\w+)", source))
                    for line in source.split("\n"):
                        if line.lstrip().startswith("//"):
                            continue
                        for literal in re.findall(r'"((?:[^"\\]|\\.)*)"', line):
                            literals[place] += [part for part in re.split(r"\\\((?:[^()]|\([^()]*\))*\)", literal) if len(part.encode()) > 15]
        for condition, phrases in check.FORBIDDEN.items():
            for phrase, _ in phrases:
                with self.subTest(condition=condition, phrase=phrase):
                    self.assertTrue(phrase in types or any(phrase in literal for literal in literals["code"]),
                                    "in no literal of more than 15 bytes")
                    self.assertFalse(any(phrase in literal for literal in literals["packages"]),
                                     "the packages know no conditions: this phrase could never go away")

    # --- App Intents ---------------------------------------------------------------------------------------

    def test_texts_apple_refuses_in_app_intents(self):
        def metadata(description):
            return json.dumps({"actions": {"Ask": {"title": {"key": "Frag Siri nicht"[:4]}, "identifier": "OpeniPhoneIntent", "descriptionMetadata": {
                "descriptionText": {"alternatives": [], "key": description}}, "systemProtocols": ["com.apple.link.systemProtocol.SetValue"]}}}).encode()
        self.write(self.widget, check.INTENTS, metadata("Was die Zahl macht, bestimmst du"))
        self.assertEqual(self.errors(), [], "identifiers are no texts")
        for text, word in (("Entsteht auf deinem iPhone.", "iPhone"), ("Sag Siri Bescheid", "Siri"), ("Öffnet die Mac-App", "Mac")):
            with self.subTest(text=text):
                self.write(self.widget, check.INTENTS, metadata(text))
                found = self.errors()
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"KlimaBilanzWidgets.appex: ein Kurzbefehl-Text nennt „{word}“", found[0])

    # --- compile conditions --------------------------------------------------------------------------------

    @staticmethod
    def log(app=STORE, widget=STORE, core=""):
        call = "    builtin-SwiftDriver -- /Applications/Xcode.app/usr/bin/swiftc -module-name {} -O {} @/x/{}.SwiftFileList -DSWIFT_PACKAGE_LIKE\n"
        return "CompileC -DAPPSTORE x.c\n" + "".join(
            call.format(module, " ".join("-D" + name for name in names.split()), module)
            for module, names in (("KlimaBilanz", app), ("KlimaBilanzWidgets", widget), ("KlimaCore", core)) if names is not None)

    def test_the_conditions_reached_the_compiler(self):
        self.assertEqual(self.errors(build_log=self.log()), [])
        for log, expected in ((self.log(app=""), "KlimaBilanz: mit keiner Bedingung übersetzt"),
                              (self.log(widget="APPSTORE"), "KlimaBilanzWidgets: mit APPSTORE übersetzt statt APPSTORE NOLIVE NOACCOUNTS"),
                              (self.log(widget=None), "KlimaBilanzWidgets: kein Compiler-Aufruf"),
                              (self.log(core="NOLIVE"), "KlimaCore: Paket mit NOLIVE übersetzt")):
            with self.subTest(expected=expected):
                found = self.errors(build_log=log)
                self.assertEqual(len(found), 1, found)
                self.assertIn(expected, found[0])
        # Nothing to read is no proof against the app: a warning while compile-outs are pending, an error for the build that counts.
        errors, warnings, _ = check.check(self.app, check.appstore_flavor.parse_conditions(STORE), build_log="", allow_pending=True)
        self.assertEqual(errors, [])
        self.assertEqual(sum(line.endswith(check.NOT_CHECKED) for line in warnings), 2)
        self.assertEqual(len(self.errors(build_log="")), 2)

    # --- signature -----------------------------------------------------------------------------------------

    def test_the_signature(self):
        good = {"com.apple.security.application-groups": [GROUP], "com.apple.developer.team-identifier": "SECRETTEAM"}
        options = dict(signed=True, app_group=GROUP)
        self.assertEqual(self.errors(read_entitlements=lambda path: good, **options), [])
        for entitlements, expected in ((dict(good, **{"com.apple.security.application-groups": []}), "ohne die App-Gruppe"),
                                       (dict(good, **{"get-task-allow": True}), "get-task-allow"),
                                       (dict(good, **{"com.apple.developer.applesignin": ["Default"]}), "Sign in with Apple"),
                                       (None, "keine lesbare Signatur")):
            with self.subTest(expected=expected):
                found = self.errors(read_entitlements=lambda path: entitlements, **options)
                self.assertEqual(len(found), 2, "app and extension")
                self.assertIn(expected, found[0])
                self.assertNotIn("SECRETTEAM", " ".join(found), "the logs are public")

    # --- the command ---------------------------------------------------------------------------------------

    def run_main(self, *argv, summary=None):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": summary or ""}):
            code = check.main(list(argv))
        return code, out.getvalue()

    def test_the_command(self):
        summary = os.path.join(self.tmp.name, "summary.md")
        code, out = self.run_main("--app", self.app + "/", "--conditions", STORE, "--version", "1.6.0", "--build", "734", summary=summary)
        self.assertEqual(code, 0, out)
        self.assertIn("--- 0 Fehler, 0 offen", out)
        with open(summary, encoding="utf-8") as f:
            self.assertIn("### App-Store-Variante `APPSTORE NOLIVE NOACCOUNTS`", f.read())
        self.binary(("__TEXT", "__cstring", b"SideStore\0"))
        code, out = self.run_main("--app", self.app, "--conditions", STORE)
        self.assertEqual(code, 1)
        self.assertIn("::error title=App-Store-Variante::APPSTORE: „SideStore“", out)

    def test_wrong_calls_fail(self):
        for argv in (("--app", self.app, "--conditions", "APPSTORE NOLIFE"), ("--app", self.app, "--conditions", "NOLIVE"),
                     ("--app", self.tmp.name, "--conditions", STORE)):
            with self.subTest(argv=argv):
                code, out = self.run_main(*argv)
                self.assertEqual(code, 1)
                self.assertIn("::error", out)


if __name__ == "__main__":
    unittest.main()
