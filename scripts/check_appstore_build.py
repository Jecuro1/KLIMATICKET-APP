#!/usr/bin/env python3
"""Looks at a finished App Store variant (KlimaBilanz.app) and says what does not belong in it (docs/APP_STORE_PLAN.md, T1).

  check_appstore_build.py --app …/KlimaBilanz.app --conditions "APPSTORE NOLIVE NOACCOUNTS"
      [--version 1.6.0 --build 734]            the numbers the build must carry
      [--signed --app-group group.…]           macOS: what the app and the widget extension are signed with
      [--build-log build/archive.log]          the xcodebuild output: did the conditions reach the compiler
      [--allow-pending]                        leftovers of a compile-out that is still being built are warnings (PENDING below), and so is
                                               a missing web page or support address

What it checks, in the app and in every extension inside it:
  · PrivacyInfo.xcprivacy at the root of the bundle, valid, and naming exactly the required-reason APIs the binary uses
    (scripts/privacy_manifest.py)
  · Info.plist: what the conditions rule out (scripts/appstore_plist.py), iPhone only, one version for app and extension
  · AppConfig.json: no address of a service the variant does not have; the address of the legal pages and of the support is there
  · App Intents (Shortcuts, widgets): no text names a product of Apple – App Store Connect refuses the build for it (ITMS-90626)
  · Assets.car: no Landeswappen (App/Resources/Wappen.xcassets, left out by scripts/appstore_flavor.py --build-settings), and without live
    data none of the files only the live features read (LIVE_RESOURCES there)
  · leftover texts: a phrase per feature that the conditions compile out, searched in the data of the binaries and in the text files of
    the bundle (App Intents titles and phrases). The code would be switched off, but still in the app: App Review Guideline 2.5.19
The upload workflow runs it without --allow-pending. Nothing here prints entitlement values: they carry the Team ID, and the logs are public."""
import argparse
import fnmatch
import json
import os
import plistlib
import re
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appstore_flavor  # noqa: E402
import build_site  # noqa: E402
import privacy_manifest  # noqa: E402

APP_BUNDLE_ID = "com.knitelarlberg.klimabilanz"
MANIFEST = privacy_manifest.MANIFEST

