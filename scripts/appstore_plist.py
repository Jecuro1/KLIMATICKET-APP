#!/usr/bin/env python3
"""Fits the Info.plist that XcodeGen wrote to an App Store variant (docs/APP_STORE_PLAN.md, T1).

  appstore_plist.py App/Supporting/Info.plist --conditions "APPSTORE NOLIVE NOACCOUNTS" [--entitlements App/Supporting/KlimaBilanz.entitlements]

Run it after `xcodegen generate` (which writes the sideload version again each time) and before xcodebuild. Compile conditions switch
code off; this switches off what Info.plist and the entitlements still promise for that code:

  APPSTORE    no LSApplicationQueriesSchemes (it only asked for AltStore, SideStore and the install links)
  NOLIVE      no background refresh (`fetch` and its BGTask id: only „Live verfolgen“ used them – the app must then not register the id
              either, iOS ends an app that registers one that is not listed), no AlarmKit text (Aussteige-Wecker), and location texts that
              name what is left. `location` stays: „Fahrt aufzeichnen“ runs in the background with it
  NOACCOUNTS  no „Sign in with Apple“ in the entitlements

scripts/check_appstore_build.py checks the result in the built app."""
import argparse
import os
import plistlib
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appstore_flavor  # noqa: E402

# NOLIVE: the texts of project.yml explain departures, the radar and the Aussteige-Wecker, which this variant does not have.
NOLIVE_TEXTS = {
    "NSLocationWhenInUseUsageDescription":
        "KlimaBilanz schlägt dir die nächstgelegene Haltestelle vor und zeichnet auf Wunsch eine Fahrt genau auf – nur solange die "
        "Aufzeichnung läuft. Dein Standort wird nur auf dem iPhone ausgewertet, nicht gespeichert und nicht gesendet.",
    "NSLocationAlwaysAndWhenInUseUsageDescription":
        "Hintergrund-Erkennung, nur wenn du sie einschaltest: Sie bemerkt grob, wann du dich an Bahnhöfen aufhältst und weit wegbewegst, "
        "und schlägt dir Fahrten vor, die du bestätigst. Die groben Standortpunkte bleiben höchstens 36 Stunden auf deinem iPhone und "
        "verlassen es nie.",
}
SIGN_IN_WITH_APPLE = "com.apple.developer.applesignin"


def adapt_info(info, conditions):
    """Changes the Info.plist dictionary for the conditions. Returns what it did, one line each (empty: nothing left to do)."""
    done = []

    def drop(key, why):
        if info.pop(key, None) is not None:
            done.append(f"{key} entfernt ({why})")

    if "APPSTORE" in conditions:
        drop("LSApplicationQueriesSchemes", "nur für AltStore, SideStore und Installationslinks")
    if "NOLIVE" in conditions:
        modes = info.get("UIBackgroundModes", [])
        if "fetch" in modes:
            info["UIBackgroundModes"] = [mode for mode in modes if mode != "fetch"]
            done.append("UIBackgroundModes: fetch entfernt (nur für „Live verfolgen“)")
        drop("BGTaskSchedulerPermittedIdentifiers", "nur für „Live verfolgen“")
        drop("NSAlarmKitUsageDescription", "nur für den Aussteige-Wecker")
        for key, text in NOLIVE_TEXTS.items():
            # A text for a permission the app does not ask for would be a promise of its own: replace, never add.
            if key in info and info[key] != text:
                info[key] = text
                done.append(f"{key} für die Variante ohne Live-Daten formuliert")
    return done


def adapt_entitlements(entitlements, conditions):
    """The same for the entitlements the app is signed with."""
    if "NOACCOUNTS" in conditions and entitlements.pop(SIGN_IN_WITH_APPLE, None) is not None:
        return [f"{SIGN_IN_WITH_APPLE} entfernt (keine Konten)"]
    return []


def rewrite(path, change, conditions):
    with open(path, "rb") as f:
        content = plistlib.load(f)
    if not isinstance(content, dict):
        raise ValueError(f"{path} ist kein Dictionary")
    done = change(content, conditions)
    if done:
        with open(path, "wb") as f:
            plistlib.dump(content, f, sort_keys=False)
    return done


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("info", help="the app's generated Info.plist")
    parser.add_argument("--conditions", required=True, help='e.g. "APPSTORE NOLIVE NOACCOUNTS" (scripts/appstore_flavor.py)')
    parser.add_argument("--entitlements", help="the app's generated .entitlements")
    args = parser.parse_args(argv)
    try:
        conditions = appstore_flavor.store_conditions(args.conditions)
        done = rewrite(args.info, adapt_info, conditions)
        if args.entitlements:
            done += rewrite(args.entitlements, adapt_entitlements, conditions)
    except (ValueError, OSError, plistlib.InvalidFileException) as error:
        print(f"::error title=App-Store-Variante::{error}", file=sys.stderr)
        return 1
    print(f"App-Store-Variante {' '.join(conditions)}:")
    for line in done or ["nichts zu ändern"]:
        print(f"  · {line}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
