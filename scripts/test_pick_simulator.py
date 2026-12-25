"""Unit tests for scripts/pick_simulator.py (CI: python3 -m unittest discover -s scripts -p 'test_*.py')."""
import os
import sys
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pick_simulator  # noqa: E402

DEVICES = {
    "com.apple.CoreSimulator.SimRuntime.iOS-26-4": [{"name": "iPhone 17 Pro", "udid": "OLD-PRO"}, {"name": "iPhone 17 Pro Max", "udid": "OLD-MAX"}],
    "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [{"name": "iPhone 17", "udid": "17"}, {"name": "iPhone 17 Pro", "udid": "PRO"},
                                                    {"name": "iPhone 17 Pro Max", "udid": "MAX"}, {"name": "iPad Pro 13-inch (M5)", "udid": "PAD"}],
    "com.apple.CoreSimulator.SimRuntime.watchOS-26-5": [{"name": "Apple Watch Series 11 (46mm)", "udid": "WATCH"}],
}


class PickTests(unittest.TestCase):
    def test_the_newest_pro_is_the_default(self):
        self.assertEqual(pick_simulator.pick(DEVICES)[2], "PRO")

    def test_a_model_by_its_exact_name(self):
        self.assertEqual(pick_simulator.pick(DEVICES, "iPhone 17 Pro Max")[2], "MAX")
        self.assertEqual(pick_simulator.pick(DEVICES, "iPhone 17")[2], "17")
        self.assertIsNone(pick_simulator.pick(DEVICES, "iPhone 12"))

    def test_nothing_there(self):
        self.assertIsNone(pick_simulator.pick({}))


if __name__ == "__main__":
    unittest.main()