# {condition: [(phrase, what it stands for)]}. A phrase counts only if a search can see it: Swift keeps a literal of up to 15 bytes inside
# the machine code (`itms-beta://`, `ALTAppGroups` are in no data section), so each phrase is part of a longer literal or
# names a type (type names are always data) – scripts/test_check_appstore_build.py checks that against the source, and all of them were
# found in the sideload build of 1.5.0.
# Phrases for NOLIVE and NOACCOUNTS come from App/, Shared/ and Widgets/: the packages know no conditions, their texts stay linked.
FORBIDDEN = {
    "APPSTORE": [
        ("altstore://", "AltStore-Links"),
        ("sidestore://", "SideStore-Links"),
        ("itms-services", "Direkt installieren"),
        ("AltStore", "Texte über AltStore"),
        ("SideStore", "Texte über SideStore"),
        ("altstore-source.json", "AltStore-Quelle"),
        (".ipa-Datei", "Manuell aktualisieren"),
        ("Nach Updates suchen", "Einstellungen › Updates"),
        ("UpdateService", "eigene Update-Prüfung"),
        ("KLIMATICKET-APP/blob/main/docs/", "Links zu den Anleitungen auf GitHub"),
        ("Cloud-Sync einrichten", "Einrichtung des eigenen Backends"),
        ("GitHub-Secrets", "Einrichtung des eigenen Backends"),
        ("com.apple.developer.team-identifier", "Lesen des Sideload-Profils (AppGroup.swift)"),
        ("Logos sind Marken ihrer jeweiligen Inhaber", "offizielle Logos"),
        ("SetOfficialLogosToggle", "Schalter „Offizielle Logos & Wappen“"),
        # A Release build of a variant has no CI modes: neither the scenes nor the performance runs (LaunchMode).
        ("ScreenshotRouter", "Szenen für CI-Bildschirmfotos"),
        ("PerfFrameMonitor", "Leistungsmessung der CI"),
    ],
    "NOLIVE": [
        ("nicht offiziell für andere Apps freigegeben", "Zustimmung zu Live-Daten"),
        ("Live-Daten aktivieren?", "Zustimmung zu Live-Daten"),
        ("Fahrplan, Echtzeit & Ticketpreise live abfragen", "Einstellungen › Live-Daten"),
        ("Züge brauchen Live-Daten", "Zug-Radar"),
        ("Nächste Abfahrten", "Abfahrten"),
        ("Weiteren Wecker stellen", "Aussteige-Wecker"),
        ("PlanConnectionIntent", "Kurzbefehl „Nächste Verbindung“"),
        ("Die nächsten Verbindungen einer Lieblingsfahrt mit Gleis und Verspätung", "Widget „Nächste Verbindung“"),
        ("Öffnet KlimaBilanz beim Zug-Radar", "Kontrollzentrum „Zug-Radar“"),
        # iOS ends an app that registers a task id missing in Info.plist, and NOLIVE takes it out there.
        ("com.knitelarlberg.klimabilanz.follow-refresh", "Hintergrundlauf von „Live verfolgen“"),
        # The screens and services themselves: the name of a type is in the app as long as anything of the type is.
        ("LiveDataService", "Abfragen bei ÖBB und VAO"),
        ("PlannerRootView", "Tab „Fahrplan“"),
        ("StopDeparturesSection", "Abfahrten einer Haltestelle"),
        ("RadarView", "Zug-Radar"),
        ("FollowActivityAttributes", "Live verfolgen"),
        ("ConnectionGuardService", "Anschluss-Wächter"),
        ("ExitAlarmService", "Aussteige-Wecker"),
        ("CommuteNextIntent", "Kurzbefehl „Nächste Pendelfahrt“"),
        ("NextConnectionWidget", "Widget „Nächste Verbindung“"),
        ("DeparturesWidget", "Widget „Abfahrten“"),
        ("DisruptionsWidget", "Widget „Störungen“"),
        ("LiveFollowControl", "Kontrollzentrum „Live verfolgen“"),
    ],
    "NOACCOUNTS": [
        ("Mit Google anmelden", "Anmeldung"),
        ("Mit Microsoft anmelden", "Anmeldung"),
        ("Mit Apple anmelden", "Anmeldung"),
        ("Mit der Anmeldung akzeptierst du", "Anmeldung"),
        ("Mit Konto verbinden", "Einstellungen › Konto"),
        ("Konto endgültig löschen?", "Einstellungen › Konto"),
        ("KlimaBilanz-Konto", "Texte über das Konto"),
        ("Cloud-Synchronisierung", "Texte über den Abgleich"),
        ("AuthService", "Anmeldung"),
        ("SyncService", "Abgleich mit dem Server"),
    ],
}

# Conditions whose compile-outs are still being built, and the track of docs/APP_STORE_PLAN.md that finishes them. The track deletes its
# line in the commit that takes the last phrase out; from then on a leftover fails every check. Empty = the variant is complete.
PENDING = {}

# NOLIVE: the package KlimaCore knows no conditions, so its client for these services stays linked (docs/APP_STORE_PLAN.md §5). Nothing in
# App/ or Widgets/ creates it there. Not an error: the log says whether the addresses are still in the program.
LIVE_HOSTS = ("fahrplan.oebb.at", "shop.oebbtickets.at", "anachb.vor.at")

# NOLIVE: words that would promise a live feature in a permission text.
LIVE_WORDS = re.compile(r"ÖBB|Wecker|Radar|Abfahrt|Live-|Echtzeit|verfolg", re.I)

# App Store Connect refuses „App Intent description "…" cannot contain "iphone"“ (ITMS-90626), after the upload. Apple does not publish the
# list: iphone, mac, siri and apple are known from refused builds, the others are of the same kind.
APPLE_PRODUCTS = re.compile(r"(?<![^\W\d_])(?:iphones?|ipads?|ipod|siri|apple|mac(?:s|os|book)?|imac|ios|ipados|watchos|airpods|homepod|carplay|"
                            r"facetime|imessage|icloud)(?![^\W\d_])", re.I)
