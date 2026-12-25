#!/usr/bin/env python3
"""Says what went wrong in an xcodebuild log of the App Store workflow (docs/APP_STORE_PLAN.md, T7): the lines that matter, and for the
usual causes what to do about them, in German.

  appstore_hints.py LOG [LOG …] [--redact FILE]

The logs stay on the runner, because they name the account holder and the Team ID and this repository is public. What this prints is
scrubbed: the values of --redact (a JSON list, scripts/appstore_signing.py writes it), of APPLE_TEAM_ID, ASC_KEY_ID and ASC_ISSUER_ID, whatever
stands where Xcode writes a signing identity or a team, and e-mail addresses. For an export it also looks into the folder with Xcode's own
distribution logs, which the log names."""
import argparse
import glob
import json
import os
import re
import sys

# What a pasted name can look like in Xcode's output, even if --redact does not know it.
PERSONAL = (
    (re.compile(r"((?:Apple|iPhone|iOS|Mac|3rd Party Mac)[\w ]{0,30}(?:Distribution|Development|Developer)(?: Application)?: ?)[^\"'\n]+?\(\w{10}\)"), r"\1<…>"),
    (re.compile(r"([Tt]eam(?: ID| named)?:? ?)[\"“„][^\"“”„\n]+[\"“”]"), r"\1<…>"),
    (re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+"), "<…>"),
)

# (what the log says, title, what it means and what to do). The first match of each is shown once.
HINTS = (
    (r"No suitable application records? (?:was|were) found", "App-Eintrag fehlt",
     "App Store Connect kennt keine App mit dieser Bundle-ID: App Store Connect › Apps › + › Neue App."),
    (r"REQUIRED_AGREEMENTS|PLA Update available|agreements?\b.{0,60}\b(?:missing|expired|accept|updated)", "Vereinbarung",
     "In deinem Entwicklerkonto wartet eine Vereinbarung: developer.apple.com/account öffnen und oben zustimmen, danach App Store Connect › "
     "Business (Verträge) ansehen."),
    (r"Cloud signing permission error|not been given access to cloud", "API-Schlüssel",
     "Der API-Schlüssel darf nicht signieren, er braucht die Rolle Admin."),
    (r"Authentication credentials are missing or invalid|NOT_AUTHORIZED|verify client's JWT|Unable to authenticate", "API-Schlüssel",
     "Apple nimmt den API-Schlüssel nicht an: Schlüssel-ID, Issuer-ID und Schlüssel passen nicht zusammen, oder er wurde widerrufen."),
    (r"doesn't (?:support|include) the (?:App Groups|com\.apple\.security\.application-groups|group\.)", "App-Gruppe",
     "Die App-Gruppe ist nicht beiden App-IDs zugewiesen: developer.apple.com/account › Identifiers › App-ID öffnen › App Groups › Configure."),
    (r"errSecInternalComponent|User interaction is not allowed|unable to build chain", "Signatur",
     "codesign kommt nicht an den Schlüssel im Schlüsselbund des Laufs (scripts/appstore_signing.py)."),
    (r"No (?:signing certificate|certificate for team|profiles? for|profile matching)|requires a provisioning profile|"
     r"No Accounts? (?:for Team|with)|provisioning profile .{0,200}(?:doesn't|does not|is not)", "Signatur",
     "Zertifikat und Profile des Laufs passen nicht zum Projekt (scripts/appstore_signing.py, KB_APP_PROFILE und KB_WIDGET_PROFILE)."),
    (r"90626|Invalid Siri Support", "Kurzbefehle",
     "In Titeln und Beschreibungen von Kurzbefehlen lehnt Apple seine Produktnamen ab (iPhone, Siri, Apple, Mac): den Text ändern."),
    (r"9105[36]|9106[14]|missing API declaration|Invalid privacy manifest", "Datenschutz-Manifest",
     "PrivacyInfo.xcprivacy passt nicht zu dem, was die App benutzt (scripts/privacy_manifest.py)."),
    (r"90683|Missing purpose string", "Info.plist", "Für eine geschützte Funktion fehlt der Erklärungstext in project.yml."),
    (r"90062|90186|90478|[Ii]nvalid [Pp]re-[Rr]elease [Tt]rain|previously approved version", "Version",
     "Diese Version ist im App Store schon abgeschlossen: beim Start eine höhere Version eintragen."),
    (r"4238|90189|90061|Redundant Binary Upload|already been used|must (?:be|contain a) higher", "Build-Nummer",
     "Diese Build-Nummer kennt Apple schon: den ganzen Lauf neu starten, nicht nur den fehlgeschlagenen Teil."),
    (r"90725|SDK version issue", "Xcode", "Apple verlangt ein neueres SDK: ein Runner-Image mit neuerem Xcode wählen."),
    (r"90474|iPad Multitasking support", "iPad", "Die App ist als iPad-App gebaut (TARGETED_DEVICE_FAMILY=1 fehlt)."),
)

WORTH_READING = re.compile(r"\berror\b[: ]|ITMS-\d+|Error Domain|\*\* \w+ FAILED|errSec|failed with a nonzero|NSLocalizedRecoverySuggestion|"
                           r"provisioning profile|validation failed", re.I)
NOISE = re.compile(r"^\s*(?:builtin-|/|cd |export |-|SwiftCompile|SwiftDriver|CompileSwift|Ld |CodeSign |setenv |note: )|^\s*$")


def secrets(path=None, env=os.environ):
    """Every value that must not be printed, the longest first."""
    values = [env.get(name, "").strip() for name in ("APPLE_TEAM_ID", "ASC_KEY_ID", "ASC_ISSUER_ID", "KB_TEAM")]
    if path and os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            values += json.load(f)
    return sorted({value for value in values if len(value) >= 4}, key=len, reverse=True)


def scrub(text, values):
    for value in values:
        text = re.sub(re.escape(value), "<…>", text, flags=re.I)
    for pattern, replacement in PERSONAL:
        text = pattern.sub(replacement, text)
    return text


def distribution_logs(text):
    """The files in the folders Xcode names in an export log („Created bundle at path "…xcdistributionlogs"“)."""
    found = []
    for folder in dict.fromkeys(re.findall(r'"?(/[^"\n]+?\.xcdistributionlogs)', text)):
        found += sorted(glob.glob(os.path.join(glob.escape(folder), "**", "*.log"), recursive=True))
    return found


def interesting(text, values, limit=40):
    """The scrubbed lines worth reading, each once, in their order."""
    lines = []
    for line in text.splitlines():
        if WORTH_READING.search(line) and not NOISE.search(line):
            line = scrub(" ".join(line.split()), values)[:700]
            if line not in lines:
                lines.append(line)
    return lines[:limit]


def hints(text):
    """[(title, advice)] for the causes this log names."""
    return [(title, advice) for pattern, title, advice in HINTS if re.search(pattern, text)]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("logs", nargs="+")
    parser.add_argument("--redact", help="JSON list of values that must not be printed")
    args = parser.parse_args(argv)
    values, everything = secrets(args.redact), []
    queue = list(args.logs)
    while queue:
        path = queue.pop(0)
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            print(f"--- {os.path.basename(path)}: nicht lesbar")
            continue
        if path in args.logs:
            queue += distribution_logs(text)
        lines = interesting(text, values)
        everything.append("\n".join(lines))
        if path in args.logs and not lines:
            lines = [scrub(line, values)[:700] for line in text.splitlines()[-25:]]
        if lines:
            print(f"--- {scrub(os.path.basename(path), values)}")
            print("\n".join(lines))
    for title, advice in hints("\n".join(everything)):
        print(f"::error title={title}::{advice}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
