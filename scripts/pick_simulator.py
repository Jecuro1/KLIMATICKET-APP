#!/usr/bin/env python3
"""Prints the UDID of the best available iPhone simulator (prefers newest iOS + Pro model).

KB_SIM_NAME="iPhone 17 Pro Max" picks that model instead, on the newest iOS that has it: the App Store wants pictures of exact sizes
(scripts/store_screenshots.sh)."""
import json, os, re, subprocess, sys


def pick(devices, wanted=""):
    """(name, runtime, UDID) of the simulator to use, or None. `devices` is what simctl lists: {runtime: [{name, udid}]}."""
    candidates = []
    for runtime, listed in devices.items():
        m = re.search(r"iOS-(\d+)-(\d+)", runtime)
        if not m:
            continue
        ios = (int(m.group(1)), int(m.group(2)))
        for d in listed:
            name = d["name"]
            if not name.startswith("iPhone") or (wanted and name != wanted):
                continue
            num = re.search(r"iPhone (\d+)", name)
            score = (ios, int(num.group(1)) if num else 0, "Pro" in name and "Max" not in name, name)
            candidates.append((score, d["udid"], name, runtime))
    if not candidates:
        return None
    _, udid, name, runtime = max(candidates)
    return name, runtime, udid


def main():
    wanted = os.environ.get("KB_SIM_NAME", "").strip()
    data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
    best = pick(data["devices"], wanted)
    if best is None:
        sys.exit(f"No simulator „{wanted}“ available" if wanted else "No iPhone simulator available")
    print(f"Using {best[0]} ({best[1]})", file=sys.stderr)
    print(best[2])


if __name__ == "__main__":
    main()