INTENTS = os.path.join("Metadata.appintents", "extract.actionsdata")

# Sections without any text of ours: machine code, call stubs, unwind tables.
CODE_SECTIONS = {"__text", "__stubs", "__objc_stubs", "__stub_helper", "__unwind_info", "__eh_frame"}
ZEROFILL_TYPES = {0x1, 0xC, 0x12}
EXTENSION_FOLDERS = ("PlugIns", "Extensions")
TEXT_FILES = (".json", ".plist", ".yaml", ".yml", ".strings", ".stringsdict", ".actionsdata", ".txt", ".html", ".xcprivacy")


# ---------------------------------------------------------------- Mach-O

def macho_sections(data, base=0):
    """[(segment, section, bytes)] of a Mach-O file, thin or universal: what gets loaded, without the symbol table (__LINKEDIT), which an
    archive strips. Empty when `data` is something else."""
    if len(data) < base + 32:
        return []
    fat, = struct.unpack_from(">I", data, base)
    if fat in (0xCAFEBABE, 0xCAFEBABF) and base == 0:
        count, = struct.unpack_from(">I", data, 4)
        entry, layout = (20, ">IIIII") if fat == 0xCAFEBABE else (32, ">IIQQII")
        found = []
        for i in range(count):
            found += macho_sections(data, struct.unpack_from(layout, data, 8 + i * entry)[2])
        return found
    if struct.unpack_from("<I", data, base)[0] != 0xFEEDFACF:
        return []
    found = []
    commands, = struct.unpack_from("<I", data, base + 16)
    offset = base + 32
    for _ in range(commands):
        command, size = struct.unpack_from("<II", data, offset)
        if command == 0x19:   # LC_SEGMENT_64
            sections, = struct.unpack_from("<I", data, offset + 64)
            for i in range(sections):
                at = offset + 72 + i * 80
                name, segment = (data[at + k:at + k + 16].rstrip(b"\0").decode("ascii", "replace") for k in (0, 16))
                length, start = struct.unpack_from("<QI", data, at + 40)
                flags, = struct.unpack_from("<I", data, at + 64)
                if (flags & 0xFF) not in ZEROFILL_TYPES and length:
                    found.append((segment, name, data[base + start:base + start + length]))
        offset += size
    return found


def searchable(data):
    """The parts of a binary where a text of ours can be; the whole file when it is not Mach-O."""
    sections = macho_sections(data)
    return [body for _, name, body in sections if name not in CODE_SECTIONS] if sections else [data]


def occurrences(phrase, parts, separator=b"\0"):
    """(count, the first literal around it) of a phrase in the given byte strings."""
    needle, count, sample = phrase.encode("utf-8"), 0, ""
    for part in parts:
        at = part.find(needle)
        while at >= 0:
            if not count:
                start = max(part.rfind(separator, 0, at) + 1, at - 60)
                end = part.find(separator, at)
                sample = part[start:min(end if end >= 0 else len(part), at + len(needle) + 60)].decode("utf-8", "replace")
            count += 1
            at = part.find(needle, at + 1)
    return count, " ".join(sample.replace("\ufffd", "").split())


# ---------------------------------------------------------------- bundle

class Bundle:
    """The app or an extension inside it."""

    def __init__(self, path, name):
        self.path, self.name = path, name
        with open(os.path.join(path, "Info.plist"), "rb") as f:
            self.info = plistlib.load(f)

    def file(self, *parts):
        return os.path.join(self.path, *parts)

    @property
    def executable(self):
        return self.file(self.info.get("CFBundleExecutable", ""))


def bundles(app):
    """The app first, then its extensions."""
    found = [Bundle(app, os.path.basename(app))]
    for folder in EXTENSION_FOLDERS:
        inside = os.path.join(app, folder)
        for name in sorted(os.listdir(inside)) if os.path.isdir(inside) else []:
            if name.endswith(".appex"):
                found.append(Bundle(os.path.join(inside, name), name))
    return found


