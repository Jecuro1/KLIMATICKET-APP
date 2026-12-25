"""Unit tests for scripts/appstore_flavor.py and the `--define` option of the type-check harness (CI: python3 -m unittest discover -s
scripts -p 'test_*.py')."""
import contextlib
import fnmatch
import importlib.util
import io
import os
import re
import sys
import tempfile
import types
import unittest

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import appstore_flavor as flavor  # noqa: E402
import check_integration  # noqa: E402


def output_of(*argv):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        flavor.main(list(argv))
    return out.getvalue().splitlines()


class FlavorTests(unittest.TestCase):
    def test_the_two_variants(self):
        self.assertEqual(output_of("store"), ["APPSTORE NOLIVE NOACCOUNTS"])
        self.assertEqual(output_of("intern"), ["APPSTORE NOACCOUNTS"])

    def test_repository_variables_switch_features_back_on(self):
        self.assertEqual(output_of("store", "--live", "true"), ["APPSTORE NOACCOUNTS"])
        self.assertEqual(output_of("store", "--accounts", "true"), ["APPSTORE NOLIVE"])
        self.assertEqual(output_of("store", "--live", "true", "--accounts", "true"), ["APPSTORE"])
        self.assertEqual(output_of("intern", "--accounts", "true"), ["APPSTORE"])

    def test_only_the_exact_word_counts(self):
        # An unset repository variable arrives as "": the store variant stays without live data and accounts.
        for value in ("", "false", "1", "yes", "True", " true"):
            with self.subTest(value=value):
                self.assertEqual(output_of("store", "--live", value, "--accounts", value), ["APPSTORE NOLIVE NOACCOUNTS"])

    def test_every_variant_is_an_app_store_variant(self):
        for variant in flavor.VARIANTS:
            for live in (False, True):
                for accounts in (False, True):
                    self.assertIn("APPSTORE", flavor.conditions_for(variant, live, accounts))
        with self.assertRaises(ValueError):
            flavor.conditions_for("sideload")

    def test_conditions_are_read_in_any_form(self):
        self.assertEqual(flavor.parse_conditions(" NOLIVE,APPSTORE  NOLIVE "), ("APPSTORE", "NOLIVE"))
        self.assertEqual(flavor.parse_conditions(""), ())

    def test_a_typo_is_an_error(self):
        for text in ("APPSTORE NOLIFE", "appstore", "APPSTORE;NOLIVE"):
            with self.subTest(text=text), self.assertRaisesRegex(ValueError, "unbekannte Bedingung"):
                flavor.parse_conditions(text)
        with self.assertRaisesRegex(ValueError, "ohne APPSTORE"):
            flavor.store_conditions("NOLIVE")

    def test_build_settings_are_one_per_line(self):
        self.assertEqual(output_of("store", "--build-settings"),
                         ["KB_FLAVOR_CONDITIONS=APPSTORE NOLIVE NOACCOUNTS", "KB_NATIVE_APPLE_SIGNIN=NO", "TARGETED_DEVICE_FAMILY=1",
                          "EXCLUDED_SOURCE_FILE_NAMES=Wappen.xcassets exitalarm-*.wav coverage_rules.json"])
        self.assertIn("KB_NATIVE_APPLE_SIGNIN=YES", output_of("store", "--accounts", "true", "--build-settings"))
        self.assertIn("EXCLUDED_SOURCE_FILE_NAMES=Wappen.xcassets", output_of("intern", "--build-settings"), "intern has the live features")
        self.assertNotIn("EXCLUDED_SOURCE_FILE_NAMES", flavor.build_settings(()), "the sideload build has everything")

    def test_the_wappen_are_a_catalog_of_their_own(self):
        """A store build leaves that catalog out by name: nothing else may be in it, and no Wappen anywhere else."""
        resources = os.path.join(ROOT, "App", "Resources")
        catalog = os.path.join(resources, flavor.ARMS_CATALOG)
        self.assertEqual(sorted(os.listdir(catalog)), ["Contents.json", "Wappen"])
        self.assertTrue(os.path.exists(os.path.join(catalog, "Wappen", "AT-8-chip.imageset", "Contents.json")))
        for base, folders, _ in os.walk(resources):
            if not base.startswith(catalog):
                self.assertFalse([name for name in folders if re.match(r"(Wappen|AT-\d)\b(?!\.xcassets)", name)], base)

    def test_only_the_live_features_read_what_is_left_out_without_them(self):
        """A build without live data that asked for one of these files would find nothing."""
        names = [name for _, _, files in os.walk(os.path.join(ROOT, "App", "Resources")) for name in files]
        self.assertEqual(sorted(name for pattern in flavor.LIVE_RESOURCES for name in fnmatch.filter(names, pattern)),
                         ["coverage_rules.json", "exitalarm-glocke.wav", "exitalarm-sanft.wav", "exitalarm-signal.wav"])
        sources = [check_integration.read_text(path) for path in check_integration.swift_files("App/Sources", "Shared", "Widgets/Sources")]
        for name in ("coverage_rules", "exitalarm-"):
            with self.subTest(name=name):
                asked = re.compile(rf'"{name}')
                self.assertTrue(any(asked.search(check_integration.variant_source(source, ())) for source in sources), "renamed?")
                self.assertFalse(any(asked.search(check_integration.variant_source(source, ("NOLIVE",))) for source in sources))

    def test_project_yml_knows_every_setting(self):
        with open(os.path.join(ROOT, "project.yml"), encoding="utf-8") as f:
            yml = f.read()
        for key in flavor.build_settings(("APPSTORE",)):
            if key != "EXCLUDED_SOURCE_FILE_NAMES":   # Xcode's own, unset in the sideload build
                self.assertRegex(yml, rf"(?m)^\s+{key}:")
        self.assertNotIn("EXCLUDED_SOURCE_FILE_NAMES", yml)
        for name in ("KB_APP_PROFILE", "KB_WIDGET_PROFILE"):
            self.assertRegex(yml, rf'(?m)^    {name}: ""$')
            self.assertIn(f'PROVISIONING_PROFILE_SPECIFIER: "$({name})"', yml)


