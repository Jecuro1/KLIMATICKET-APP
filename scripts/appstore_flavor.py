#!/usr/bin/env python3
"""The App Store variants and their compile conditions in one place (docs/APP_STORE_PLAN.md §1).

  appstore_flavor.py store                      → APPSTORE NOLIVE NOACCOUNTS
  appstore_flavor.py intern                     → APPSTORE NOACCOUNTS
  appstore_flavor.py store --live true          → APPSTORE NOACCOUNTS   (repository variable APPSTORE_LIVE)
  appstore_flavor.py store --accounts true      → APPSTORE NOLIVE       (repository variable APPSTORE_ACCOUNTS)
  appstore_flavor.py store --build-settings     → every build setting of the variant, one KEY=VALUE per line, for xcodebuild:

    SETTINGS=(); while IFS= read -r LINE; do SETTINGS+=("$LINE"); done < <(python3 scripts/appstore_flavor.py "$VARIANT" --build-settings)
    xcodebuild … "${SETTINGS[@]}"

The sideload build (ios.yml) passes none of this: KB_FLAVOR_CONDITIONS is empty in project.yml, so no `#if` of the store applies.
A name nobody knows is an error everywhere: `NOLIFE` would otherwise build a store app with every live feature in it."""
import argparse
import sys

# In the order they are written. Each one is a Swift compile condition of the app and the widget extension, never of the packages.
CONDITIONS = {
    "APPSTORE": "distributed by Apple: no AltStore/SideStore/direct install, no own updater, no official logos and Wappen",
    "NOLIVE": "without the unofficial ÖBB/VAO live features: no planner, radar, live follow, exit alarm, live prices",
    "NOACCOUNTS": "without sign-in and sync: the app keeps everything on the iPhone",
}
VARIANTS = ("store", "intern")
ARMS_CATALOG = "Wappen.xcassets"
# App/Resources, read by the live features alone: the sounds of the Aussteige-Wecker (scripts/gen_exit_alarm_sounds.py) and the rules that say
# which trains of a connection the ticket covers (docs/OEBB_LIVE.md).
LIVE_RESOURCES = ("exitalarm-*.wav", "coverage_rules.json")


def parse_conditions(text):
    """"APPSTORE NOLIVE" → ("APPSTORE", "NOLIVE"), in the order of CONDITIONS. Raises ValueError for an unknown name."""
    names = text.replace(",", " ").split()
    unknown = [name for name in names if name not in CONDITIONS]
    if unknown:
        raise ValueError(f"unbekannte Bedingung: {', '.join(unknown)} (bekannt: {', '.join(CONDITIONS)})")
    return tuple(name for name in CONDITIONS if name in names)


def store_conditions(text):
    """parse_conditions for a build that goes to Apple: APPSTORE has to be among them."""
    conditions = parse_conditions(text)
    if "APPSTORE" not in conditions:
        raise ValueError("ohne APPSTORE ist es keine App-Store-Variante")
    return conditions


def conditions_for(variant, live=False, accounts=False):
    """The conditions of a variant. `intern` keeps the live features (internal TestFlight only, never submitted)."""
    if variant not in VARIANTS:
        raise ValueError(f"unbekannte Variante: {variant} (bekannt: {', '.join(VARIANTS)})")
    off = set()
    if variant == "intern" or live:
        off.add("NOLIVE")
    if accounts:
        off.add("NOACCOUNTS")
    return tuple(name for name in CONDITIONS if name not in off)


def build_settings(conditions):
    """The xcodebuild settings that belong to the conditions.

    TARGETED_DEVICE_FAMILY: project.yml says "1" for the project, but XcodeGen's target preset puts "1,2" over it, so the built app is
    an iPad app too. On iPad Apple wants all four orientations and its own screenshots; the store variant is for the iPhone.
    EXCLUDED_SOURCE_FILE_NAMES: the Landeswappen are a catalog of their own (App/Resources/Wappen.xcassets), so that a store build can
    leave the pictures out and not only the code that shows them. The same goes for LIVE_RESOURCES without live data. Xcode takes several
    names, separated by a space, each one a pattern as for fnmatch(3)."""
    settings = {
        "KB_FLAVOR_CONDITIONS": " ".join(conditions),
        "KB_NATIVE_APPLE_SIGNIN": "NO" if "NOACCOUNTS" in conditions else "YES",
        "TARGETED_DEVICE_FAMILY": "1",
    }
    left_out = [name for condition, names in (("APPSTORE", (ARMS_CATALOG,)), ("NOLIVE", LIVE_RESOURCES)) if condition in conditions for name in names]
    if left_out:
        settings["EXCLUDED_SOURCE_FILE_NAMES"] = " ".join(left_out)
    return settings


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("variant", choices=VARIANTS)
    # Repository variables arrive as text and are empty when unset: only the exact word switches something on.
    parser.add_argument("--live", default="", help='"true" keeps the live features in the store variant')
    parser.add_argument("--accounts", default="", help='"true" keeps sign-in and sync')
    parser.add_argument("--build-settings", action="store_true", help="print KEY=VALUE lines for xcodebuild")
    args = parser.parse_args(argv)
    conditions = conditions_for(args.variant, live=args.live == "true", accounts=args.accounts == "true")
    if args.build_settings:
        for key, value in build_settings(conditions).items():
            print(f"{key}={value}")
    else:
        print(" ".join(conditions))
    return 0


if __name__ == "__main__":
    sys.exit(main())