def manifest_problems(bundle):
    """(errors, warnings). Apple reads PrivacyInfo.xcprivacy at the root of each bundle with an executable; an API without a reason stops
    the upload (ITMS-91053), and so does an invalid file (ITMS-91056). A reason nobody needs is only untidy."""
    path = bundle.file(MANIFEST)
    if not os.path.exists(path):
        return [f"{bundle.name}: {MANIFEST} fehlt"], []
    try:
        manifest = privacy_manifest.load(path)
    except Exception as error:
        return [f"{bundle.name}: {MANIFEST} ist keine Property List ({error})"], []
    errors, warnings = privacy_manifest.format_problems(manifest), []
    if not errors and os.path.isfile(bundle.executable):
        with open(bundle.executable, "rb") as f:
            used = {category: ", ".join(names) for category, names in privacy_manifest.used_in_binary(f.read()).items()}
        errors, warnings = privacy_manifest.missing_reasons(manifest, used), privacy_manifest.unused_reasons(manifest, used)
    return tuple([f"{bundle.name}/{MANIFEST}: {problem}" for problem in problems] for problems in (errors, warnings))


def collected_data_hint(app, conditions):
    """The manifest says that nothing is collected. With accounts or live data that has to change before a version is submitted."""
    missing = [name for name, condition in (("Konten", "NOACCOUNTS"), ("Live-Daten", "NOLIVE")) if condition not in conditions]
    try:
        collected = privacy_manifest.load(app.file(MANIFEST)).get("NSPrivacyCollectedDataTypes")
    except Exception:
        return []
    if missing and not collected:
        return [f"{app.name}/{MANIFEST}: NSPrivacyCollectedDataTypes ist leer, die Variante hat aber {' und '.join(missing)} – "
                "für interne Tester in Ordnung, vor einer Einreichung ergänzen (scripts/privacy_manifest.py)"]
    return []


def texts(value, key=""):
    """Every string in a property list as (key, text)."""
    if isinstance(value, dict):
        for name, item in value.items():
            yield from texts(item, f"{key}.{name}" if key else name)
    elif isinstance(value, list):
        for item in value:
            yield from texts(item, key)
    elif isinstance(value, str):
        yield key, value


def info_problems(found, conditions, version=None, build=None):
    """Info.plist of the app and its extensions against the conditions."""
    app, problems = found[0], []
    info = app.info

    def forbid(key, why):
        if key in info:
            problems.append(f"{app.name}: {key} steht noch in Info.plist ({why}) – scripts/appstore_plist.py nach xcodegen ausführen")

    forbid("LSApplicationQueriesSchemes", "nur für AltStore, SideStore und Installationslinks")
    if "NOLIVE" in conditions:
        forbid("BGTaskSchedulerPermittedIdentifiers", "nur für „Live verfolgen“")
        forbid("NSAlarmKitUsageDescription", "nur für den Aussteige-Wecker")
        if "fetch" in info.get("UIBackgroundModes", []):
            problems.append(f"{app.name}: UIBackgroundModes enthält noch fetch – scripts/appstore_plist.py nach xcodegen ausführen")
        for key, text in texts(info):
            if "UsageDescription" in key and LIVE_WORDS.search(text):
                problems.append(f"{app.name}: {key} verspricht eine Live-Funktion („{LIVE_WORDS.search(text).group(0)}“)")
    if "NOACCOUNTS" in conditions and info.get("KBNativeAppleSignIn") not in ("NO", False, None):
        problems.append(f"{app.name}: KBNativeAppleSignIn ist {info['KBNativeAppleSignIn']!r}, ohne Konten muss es NO sein (KB_NATIVE_APPLE_SIGNIN=NO)")
    if info.get("CFBundleIdentifier") != APP_BUNDLE_ID:
        problems.append(f"{app.name}: Bundle-ID {info.get('CFBundleIdentifier')} statt {APP_BUNDLE_ID}")
    for bundle in found:
        if not os.path.isfile(bundle.executable):   # nothing below would look into it, and everything would seem fine
            problems.append(f"{bundle.name}: das Programm {bundle.info.get('CFBundleExecutable')} fehlt")
        family = bundle.info.get("UIDeviceFamily")
        if family != [1]:
            problems.append(f"{bundle.name}: UIDeviceFamily ist {family}, die Store-Variante ist nur für das iPhone – xcodebuild braucht "
                            "TARGETED_DEVICE_FAMILY=1 (scripts/appstore_flavor.py --build-settings)")
        for key, text in texts(bundle.info):
            if "$(" in text:
                problems.append(f"{bundle.name}: {key} ist nicht aufgelöst ({text})")
        for key, wanted, option in (("CFBundleShortVersionString", version, "Version"), ("CFBundleVersion", build, "Build")):
            actual, expected = bundle.info.get(key), wanted or info.get(key)
            if actual != expected:
                problems.append(f"{bundle.name}: {option} {actual} statt {expected}")
        if bundle is not app and not str(bundle.info.get("CFBundleIdentifier", "")).startswith(APP_BUNDLE_ID + "."):
            problems.append(f"{bundle.name}: Bundle-ID {bundle.info.get('CFBundleIdentifier')} gehört nicht zu {APP_BUNDLE_ID}")
    if len(found) < 2:
        problems.append(f"{app.name}: die Widget-Erweiterung fehlt in PlugIns/")
    return problems


