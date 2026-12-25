"""Tests of scripts/store_screenshots.sh with stand-ins for the Mac tools: python3 scripts/test_store_screenshots.py

The real run needs a Mac from GitHub, which can take an hour to get. What can go wrong without one is caught here."""
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appstore_flavor  # noqa: E402
import check_integration  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "scripts", "store_screenshots.sh")
DEVICES = {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
    {"name": "iPhone 17 Pro", "udid": "PRO"}, {"name": "iPhone 17 Pro Max", "udid": "MAX"}]}}
XCRUN = """#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
case "$*" in
  "simctl list devices available -j") printf '%s' "$STUB_DEVICES" ;;
  "simctl shutdown "*|"simctl terminate "*|"simctl privacy "*) exit 149 ;;   # not running, or not needed: no reason to stop
  *" screenshot "*)   # the first $STUB_EMPTY pictures show the launch screen
    count=$(grep -c " screenshot " "$STUB_LOG")
    if [ "$count" -le "${STUB_EMPTY:-0}" ]; then head -c 75000 /dev/zero > "${@: -1}"; else head -c 400000 /dev/zero > "${@: -1}"; fi ;;
esac
"""
SIPS = """#!/usr/bin/env bash
file="${@: -1}"
if [ "$1" != "-g" ]; then echo jpg > "$file"; exit; fi
case "$file" in */iphone-6.3/*) size="1206 $STUB_HEIGHT" ;; *) size="1320 2868" ;; esac
printf '%s\\n  pixelWidth: %s\\n  pixelHeight: %s\\n' "$file" $size
"""


def scenes():
    """[(scene of the app, name of the picture)] in the order of the page."""
    with open(SCRIPT, encoding="utf-8") as f:
        listed = re.search(r'^SCENES="\$\{SCENES:-([^}]*)\}"$', f.read(), re.M).group(1)
    return [tuple(entry.split("=")) for entry in listed.split()]


class StoreScreenshotsTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder, self.log = folder.name, os.path.join(folder.name, "log")
        for name, text in (("xcrun", XCRUN), ("sips", SIPS)):
            path = os.path.join(self.folder, name)
            with open(path, "w", encoding="utf-8") as f:
                f.write(text)
            os.chmod(path, 0o755)

    def run_script(self, height="2622", empty=0):
        env = dict(os.environ, PATH=self.folder + os.pathsep + os.environ["PATH"], STUB_LOG=self.log, STUB_HEIGHT=height, STUB_EMPTY=str(empty),
                   STUB_DEVICES=json.dumps(DEVICES), WARM_UP="0", SHOT_DELAY="0", MAP_TILE_DELAY="0", EMPTY_DELAY="0")
        return subprocess.run(["bash", SCRIPT, os.path.join(self.folder, "Probe.app"), os.path.join(self.folder, "out")],
                              env=env, capture_output=True, text=True)

    def test_both_sizes_in_the_order_of_the_page(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        wanted = [f"{number:02d}-{name}.jpg" for number, (_, name) in enumerate(scenes(), 1)]
        for size in ("iphone-6.3", "iphone-6.9"):
            self.assertEqual(sorted(os.listdir(os.path.join(self.folder, "out", size))), wanted)
        with open(self.log, encoding="utf-8") as f:
            launched = re.findall(r"^simctl launch (\w+) \S+ -KBScreenshot (\w+) -KBDemo YES$", f.read(), re.M)
        shots = ["dashboard"] + [scene for scene, _ in scenes()]   # the first launch only warms up
        self.assertEqual(launched, [("PRO", scene) for scene in shots] + [("MAX", scene) for scene in shots])

    def test_the_status_bar_gets_values_that_simctl_knows(self):
        """`simctl status_bar` ends the run at a word it does not know, half an hour after the start."""
        known = {"time": r"9:41", "dataNetwork": r"wifi|lte|5g", "wifiMode": r"searching|failed|active", "wifiBars": r"[0-3]",
                 "cellularMode": r"notSupported|searching|failed|active", "cellularBars": r"[0-4]",
                 "batteryState": r"charging|charged|discharging", "batteryLevel": r"\d\d?|100"}
        self.run_script()
        with open(self.log, encoding="utf-8") as f:
            options = re.search(r"^simctl status_bar PRO override (.*)$", f.read(), re.M).group(1).split()
        self.assertEqual(sorted(options[::2]), sorted("--" + name for name in known))
        for name, value in zip(options[::2], options[1::2]):
            self.assertRegex(value, rf"^(?:{known[name[2:]]})$", name)

    def test_a_wrong_size_stops(self):
        result = self.run_script(height="2556")
        self.assertEqual(result.returncode, 1)
        self.assertIn("01-uebersicht.jpg hat 1206x2556, App Store Connect will 1206x2622", result.stdout)

    def test_the_launch_screen_is_no_picture(self):
        """A slow Mac: the app has drawn nothing yet when the picture is taken."""
        result = self.run_script(empty=2)
        self.assertEqual(result.returncode, 0, result.stderr)
        with open(self.log, encoding="utf-8") as f:
            shots = re.findall(r"^simctl io PRO screenshot ", f.read(), re.M)
        self.assertEqual(len(shots), len(scenes()) + 3, "twice nothing, then the first picture twice")
        os.remove(self.log)
        result = self.run_script(empty=99)
        self.assertEqual(result.returncode, 1)
        self.assertIn("iphone-6.3/01-uebersicht.jpg: die App zeigt die Ansicht „dashboard“ nicht an", result.stdout)

    def test_the_scenes_exist_and_may_be_shown(self):
        """The app shows the Übersicht for a scene that it does not know, so a renamed one would go unnoticed."""
        source = ""
        for path in check_integration.swift_files("App/Sources"):
            if path.endswith(("ScreenshotHost.swift", "RootView.swift")):
                source += check_integration.variant_source(check_integration.read_text(path), appstore_flavor.conditions_for("store") + ("DEBUG",))
        self.assertTrue(1 <= len(scenes()) <= 10, "App Store Connect takes one to ten pictures per size")
        for scene, _ in scenes():
            with self.subTest(scene=scene):
                self.assertTrue(scene == "dashboard" or re.search(rf'case (?:"\w+", )*"{scene}"', source))
                # The ticket card looks like a ticket, the welcome page and updates are no app „in use“, logos belong to others.
                self.assertIsNone(re.match(r"(?i)onboarding|ticket|update|logo|wappen|radar|map|planner|departures|follow", scene))


if __name__ == "__main__":
    unittest.main()