class TypecheckDefineTests(unittest.TestCase):
    """tools/typecheck/run.py --define (needs no Swift: the compiler call is captured)."""

    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location("typecheck_run", os.path.join(ROOT, "tools", "typecheck", "run.py"))
        cls.harness = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.harness)

    def target_command(self, define, name="app"):
        """The swiftc call of one target for a tiny source tree."""
        calls = []
        with tempfile.TemporaryDirectory() as root:
            for folder in ("App/Sources", "Widgets/Sources", "Shared"):
                os.makedirs(os.path.join(root, folder))
                with open(os.path.join(root, folder, "A.swift"), "w") as f:
                    f.write("let a = 1\n")
            original, self.harness.run = self.harness.run, lambda command, cwd=None: (calls.append(command), (0, ""))[1]
            try:
                args = types.SimpleNamespace(fast=True, jobs=1, warnings=False, define=define)
                self.harness.typecheck_target(name, root, os.path.join(root, "work"), [], [], args)
            finally:
                self.harness.run = original
        return calls[0]

    def test_conditions_reach_both_targets(self):
        for name in ("app", "widgets"):
            command = self.target_command(["APPSTORE", "NOLIVE"], name)
            self.assertEqual([command[i + 1] for i, word in enumerate(command) if word == "-D"], ["APPSTORE", "NOLIVE"])
        self.assertNotIn("-D", self.target_command([]))

    def test_the_output_of_the_flavor_script_works_as_one_value(self):
        self.assertEqual(self.harness.define_flags(["APPSTORE NOLIVE NOACCOUNTS", "APPSTORE"]),
                         ["-D", "APPSTORE", "-D", "NOLIVE", "-D", "NOACCOUNTS"])

    def test_the_packages_are_compiled_without_conditions(self):
        # As in Xcode. build_packages builds its call from common_flags alone.
        self.assertNotIn("-D", self.harness.common_flags(False))
        with open(os.path.join(ROOT, "tools", "typecheck", "run.py"), encoding="utf-8") as f:
            source = f.read()
        body = re.search(r"\ndef build_packages\(.*?\n(?=def )", source, re.S).group(0)
        self.assertNotIn("define", body)

    def test_a_value_is_not_a_condition(self):
        for text in ("A=1", "-O", "1A"):
            with self.subTest(text=text), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                self.harness.define_flags([text])


if __name__ == "__main__":
    unittest.main()