def config_problems(app, conditions):
    """AppConfig.json (scripts/write_app_config.py): an address of a service the variant does not have would be a dormant feature."""
    path = app.file("AppConfig.json")
    if not os.path.exists(path):
        return [f"{app.name}: AppConfig.json fehlt"]
    with open(path, encoding="utf-8") as f:
        config = json.load(f)
    empty = [("updateManifestURL", "UPDATE_MANIFEST_URL", "Updates kommen aus dem App Store")]
    if "NOLIVE" in conditions:
        empty.append(("liveConfigURL", "LIVE_CONFIG_URL", "keine Live-Daten"))
    if "NOACCOUNTS" in conditions:
        empty.append(("apiBaseURL", "API_BASE_URL", "keine Konten"))
    return [f"{app.name}: AppConfig.json nennt {key} ({why}) – {variable} muss leer sein" for key, variable, why in empty if config.get(key)]


def contact_problems(app):
    """What App Review looks for in the app: a link to the privacy policy (Guideline 5.1.1(i)) and a way to reach somebody (1.5). The app takes
    both from AppConfig.json (LegalLinks.swift, „Feedback senden“). The address itself is never part of a message."""
    path = app.file("AppConfig.json")
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as f:
        config = json.load(f)
    problems = []
    if not re.fullmatch(r"https://[^\s{}<>]+/", str(config.get("siteURL") or "")):
        problems.append(f"{app.name}: AppConfig.json ohne siteURL – die App verlinkt weder Datenschutzerklärung noch Impressum und Support. "
                        "SITE_URL setzen, sobald die Seiten online sind (Actions › Webseite, docs/APP_STORE.md)")
    if "EMAIL" not in build_site.contact({"KONTAKT_EMAIL": config.get("supportEmail")})[0]:
        problems.append(f"{app.name}: AppConfig.json ohne brauchbare supportEmail – „Feedback senden“ hat keinen Empfänger. "
                        "Sie kommt aus dem GitHub-Secret KONTAKT_EMAIL (docs/APP_STORE.md)")
    return problems


def intent_problems(found):
    """Texts of the App Intents that would get the build refused. Xcode writes each of them as {"key": text}."""
    problems = []
    for bundle in found:
        if not os.path.exists(bundle.file(INTENTS)):
            continue
        with open(bundle.file(INTENTS), encoding="utf-8") as f:
            metadata = json.load(f)
        for text in dict.fromkeys(text for key, text in texts(metadata) if key.endswith(".key")):
            word = APPLE_PRODUCTS.search(text)
            if word:
                problems.append(f"{bundle.name}: ein Kurzbefehl-Text nennt „{word.group(0)}“, Apple lehnt den Build dafür ab (ITMS-90626) – {text}")
    return problems


