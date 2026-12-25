"""Unit tests for scripts/check_integration.py (run by CI: python3 -m unittest discover -s scripts -p 'test_*.py')."""
import importlib.util
import os
import plistlib
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_spec = importlib.util.spec_from_file_location("check_integration", os.path.join(ROOT, "scripts", "check_integration.py"))
check = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check)


class CheckIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = self.tmp.name
        self.write("App/Sources/Views.swift", "struct DashboardView {\n}\nstruct TripsView {\n}\n")
        self.write("Shared/Theme.swift", "enum Theme {\n    static let accent = 1\n}\n")
        self.write("Widgets/Sources/Widget.swift", "struct AmortizationWidget {\n    func body() {}\n}\n")

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, relative, text):
        path = os.path.join(self.repo, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)

    def problems(self, **kwargs):
        kwargs.setdefault("contract", ["DashboardView", "TripsView"])
        return check.run_checks(self.repo, **kwargs)

    # --- the original checks -------------------------------------------------------------------------------

    def test_clean_tree_passes(self):
        self.assertEqual(self.problems(), [])

    def test_missing_contract_type_is_reported(self):
        self.assertEqual(self.problems(contract=["DashboardView", "TicketView"]), ["[missing] contract type TicketView"])

    def test_duplicate_type_in_the_app_target(self):
        self.write("App/Sources/Other.swift", "struct TripsView {\n}\n")
        found = self.problems()
        self.assertEqual(len(found), 1)
        self.assertTrue(found[0].startswith("[dup:App] TripsView"))

    def test_private_types_may_repeat(self):
        self.write("App/Sources/Other.swift", "private struct Helper {\n}\n")
        self.write("App/Sources/More.swift", "private struct Helper {\n}\n")
        self.assertEqual(self.problems(), [])

    def test_unbalanced_braces(self):
        self.write("App/Sources/Broken.swift", "struct Broken {\n")
        found = self.problems()
        self.assertEqual(len(found), 1)
        self.assertTrue(found[0].startswith("[braces] App/Sources/Broken.swift"))

    # --- the network guard ---------------------------------------------------------------------------------

    def test_urlsession_in_the_widget_target_fails(self):
        self.write("Widgets/Sources/Widget.swift", "struct AmortizationWidget {\n    let s = URLSession.shared\n}\n")
        found = self.problems()
        self.assertEqual(len(found), 1)
        self.assertIn("[network] Widgets/Sources/Widget.swift:2: URLSession", found[0])

    def test_every_network_name_is_caught_in_widgets_and_shared(self):
        for name in ("URLSession", "URLRequest", "HafasClient", "LiveDataService"):
            for relative in ("Widgets/Sources/Widget.swift", "Shared/Theme.swift"):
                with self.subTest(name=name, file=relative):
                    self.write(relative, f"struct Probe {{\n    var x: {name}?\n}}\n")
                    found = self.problems()
                    self.assertEqual(len(found), 1, found)
                    self.assertIn(f"{relative}:2: {name}", found[0])
                    self.write("Widgets/Sources/Widget.swift", "struct AmortizationWidget {\n}\n")
                    self.write("Shared/Theme.swift", "enum Theme {\n}\n")

    def test_the_app_target_may_use_the_network(self):
        self.write("App/Sources/Live.swift", "struct LiveClient {\n    let s = URLSession.shared\n    var r: URLRequest?\n}\n")
        self.assertEqual(self.problems(), [])

    def test_comments_and_strings_do_not_count(self):
        self.write("Shared/Notes.swift", '''// never URLSession here
/* HafasClient is app-only
   /* nested URLRequest */ still a comment */
enum Notes {
    static let text = "URLSession is not used"
    static let raw = #"URLRequest \\(not code)"#
    static let many = """
        LiveDataService
        HafasClient
        """
    static func f(_ x: Int) -> String { "\\(x) URLSession" }
}
''')
        self.assertEqual(self.problems(), [])

    def test_code_inside_a_string_interpolation_counts(self):
        # "\(URLSession.shared)" runs the network call: only the text of a string is blanked, never its interpolations.
        self.write("Shared/Interp.swift", 'enum I {\n    static let a = "x \\(URLSession.shared) y"\n'
                   '    static let b = """\n        \\(LiveDataService.shared)\n        """\n'
                   '    static let c = #"raw \\#(HafasClient())"#\n    static let d = "ok \\(f(")", URLRequest(url: u))"\n}\n')
        found = self.problems()
        self.assertEqual(len(found), 4, found)
        for name, line in (("URLSession", 2), ("LiveDataService", 4), ("HafasClient", 6), ("URLRequest", 7)):
            self.assertTrue(any(f"Shared/Interp.swift:{line}: {name}" in item for item in found), (name, found))

    def test_text_next_to_an_interpolation_does_not_count(self):
        self.write("Shared/Text.swift", 'enum T {\n    static func a(_ n: Int) -> String { "\\(n) URLSession \\(n)" }\n'
                   '    static let b = #"\\(HafasClient()) is text in a raw string"#\n}\n')
        self.assertEqual(self.problems(), [])

    def test_code_after_a_string_with_a_slash_pair_still_counts(self):
        self.write("Shared/Url.swift", 'enum U {\n    static let a = "https://example.org"; static let s = URLSession.shared\n}\n')
        found = self.problems()
        self.assertEqual(len(found), 1)
        self.assertIn("Shared/Url.swift:2: URLSession", found[0])

    def test_line_numbers_survive_multiline_comments_and_strings(self):
        self.write("Shared/Lines.swift", 'enum L {\n    /* one\n       two */\n    static let s = """\n        a\n        """\n    var r: URLRequest?\n}\n')
        found = self.problems()
        self.assertEqual(len(found), 1)
        self.assertIn("Shared/Lines.swift:7: URLRequest", found[0])

    def test_allow_list_permits_exactly_the_listed_names_in_the_listed_file(self):
        self.write("Shared/Net.swift", "enum Net {\n    var a: URLSession?\n    var b: URLRequest?\n}\n")
        allow = {"Shared/Net.swift": (("URLSession",), "test")}
        found = self.problems(allow=allow)
        self.assertEqual(len(found), 1)
        self.assertIn("Shared/Net.swift:3: URLRequest", found[0])
        self.write("Widgets/Sources/Widget.swift", "struct AmortizationWidget {\n    var a: URLSession?\n}\n")
        self.assertEqual(len(self.problems(allow=allow)), 2)

    def test_the_shipped_allow_list_is_empty(self):
        # Nothing in Widgets/ or Shared/ may use the network today; a new entry needs a reviewed reason.
        self.assertEqual(check.NETWORK_ALLOW, {})

    # --- sideload compatibility ----------------------------------------------------------------------------

    YML = """settings:
  base:
    # MARK: appstore
    KB_FLAVOR_CONDITIONS: ""
targets:
  KlimaBilanz:
    sources:
      - path: App/Sources
      - path: App/Resources
    info:
      properties:
        NSLocationWhenInUseUsageDescription: "Text"
        NSLocationAlwaysAndWhenInUseUsageDescription: "Text"
        NSAlarmKitUsageDescription: "Text"
        # a comment between the key and its modes
        UIBackgroundModes:
          - fetch
          # - voip (commented out)
          - location
        BGTaskSchedulerPermittedIdentifiers:
          - com.example.refresh
    settings:
      base:
        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) $(KB_FLAVOR_CONDITIONS)"
  KlimaBilanzWidgets:
    sources:
      - path: Widgets/Resources   # a comment
    settings:
      base:
        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) $(KB_FLAVOR_CONDITIONS)"
"""

    @staticmethod
    def entitlements(*keys):
        rows = "".join(f"\t<key>{k}</key>\n\t<true/>\n" for k in keys)
        return ('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n' + rows + '</dict>\n</plist>\n')

    def sideload_tree(self, yml=None, entitlements=("com.apple.security.application-groups",)):
        self.write("project.yml", self.YML if yml is None else yml)
        self.write("App/Supporting/KlimaBilanz-Sideload.entitlements", self.entitlements(*entitlements))
        self.write("Shared/Defaults.swift", "enum Defaults {\n    static let own = UserDefaults.standard\n}\n")
        for folder in ("App/Resources", "Widgets/Resources"):
            self.manifest(folder)

    def manifest(self, folder, **changes):
        """A valid privacy manifest for code that uses UserDefaults and nothing else."""
        content = {"NSPrivacyTracking": False, "NSPrivacyCollectedDataTypes": [], "NSPrivacyAccessedAPITypes": [self.api("UserDefaults", "CA92.1")]}
        content.update(changes)
        self.write(f"{folder}/PrivacyInfo.xcprivacy", plistlib.dumps(content).decode())

    @staticmethod
    def api(category, *reasons):
        return {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategory" + category, "NSPrivacyAccessedAPITypeReasons": list(reasons)}

    def test_a_tree_without_project_yml_is_not_checked(self):
        self.assertEqual(check.sideload_problems(self.repo), [])

    def test_the_reviewed_sideload_setup_passes(self):
        self.sideload_tree()
        self.write("App/Sources/Alarm.swift", "import AlarmKit\nimport CoreLocation\nstruct Alarmer {\n    let m = CLLocationManager()\n"
                   "    func a() { m.requestAlwaysAuthorization(); m.allowsBackgroundLocationUpdates = true }\n}\n")
        self.assertEqual(self.problems(), [])

    def test_an_entitlement_that_needs_a_paid_account_fails(self):
        for key in ("com.apple.developer.applesignin", "aps-environment", "com.apple.developer.usernotifications.time-sensitive",
                    "com.apple.developer.usernotifications.critical-alerts", "com.apple.developer.associated-domains"):
            with self.subTest(key=key):
                self.sideload_tree(entitlements=("com.apple.security.application-groups", key))
                found = self.problems()
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"[sideload] App/Supporting/KlimaBilanz-Sideload.entitlements: entitlement {key}", found[0])

    def test_only_the_sideload_entitlements_count(self):
        # The generated KlimaBilanz.entitlements of the Xcode project carries Sign in with Apple for signed builds; CI never signs with it.
        self.sideload_tree()
        self.write("App/Supporting/KlimaBilanz.entitlements", self.entitlements("com.apple.developer.applesignin"))
        self.assertEqual(self.problems(), [])

    def test_a_broken_entitlements_file_is_reported(self):
        self.sideload_tree()
        self.write("App/Supporting/KlimaBilanz-Sideload.entitlements", "not a plist")
        found = self.problems()
        self.assertEqual(len(found), 1)
        self.assertIn("not a property list", found[0])

    def test_a_background_mode_off_the_list_fails(self):
        for mode in ("audio", "voip", "remote-notification", "processing", "bluetooth-central"):
            with self.subTest(mode=mode):
                self.sideload_tree(yml=self.YML.replace("          - location\n", f"          - location\n          - {mode}\n"))
                found = self.problems()
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"UIBackgroundModes {mode}", found[0])

    def test_a_commented_out_mode_does_not_count(self):
        self.sideload_tree()
        self.assertEqual(check._background_modes(self.YML), ["fetch", "location"])

    def test_each_framework_needs_its_usage_string(self):
        cases = [("import AlarmKit\nenum A {}\n", "NSAlarmKitUsageDescription"),
                 ("import CoreLocation\nstruct L {\n    let m = CLLocationManager()\n}\n", "NSLocationWhenInUseUsageDescription"),
                 ("struct L {\n    func f(_ m: Int) { m.requestAlwaysAuthorization() }\n}\n", "NSLocationAlwaysAndWhenInUseUsageDescription")]
        for source, key in cases:
            with self.subTest(key=key):
                self.sideload_tree(yml=self.YML.replace(f"        {key}:", "        Unrelated:"))
                self.write("App/Sources/Use.swift", source)
                found = self.problems()
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"project.yml: {key} is missing", found[0])
                self.write("App/Sources/Use.swift", "struct Use {\n}\n")

    def test_background_location_needs_the_location_mode(self):
        self.sideload_tree(yml=self.YML.replace("          - location\n", ""))
        self.write("App/Sources/Use.swift", "struct Use {\n    func f(_ m: Int) { m.allowsBackgroundLocationUpdates = true }\n}\n")
        found = self.problems()
        self.assertEqual(len(found), 1, found)
        self.assertIn("lacks location", found[0])

    def test_names_in_comments_and_strings_do_not_ask_for_a_usage_string(self):
        self.sideload_tree(yml=self.YML.replace("        NSAlarmKitUsageDescription:", "        Unrelated:"))
        self.write("App/Sources/Notes.swift", '// import AlarmKit\nenum Notes {\n    static let text = "import AlarmKit and CLLocationManager"\n}\n')
        self.assertEqual(self.problems(), [])

    def test_the_shipped_lists_stay_short(self):
        # A new entitlement or background mode is a decision of the owner: it goes on the list together with its reason.
        self.assertEqual(sorted(check.ALLOWED_SIDELOAD_ENTITLEMENTS), ["com.apple.security.application-groups"])
        self.assertEqual(sorted(check.ALLOWED_BACKGROUND_MODES), ["fetch", "location"])
        self.assertTrue(all(reason for reason in {**check.ALLOWED_SIDELOAD_ENTITLEMENTS, **check.ALLOWED_BACKGROUND_MODES}.values()))

    def test_the_repository_is_sideload_compatible(self):
        self.assertEqual(check.sideload_problems(ROOT), [])

    # --- the App Store variants ----------------------------------------------------------------------------

    def test_known_conditions_pass(self):
        self.sideload_tree()
        self.write("App/Sources/Flags.swift", """#if APPSTORE && !DEBUG
let a = 1
#elseif !(NOLIVE || NOACCOUNTS) && canImport(UIKit) && !targetEnvironment(simulator) && compiler(>=6.0) && os(iOS)
let a = 2
#else
let a = 3
#endif
""")
        self.assertEqual(self.problems(), [])

    def test_an_unknown_condition_is_a_typo(self):
        # `#if NOLIFE` is never true: the code would quietly stay in the store build.
        for relative in ("App/Sources/Flags.swift", "Shared/Flags.swift", "Widgets/Sources/Flags.swift"):
            for line, name in (("#if NOLIFE", "NOLIFE"), ("#if APPSTORE || APP_STORE", "APP_STORE"), ("  #elseif !NoLive", "NoLive")):
                with self.subTest(file=relative, line=line):
                    self.write(relative, f"let x = 1\n#if DEBUG\n#endif\n{line}\n#endif\n")
                    found = self.problems()
                    self.assertEqual(len(found), 1, found)
                    self.assertIn(f"[flavor] {relative}:4: #if {name} –", found[0])
            self.write(relative, "let x = 1\n")

    def test_conditions_in_comments_and_strings_do_not_count(self):
        self.write("App/Sources/Flags.swift", '// #if NOLIFE\n/*\n#if NOLIFE\n*/\nlet s = """\n#if NOLIFE\n"""\n')
        self.assertEqual(self.problems(), [])

    def test_what_a_variant_compiles(self):
        source = """a
#if !NOLIVE
b
#if DEBUG
c
#endif
#elseif APPSTORE && !(NOACCOUNTS || DEBUG)
d
#else
e
#endif
let s = "#if NOLIVE"  // #if NOLIVE
#if canImport(UIKit) && compiler(>=6.0) && !targetEnvironment(simulator)
f
#endif
"""
        for conditions, wanted in ((), "abf"), (("DEBUG",), "abcf"), (("APPSTORE", "NOLIVE"), "adf"), (("APPSTORE", "NOLIVE", "NOACCOUNTS"), "aef"):
            with self.subTest(conditions=conditions):
                seen = check.variant_source(source, conditions)
                self.assertEqual("".join(line for line in seen.split("\n") if len(line) == 1), wanted)
                self.assertEqual(seen.count("\n"), source.count("\n"), "line numbers stay")
                self.assertIn('let s = "#if NOLIVE"', seen)
        with self.assertRaises(ValueError):
            check.variant_source("#if A == 1\n#endif\n", ())

    def test_a_package_cannot_ask_for_a_variant(self):
        self.write("Packages/KlimaCore/Sources/KlimaCore/Live.swift", "#if canImport(FoundationNetworking)\n#endif\n#if !NOLIVE\n#endif\n")
        found = self.problems()
        self.assertEqual(len(found), 1, found)
        self.assertIn("[flavor] Packages/KlimaCore/Sources/KlimaCore/Live.swift:3: #if NOLIVE is never true here", found[0])
        self.write("Packages/KlimaCore/Sources/KlimaCore/Live.swift", "#if SOME_PACKAGE_FLAG\n#endif\n")
        self.assertEqual(self.problems(), [])

    def test_the_sideload_build_has_no_conditions(self):
        for value in ('"APPSTORE"', "APPSTORE NOLIVE", '"NOLIVE"  # for a test'):
            with self.subTest(value=value):
                self.sideload_tree(yml=self.YML.replace('KB_FLAVOR_CONDITIONS: ""', f"KB_FLAVOR_CONDITIONS: {value}"))
                found = self.problems()
                self.assertEqual(len(found), 1, found)
                self.assertIn("the sideload build has no conditions", found[0])
        self.sideload_tree(yml=self.YML.replace('    KB_FLAVOR_CONDITIONS: ""\n', ""))
        self.assertIn("(missing)", self.problems()[0])

    def test_both_targets_get_the_conditions(self):
        line = '        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) $(KB_FLAVOR_CONDITIONS)"\n'
        head, first, second = self.YML.split(line)[0], *self.YML.split(line)[1:]
        for name, yml in (("KlimaBilanz", head + first + line + second), ("KlimaBilanzWidgets", head + line + first + second),
                          # Without $(inherited) a Debug build would lose DEBUG.
                          ("KlimaBilanzWidgets", head + line + first + line.replace("$(inherited) ", "") + second)):
            with self.subTest(name=name):
                self.sideload_tree(yml=yml)
                found = self.problems()
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"[flavor] project.yml: {name} needs SWIFT_ACTIVE_COMPILATION_CONDITIONS", found[0])

    # --- the privacy manifests -----------------------------------------------------------------------------

    # --- App Intents ----------------------------------------------------------------------------------------

    def test_an_app_intent_does_not_name_a_product_of_apple(self):
        intent = ('import AppIntents\nstruct AskIntent: AppIntent {{\n    static let title: LocalizedStringResource = "{title}"\n'
                  '    static let description = IntentDescription(\n        "{description}", categoryName: "Zahlen")\n'
                  '    @Parameter(title: "{parameter}", default: .trips)\n    var question: Q\n}}\n'
                  'struct S: AppShortcutsProvider {{\n    static var appShortcuts: [AppShortcut] {{\n        AppShortcut(intent: AskIntent(),\n'
                  '            phrases: ["Frag \\(.applicationName)", "{phrase}"], shortTitle: "Fragen")\n    }}\n}}\n')
        fine = {"title": "Frag", "description": "Auf deinem Gerät, was die Zahl macht, bestimmst du. Mit Ananas-Smoothie.", "parameter": "Frage", "phrase": "Zahlen"}
        self.write("Shared/Ask.swift", intent.format(**fine))
        self.assertEqual(self.problems(), [], "„macht“ is not a Mac")
        for place, text, line in (("title", "Frag Siri", 3), ("description", "Auf deinem iPhone.", 5), ("parameter", "Apple Health", 6), ("phrase", "Mac öffnen", 12)):
            with self.subTest(place=place):
                self.write("Shared/Ask.swift", intent.format(**dict(fine, **{place: text})))
                found = self.problems()
                self.assertEqual(len(found), 1, found)
                self.assertTrue(found[0].startswith(f"[intents] Shared/Ask.swift:{line}: "), found[0])

    def test_other_texts_may_name_the_iphone(self):
        self.write("App/Sources/Siri.swift", 'import AppIntents\nimport SwiftUI\nstruct SiriView {\n    // IntentDescription("Siri")\n'
                                             '    let body = Text("Frag Siri auf deinem iPhone")\n}\n')
        self.write("App/Sources/Plain.swift", 'struct Plain {\n    let title: LocalizedStringResource = "Auf dem iPhone"\n}\n')
        self.assertEqual(self.problems(), [])

    # --- no Beta on the App Store ---------------------------------------------------------------------------

    def test_a_text_that_says_beta_fails(self):
        self.write("App/Sources/Plain.swift", 'import SwiftUI\n// (Beta) in a comment\n/* Beta */\nlet url = "itms-beta://"\nlet name = "Betastraße, Alphabeta"\n')
        self.assertEqual(self.problems(), [])
        self.write("App/Sources/Plain.swift", 'let title = "Erkennung"\nlet text = """\n    Diese Funktion\n    ist eine Beta.\n    """\n')
        self.write("Packages/KlimaCore/Sources/KlimaCore/Hub.swift", 'let line = "Schlägt vor (Beta)"   // the hub\n')
        self.write("Packages/KlimaCore/Tests/KlimaCoreTests/HubTests.swift", 'let line = "Beta"\n')
        found = self.problems()
        self.assertEqual([line.split(": ")[0] for line in found],
                         ["[beta] App/Sources/Plain.swift:4", "[beta] Packages/KlimaCore/Sources/KlimaCore/Hub.swift:1"], found)

    def test_a_permission_text_that_says_beta_fails(self):
        self.write("project.yml", '# Beta in a comment\nNSCalendarsFullAccessUsageDescription: "Vorschläge"\nNSLocationWhenInUseUsageDescription: "Erkennung (Beta)"\n')
        self.assertEqual([line.split(": ")[0] for line in self.problems() if line.startswith("[beta]")], ["[beta] project.yml:3"])

    # --- privacy manifests ---------------------------------------------------------------------------------

    def test_a_missing_or_broken_privacy_manifest_fails(self):
        for folder in ("App/Resources", "Widgets/Resources"):
            with self.subTest(folder=folder):
                self.sideload_tree()
                path = os.path.join(self.repo, folder, "PrivacyInfo.xcprivacy")
                os.remove(path)
                self.assertEqual(self.problems(), [f"[privacy] {folder}/PrivacyInfo.xcprivacy is missing – without it App Store Connect refuses the upload"])
                self.write(f"{folder}/PrivacyInfo.xcprivacy", "<plist><dict>")
                self.assertIn("not a property list", self.problems()[0])
                self.manifest(folder, NSPrivacyTracking=True)
                self.assertEqual(len(self.problems()), 1)
                self.assertIn("NSPrivacyTracking", self.problems()[0])

    def test_the_manifest_must_be_in_the_target(self):
        self.sideload_tree(yml=self.YML.replace("      - path: Widgets/Resources   # a comment\n", ""))
        found = self.problems()
        self.assertEqual(len(found), 1, found)
        self.assertIn("[privacy] project.yml: Widgets/Resources is in no target", found[0])

    def test_an_api_without_a_reason_fails_where_it_is_linked(self):
        uptime = "struct Speed {\n    let now = ProcessInfo.processInfo.systemUptime\n}\n"
        cases = [("App/Sources/Use.swift", ["App/Resources"]), ("Widgets/Sources/Use.swift", ["Widgets/Resources"]),
                 ("Shared/Use.swift", ["App/Resources", "Widgets/Resources"]),
                 ("Packages/KlimaCore/Sources/KlimaCore/Use.swift", ["App/Resources", "Widgets/Resources"]),
                 ("Packages/KlimaCloud/Sources/KlimaCloud/Use.swift", ["App/Resources"])]
        for source, folders in cases:
            with self.subTest(source=source):
                self.sideload_tree()
                self.write(source, uptime)
                self.assertEqual(self.problems(), [f"[privacy] {folder}/PrivacyInfo.xcprivacy: SystemBootTime fehlt im Manifest, benutzt in "
                                                   f"{source}:2 (systemUptime)" for folder in folders])
                os.remove(os.path.join(self.repo, source))
        self.write("App/Sources/Use.swift", uptime)
        self.manifest("App/Resources", NSPrivacyAccessedAPITypes=[self.api("UserDefaults", "CA92.1"), self.api("SystemBootTime", "35F9.1")])
        self.assertEqual(self.problems(), [])

    def test_a_reason_for_an_api_nobody_uses_fails(self):
        self.sideload_tree()
        self.manifest("App/Resources", NSPrivacyAccessedAPITypes=[self.api("UserDefaults", "CA92.1"), self.api("DiskSpace", "E174.1")])
        self.assertEqual(self.problems(), ["[privacy] App/Resources/PrivacyInfo.xcprivacy: DiskSpace steht im Manifest, wird aber nicht benutzt"])

    def test_the_systems_defaults_are_not_read(self):
        self.sideload_tree()
        self.write("App/Sources/Use.swift", "struct Dump {\n    let all = UserDefaults.standard.dictionaryRepresentation()\n}\n")
        found = self.problems()
        self.assertEqual(len(found), 1, found)
        self.assertIn("[privacy] App/Sources/Use.swift:2: dictionaryRepresentation()", found[0])
        self.write("App/Sources/Use.swift", "// not dictionaryRepresentation(), and no systemUptime\nstruct Dump {\n}\n")
        self.assertEqual(self.problems(), [])

    # --- the signing secrets switch nothing on in ios.yml ---------------------------------------------------

    IOS_YML = """name: iOS
on: [push]
env:
  SCHEME: KlimaBilanz
jobs:
  build:
    runs-on: macos-26
    steps:
      - uses: actions/checkout@v5
      # secrets.ASC_KEY_ID in a comment does not count
      - name: Build
        run: |
          xcodebuild build
          # - name: not a step
      - name: Signed build
        if: steps.version.outputs.release == 'true' && vars.SIGNED_SIDELOAD == 'true'
        env:
          ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}
          TESTFLIGHT: 'false'
        run: bash scripts/signed_build.sh
      - name: Upload
        run: echo done
"""
    GATE = "        if: steps.version.outputs.release == 'true' && vars.SIGNED_SIDELOAD == 'true'\n"

    def workflow(self, old="", new=""):
        self.assertIn(old, self.IOS_YML)
        self.write(".github/workflows/ios.yml", self.IOS_YML.replace(old, new) if old else self.IOS_YML)
        return check.workflow_problems(self.repo)

    def test_a_gated_signed_step_passes(self):
        self.assertEqual(self.workflow(), [])

    def test_a_tree_without_the_workflow_is_not_checked(self):
        self.assertEqual(check.workflow_problems(self.repo), [])

    def test_a_signed_step_without_the_gate_fails(self):
        for condition in ("", "        if: github.event_name == 'workflow_dispatch'\n", "        if: vars.SIGNED_SIDELOAD != 'false'\n",
                          "        if: env.SIGNED_SIDELOAD == 'true'\n", "        # if: vars.SIGNED_SIDELOAD == 'true'\n"):
            with self.subTest(condition=condition):
                found = self.workflow(self.GATE, condition)
                self.assertEqual(len(found), 1, found)
                self.assertIn("[signing] .github/workflows/ios.yml:15: step „Signed build“", found[0])

    def test_an_alternative_to_the_gate_fails(self):
        found = self.workflow("&& vars.SIGNED_SIDELOAD", "|| vars.SIGNED_SIDELOAD")
        self.assertEqual(len(found), 1, found)

    def test_a_folded_condition_is_read_whole(self):
        folded = "        if: >-\n          steps.version.outputs.release == 'true' &&\n          vars.SIGNED_SIDELOAD == 'true'\n"
        self.assertEqual(self.workflow(self.GATE, folded), [])
        self.assertEqual(len(self.workflow(self.GATE, folded.replace("&&", "||"))), 1)

    def test_every_way_to_read_a_signing_secret_counts(self):
        for use in ("${{ secrets.APPSTORE_API_KEY_P8 }}", "${{ secrets.APPLE_TEAM_ID }}", "${{ secrets.ASC_ISSUER_ID }}",
                    "${{ secrets['ASC_KEY_ID'] }}", "${{ toJSON(secrets) }}"):
            with self.subTest(use=use):
                found = self.workflow("        run: echo done", f"        run: echo done\n        env:\n          X: {use}")
                self.assertEqual(len(found), 1, found)
                self.assertIn("step „Upload“", found[0])
        self.assertEqual(self.workflow("        run: echo done", "        run: echo ${{ secrets.CLOUDFLARE_API_TOKEN }}"), [])

    def test_a_signing_secret_for_the_whole_job_fails(self):
        for old, new in (("  SCHEME: KlimaBilanz\n", "  SCHEME: KlimaBilanz\n  TEAM: ${{ secrets.APPLE_TEAM_ID }}\n"),
                         ("    runs-on: macos-26\n", "    runs-on: macos-26\n    env:\n      K: ${{ secrets.APPSTORE_API_KEY_P8 }}\n")):
            with self.subTest(new=new):
                found = self.workflow(old, new)
                self.assertEqual(len(found), 1, found)
                self.assertIn("outside of a step", found[0])

    def test_the_sideload_flavor_never_goes_to_testflight(self):
        for value in ("${{ vars.TESTFLIGHT }}", "'true'", "auto"):
            with self.subTest(value=value):
                found = self.workflow("TESTFLIGHT: 'false'", f"TESTFLIGHT: {value}")
                self.assertEqual(len(found), 1, found)
                self.assertIn("never goes to TestFlight", found[0])
        self.assertEqual(self.workflow("TESTFLIGHT: 'false'", "TESTFLIGHT: false  # off"), [])

    def test_the_unsigned_store_check_gets_no_secrets(self):
        self.write(".github/workflows/store-check.yml", "jobs:\n  check:\n    steps:\n      - run: echo ok  # without secrets\n")
        self.assertEqual(self.workflow(), [])
        self.write(".github/workflows/store-check.yml", "jobs:\n  check:\n    env:\n      K: ${{ secrets.APPLE_TEAM_ID }}\n")
        found = self.workflow()
        self.assertEqual(len(found), 1, found)
        self.assertIn("store-check.yml:4", found[0])
        self.write(".github/workflows/store-check.yml", "jobs: {}\n")
        found = self.workflow("jobs:\n", "jobs:\n  store:\n    uses: ./.github/workflows/store-check.yml\n    secrets: inherit\n")
        self.assertEqual(len(found), 1, found)
        self.assertIn("a called workflow gets no secrets", found[0])

    def test_the_shipped_workflow_has_a_gated_signed_step(self):
        # The gate must be checked against something: the step still exists, and it is the only one that reads the secrets.
        steps, _ = check.workflow_steps(check.read_text(os.path.join(ROOT, ".github", "workflows", "ios.yml")))
        signed = [(name, condition) for _, name, condition, text in steps if check.SIGNING_USE.search(text)]
        self.assertEqual(len(signed), 1, signed)
        self.assertIn("vars.SIGNED_SIDELOAD == 'true'", signed[0][1])
        self.assertEqual(check.workflow_problems(ROOT), [])

    # --- the real repository -------------------------------------------------------------------------------

    # --- the App Store workflow ----------------------------------------------------------------------------

    APPSTORE = """name: App Store
on:
  workflow_dispatch:
    inputs:
      variant:
        type: choice

permissions:
  contents: read

jobs:
  build:
    if: github.repository == 'me/app'
    runs-on: macos-26
    steps:
      - uses: actions/checkout@v5
      - name: Upload
        env:
          ASC_KEY_ID: ${{ secrets.APPSTORE_API_KEY_ID || secrets.ASC_KEY_ID }}
        run: |
          source scripts/appstore_env.sh
          xcodebuild -exportArchive -exportPath build/upload \\
            > build/upload.log 2>&1 || xcrun altool --upload-app > build/altool.log 2>&1
      - name: Symbols
        uses: actions/upload-artifact@v4
        with:
          name: dSYM
          path: build/KlimaBilanz.xcarchive/dSYMs
"""

    def appstore(self, old="", new=""):
        self.assertIn(old, self.APPSTORE)
        self.write(".github/workflows/appstore.yml", self.APPSTORE.replace(old, new, 1) if old else self.APPSTORE)
        return self.problems()

    def test_the_app_store_workflow_keeps_to_itself(self):
        self.assertEqual(self.appstore(), [])
        for old, new, expected in (
                ("  workflow_dispatch:\n", "  push:\n  workflow_dispatch:\n", "starts by hand only"),
                ("on:\n  workflow_dispatch:\n    inputs:\n      variant:\n        type: choice\n", "on: push\n", "starts by hand only"),
                ("  contents: read\n", "  contents: write\n", "permissions must be"),
                ("  contents: read\n", "  contents: read\n  actions: write\n", "permissions must be"),
                ("    runs-on: macos-26\n", "    runs-on: macos-26\n    permissions:\n      contents: write\n", "permissions must be"),
                ("    if: github.repository == 'me/app'\n", "", "a fork has no business here"),
                ("    runs-on: macos-26\n", "    runs-on: macos-26\n    env:\n      T: ${{ secrets.APPLE_TEAM_ID }}\n", "reaches every step"),
                ("          source scripts/appstore_env.sh\n", "", "without scripts/appstore_env.sh"),
                ("          path: build/KlimaBilanz.xcarchive/dSYMs\n", "          path: build/export/*.ipa\n", "something else than the dSYMs"),
                ("          path: build/KlimaBilanz.xcarchive/dSYMs\n", "          path: |\n            build/KlimaBilanz.xcarchive/dSYMs\n            build/*.log\n",
                 "something else than the dSYMs"),
                (" > build/altool.log 2>&1", "", "shows the output of xcodebuild or altool")):
            with self.subTest(new=new or old):
                found = self.appstore(old, new)
                self.assertEqual(len(found), 1, found)
                self.assertIn(expected, found[0])

    def test_the_scripts_never_submit_or_invite(self):
        self.write("scripts/asc_api.py", 'client.request("GET", "/v1/builds")\n')
        self.write("scripts/appstore_signing.py", "x = 1\n")
        self.assertEqual(self.appstore(), [])
        for name, line in (("asc_api.py", 'client.request("POST", "/v1/reviewSubmissions", body)'), ("appstore_signing.py", '{"publicLinkEnabled": True}')):
            with self.subTest(line=line):
                self.write(f"scripts/{name}", f"y = 2\n{line}\n")
                found = self.problems()
                self.assertEqual(len(found), 1, found)
                self.assertTrue(found[0].startswith(f"[appstore] scripts/{name}:2: "), found[0])
                self.write(f"scripts/{name}", "")

    # --- the repository itself -----------------------------------------------------------------------------

    def test_the_repository_passes(self):
        self.assertEqual(check.run_checks(ROOT), [])

    def test_main_exit_codes(self):
        self.assertEqual(check.main([self.repo]), 1)   # the temp tree lacks the real contract views
        self.assertEqual(check.main([ROOT]), 0)


if __name__ == "__main__":
    unittest.main()