def asset_problems(found, conditions):
    """The compiled asset catalog names every picture: „Wappen/AT-7-chip“ (LOGO_SPEC §3.5)."""
    problems = []
    for bundle in found:
        path = bundle.file("Assets.car")
        if "APPSTORE" not in conditions or not os.path.exists(path):
            continue
        with open(path, "rb") as f:
            names = sorted(set(re.findall(rb"Wappen/[A-Za-z0-9-]+", f.read())))
        if names:
            problems.append(f"{bundle.name}: Assets.car enthält noch {len(names)} Landeswappen ({names[0].decode()} …) – xcodebuild braucht "
                            f"EXCLUDED_SOURCE_FILE_NAMES={appstore_flavor.ARMS_CATALOG} (scripts/appstore_flavor.py --build-settings)")
    return problems


def live_resource_problems(found, conditions):
    """Without live data nobody reads the sounds of the Aussteige-Wecker and the rules for connections: they would lie in the app unused."""
    if "NOLIVE" not in conditions:
        return []
    problems = []
    for bundle in found:
        names = sorted(name for pattern in appstore_flavor.LIVE_RESOURCES for name in fnmatch.filter(os.listdir(bundle.path), pattern))
        if names:
            problems.append(f"{bundle.name}: enthält noch Dateien der Live-Funktionen ({', '.join(names)}) – xcodebuild braucht "
                            f"EXCLUDED_SOURCE_FILE_NAMES mit {' '.join(appstore_flavor.LIVE_RESOURCES)} "
                            "(scripts/appstore_flavor.py --build-settings)")
    return problems


def live_addresses(found, conditions):
    """One line for the log about LIVE_HOSTS in a build without live data."""
    if "NOLIVE" not in conditions:
        return []
    hosts = [host for host in LIVE_HOSTS
             if any(occurrences(host, parts, separator)[0] for bundle in found for _, parts, separator in sources(bundle))]
    if not hosts:
        return ["Live-Dienste: keine ihrer Adressen steht im Programm"]
    return [f"Live-Dienste: im Programm stehen noch {', '.join(hosts)} (unbenutzter Teil von KlimaCore, docs/APP_STORE_PLAN.md §5)"]


def readable(path):
    """A text file as UTF-8; JSON without its \\u and \\/ escapes, so a phrase is found the way it is written in the source."""
    with open(path, "rb") as f:
        data = f.read()
    if path.endswith((".json", ".actionsdata")):
        try:
            return json.dumps(json.loads(data), ensure_ascii=False).encode("utf-8")
        except ValueError:
            pass
    elif path.endswith((".plist", ".strings", ".xcprivacy")):
        try:
            return "\n".join(f"{key}: {text}" for key, text in texts(plistlib.loads(data))).encode("utf-8")
        except Exception:
            pass
    return data


def sources(bundle):
    """(name, parts, separator) of everything in a bundle that is searched: its binary, its frameworks, its text files. Extensions are
    bundles of their own."""
    if os.path.isfile(bundle.executable):
        with open(bundle.executable, "rb") as f:
            yield bundle.name, searchable(f.read()), b"\0"
    for base, folders, files in os.walk(bundle.path):
        folders[:] = sorted(folder for folder in folders if folder not in EXTENSION_FOLDERS)
        for name in sorted(files):
            path = os.path.join(base, name)
            label = f"{bundle.name}/{os.path.relpath(path, bundle.path)}"
            if name.endswith(TEXT_FILES):
                yield label, [readable(path)], b'"' if name.endswith((".json", ".actionsdata")) else b"\n"
            elif name.endswith(".dylib") or os.path.splitext(os.path.basename(base))[1] == ".framework" and "." not in name:
                with open(path, "rb") as f:
                    yield label, searchable(f.read()), b"\0"


def leftovers(found, conditions):
    """[(condition, phrase, what it stands for, where, count, sample)] of phrases the conditions rule out."""
    result = []
    for bundle in found:
        for label, parts, separator in sources(bundle):
            for condition in conditions:
                for phrase, meaning in FORBIDDEN[condition]:
                    count, sample = occurrences(phrase, parts, separator)
                    if count:
                        result.append((condition, phrase, meaning, label, count, sample))
    return result


# ---------------------------------------------------------------- compile conditions

NOT_CHECKED = "Bedingungen nicht geprüft"


def compiled_conditions(log):
    """{Swift module: the store conditions it was compiled with} from the compiler calls in an xcodebuild log."""
    found = {}
    for line in log.split("\n"):
        module = re.search(r"\s-module-name (\w+)", line)
        if module and "swift" in line:
            names = set(re.findall(r"\s-D ?(\w+)", line)) & set(appstore_flavor.CONDITIONS)
            found.setdefault(module.group(1), set()).update(names)
    return found


def condition_problems(log, conditions):
    """The app and the widget extension are compiled with exactly the conditions of the variant, the packages with none (project.yml)."""
    problems, modules = [], compiled_conditions(log)
    for module in ("KlimaBilanz", "KlimaBilanzWidgets"):
        if module not in modules:
            problems.append(f"{module}: kein Compiler-Aufruf im Build-Log – {NOT_CHECKED}")
        elif modules[module] != set(conditions):
            problems.append(f"{module}: mit {' '.join(sorted(modules[module])) or 'keiner Bedingung'} übersetzt statt {' '.join(conditions)} "
                            "– KB_FLAVOR_CONDITIONS an xcodebuild übergeben (scripts/appstore_flavor.py --build-settings)")
    for module in sorted(set(modules) - {"KlimaBilanz", "KlimaBilanzWidgets"}):
        if modules[module]:
            problems.append(f"{module}: Paket mit {' '.join(sorted(modules[module]))} übersetzt – die Linux-Prüfung übersetzt Pakete ohne Bedingungen")
    return problems


# ---------------------------------------------------------------- signature (macOS)

def codesign_entitlements(path):
    """The entitlements a bundle is signed with. The output stays here: it names the team."""
    for arguments in (["--entitlements", "-", "--xml"], ["--entitlements", ":-"]):   # the second one for an older codesign
        process = subprocess.run(["codesign", "-d", *arguments, path], capture_output=True)
        start = process.stdout.find(b"<?xml")
        if not process.returncode and start >= 0:
            return plistlib.loads(process.stdout[start:].rstrip(b"\0"))
    return None


def signature_problems(found, conditions, app_group, read=codesign_entitlements):
    """The App Group on the app and on the extension, a distribution signature, and nothing the variant does not use."""
    problems = []
    for bundle in found:
        entitlements = read(bundle.path)
        if entitlements is None:
            problems.append(f"{bundle.name}: keine lesbare Signatur")
            continue
        if app_group and app_group not in entitlements.get("com.apple.security.application-groups", []):
            problems.append(f"{bundle.name}: ohne die App-Gruppe {app_group} signiert – Widgets und App sähen verschiedene Daten "
                            "(Entwicklerportal: Gruppe beiden App-IDs zuweisen)")
        if entitlements.get("get-task-allow"):
            problems.append(f"{bundle.name}: get-task-allow ist an – das ist eine Entwicklungs-, keine App-Store-Signatur")
        if "NOACCOUNTS" in conditions and "com.apple.developer.applesignin" in entitlements:
            problems.append(f"{bundle.name}: mit „Sign in with Apple“ signiert, obwohl es keine Konten gibt – "
                            "scripts/appstore_plist.py --entitlements nach xcodegen ausführen")
    return problems


# ---------------------------------------------------------------- report

def check(app, conditions, version=None, build=None, signed=False, app_group=None, allow_pending=False, build_log=None,
          read_entitlements=codesign_entitlements):
    """(errors, warnings, what was fine) as printable lines."""
    errors, warnings, fine = [], [], []
    found = bundles(app)
    for bundle in found:
        problems, untidy = manifest_problems(bundle)
        errors += problems
        warnings += untidy
        if not problems:
            fine.append(f"{bundle.name}/{MANIFEST}: {privacy_manifest.describe(privacy_manifest.load(bundle.file(MANIFEST)))}")
    warnings += collected_data_hint(found[0], conditions)
    errors += intent_problems(found)
    problems = asset_problems(found, conditions)
    errors += problems
    if "APPSTORE" in conditions and not problems and os.path.exists(found[0].file("Assets.car")):
        fine.append(f"{found[0].name}/Assets.car: keine Landeswappen")
    problems = live_resource_problems(found, conditions)
    errors += problems
    if "NOLIVE" in conditions and not problems:
        fine.append(f"{found[0].name}: keine Dateien der Live-Funktionen")
    fine += live_addresses(found, conditions)
    problems = info_problems(found, conditions, version, build) + config_problems(found[0], conditions)
    errors += problems
    if not problems:
        info = found[0].info
        fine.append(f"Info.plist und AppConfig.json passen zur Variante ({info.get('CFBundleShortVersionString')}, Build {info.get('CFBundleVersion')})")
    problems = contact_problems(found[0])
    (warnings if allow_pending else errors).extend(problems)
    if not problems:
        fine.append("Datenschutzerklärung, Impressum, Support und die Adresse für Feedback sind eingetragen")
    if build_log is not None:
        problems = condition_problems(build_log, conditions)
        # No compiler call in the log says nothing about the app: only the build that everything counts for stops there.
        unchecked = [problem for problem in problems if allow_pending and problem.endswith(NOT_CHECKED)]
        warnings += unchecked
        errors += [problem for problem in problems if problem not in unchecked]
        if not problems:
            fine.append(f"App und Erweiterung sind mit {' '.join(conditions)} übersetzt, die Pakete ohne")
    if signed:
        problems = signature_problems(found, conditions, app_group, read_entitlements)
        errors += problems
        if not problems:
            fine.append("App und Erweiterung sind für den App Store signiert, die App-Gruppe ist dabei")
    clean = set(conditions)
    for condition, phrase, meaning, label, count, sample in leftovers(found, conditions):
        clean.discard(condition)
        line = f"{condition}: „{phrase}“ {count}× in {label} ({meaning}) – {sample}"
        if allow_pending and condition in PENDING:
            warnings.append(f"{line} [offen: {PENDING[condition]}]")
        else:
            errors.append(line)
    for condition in conditions:
        if condition in clean:
            fine.append(f"{condition}: keiner von {len(FORBIDDEN[condition])} Texten ist noch in der App"
                        + (f" – Zeile in PENDING löschen ({PENDING[condition]})" if condition in PENDING else ""))
    return errors, warnings, fine


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--app", required=True)
    parser.add_argument("--conditions", required=True)
    parser.add_argument("--version")
    parser.add_argument("--build")
    parser.add_argument("--signed", action="store_true")
    parser.add_argument("--app-group")
    parser.add_argument("--build-log")
    parser.add_argument("--allow-pending", action="store_true")
    args = parser.parse_args(argv)
    try:
        conditions = appstore_flavor.store_conditions(args.conditions)
    except ValueError as error:
        print(f"::error title=App-Store-Variante::{error}")
        return 1
    app = os.path.normpath(args.app)
    if not os.path.isfile(os.path.join(app, "Info.plist")):
        print(f"::error title=App-Store-Variante::{app} ist keine gebaute App")
        return 1
    log = None
    if args.build_log:
        with open(args.build_log, encoding="utf-8", errors="replace") as f:
            log = f.read()
    errors, warnings, fine = check(app, conditions, args.version, args.build, args.signed, args.app_group, args.allow_pending, log)
    print(f"App-Store-Variante {' '.join(conditions)}")
    for line in fine:
        print(f"  ✓ {line}")
    for line in warnings:
        print(f"::warning title=App-Store-Variante::{line}")
    for line in errors:
        print(f"::error title=App-Store-Variante::{line}")
    print(f"--- {len(errors)} Fehler, {len(warnings)} offen")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"### App-Store-Variante `{' '.join(conditions)}`\n\n")
            for mark, lines in (("✅", fine), ("⏳", warnings), ("❌", errors)):
                f.writelines(f"- {mark} {line}\n" for line in lines)
            f.write("\n")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
