#!/usr/bin/env python3
"""Static integration checks before a CI build (ios.yml runs this before anything is compiled):
 - duplicate top-level (non-private) type names per target (App = App/Sources + Shared, Widgets = Widgets/Sources + Shared)
 - required contract views exist
 - obviously unbalanced braces per file
 - sideload compatibility (docs/SETUP.md, docs/EXIT_ALARM.md §7): the app is re-signed by AltStore/SideStore with a free Apple ID,
   so the entitlements it is signed with (App/Supporting/*-Sideload.entitlements) may hold nothing that needs a paid account,
   UIBackgroundModes stay on a short list that needs no entitlement, and a framework that wants a usage string in Info.plist
   (AlarmKit, location, background location) finds it in project.yml
 - the signing secrets alone switch nothing on in ios.yml (docs/APP_STORE_PLAN.md, T0): every step that reads one or runs
   scripts/signed_build.sh waits for the repository variable SIGNED_SIDELOAD=true, and nothing there uploads to TestFlight
 - appstore.yml signs with the owner's account in a public repository (docs/APP_STORE_PLAN.md, T7): started by hand only, read-only
   token, secrets only in steps that mask them, xcodebuild writes into files, nothing but symbols becomes an artifact, and no call that
   would submit or release a version or invite anybody from outside
 - the App Store variants (docs/APP_STORE_PLAN.md §1): project.yml hands KB_FLAVOR_CONDITIONS to the app and the widget extension and
   leaves it empty for the sideload build; an `#if` names a condition that exists (a typo is never true, its code would stay in the
   store build), and the packages do not ask for one (Xcode compiles them without)
 - no text of an App Intent names a product of Apple: App Store Connect refuses the whole build for it, after the upload (ITMS-90626)
 - no text of the app calls something a Beta: App Review Guideline 2.2, "Demos, betas, and trial versions of your app don't belong on
   the App Store" (docs/APP_STORE_PLAN.md, T6)
 - the privacy manifests of the app and the widget extension (scripts/privacy_manifest.py): there, in the target, valid for Apple, and
   they name exactly the required-reason APIs the code uses – an API without a reason stops the upload
 - the widget extension and the code it shares with the app never reach the network: no URLSession, URLRequest,
   HafasClient or LiveDataService in Widgets/ or Shared/ (docs/WIDGETS.md §1 – widgets only read the App Group cache;
   Shared/ is compiled into the extension too, so a network call there would run inside it). Comments and the text of string
   literals do not count (code inside a \\( ) interpolation does). A file that genuinely needs one of these names goes into NETWORK_ALLOW with a reason."""
import os, re, sys, collections, functools, glob, plistlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appstore_flavor  # noqa: E402
import check_appstore_build  # noqa: E402
import privacy_manifest  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DECL = re.compile(r'^(?:@\w+(?:\([^)]*\))?\s+)*(?:(public|internal|fileprivate|private|open)\s+)?(?:final\s+)?(struct|class|enum|actor|protocol)\s+([A-Za-z_]\w*)', re.M)
CONTRACT = ["DashboardView", "TripsView", "TripDetailView", "TripEditorView", "StationPickerView", "FavoritesManagerView",
            "StatisticsView", "TicketView", "OnboardingFlow", "AchievementsView", "SettingsView", "UpdateSheet", "WidgetGalleryView", "PlannerRootView"]

# Targets that must stay network-free and the names that mean "talks to the network".
NETWORK_FREE_DIRS = ["Widgets", "Shared"]
NETWORK_NAMES = re.compile(r'\b(URLSession|URLRequest|HafasClient|LiveDataService)\b')
# {repo-relative path: (names that file may use, reason)} – empty on purpose: today nothing in Widgets/ or Shared/ needs one.
NETWORK_ALLOW = {}


# Sideload compatibility. Everything outside these lists breaks the install with a free Apple ID (or is a decision the owner takes
# on purpose: add it here with the reason, not silently in project.yml).
ALLOWED_SIDELOAD_ENTITLEMENTS = {
    "com.apple.security.application-groups": "App Group of the widgets; AltStore/SideStore rewrite it for the free account",
}
ALLOWED_BACKGROUND_MODES = {
    "fetch": "background refresh of Live verfolgen (needs no entitlement)",
    "location": "Aussteige-Wecker and Fahrt aufzeichnen (needs no entitlement, the user's permission)",
}
# (what the code uses, the Info.plist key that must be in project.yml)
USAGE_STRINGS = [
    (re.compile(r'\bimport\s+AlarmKit\b'), "NSAlarmKitUsageDescription"),
    (re.compile(r'\bCLLocationManager\b'), "NSLocationWhenInUseUsageDescription"),
    (re.compile(r'\brequestAlwaysAuthorization\b'), "NSLocationAlwaysAndWhenInUseUsageDescription"),
    (re.compile(r'\brequestFullAccessToEvents\b'), "NSCalendarsFullAccessUsageDescription"),   # MARK: calendarsuggestions
]


def swift_files(*dirs, root=ROOT):
    for d in dirs:
        for base, _, files in os.walk(os.path.join(root, d)):
            for f in sorted(files):
                if f.endswith(".swift"):
                    yield os.path.join(base, f)


def read_text(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def top_level_decls(path):
    src = read_text(path)
    # only consider declarations at column 0 (top level)
    out = []
    for m in DECL.finditer(src):
        line_start = src.rfind("\n", 0, m.start()) + 1
        if m.start() != line_start:
            continue
        access = m.group(1) or ""
        if access in ("private", "fileprivate"):
            continue
        out.append(m.group(3))
    return out, src


RAW_START = re.compile(r'#+"')


def _scan_string(src, i):
    """`src[i]` starts a string literal (single-line, triple-quoted, or either one behind `#`s). Returns the index after
    the literal and its code: what sits inside an interpolation is code (an interpolation with URLSession.shared in it
    uses the network), the rest is text. Newlines are kept in both, so line numbers stay."""
    n = len(src)
    hashes = 0
    while src[i] == "#":
        hashes += 1
        i += 1
    multiline = src.startswith('"""', i)
    quote = '"""' if multiline else '"'
    end = quote + "#" * hashes
    marker = "\\" + "#" * hashes   # the backslash of an escape or interpolation (`\#(` in a raw string)
    i += len(quote)
    code = []
    while i < n and not src.startswith(end, i):
        if src.startswith(marker + "(", i):
            start = i + len(marker)   # at the "("
            k, depth = start, 0
            while k < n:
                ch = src[k]
                if ch == '"' or (ch == "#" and RAW_START.match(src, k)):
                    k = _scan_string(src, k)[0]
                    continue
                k += 1
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth == 0:
                        break
            code.append(" " + code_only(src[start + 1:k - 1] if depth == 0 else src[start + 1:k]) + " ")
            i = k
            continue
        if src.startswith(marker, i) and i + len(marker) < n:   # an escape: the next character is not the end
            if src[i + len(marker)] == "\n":
                code.append("\n")
            i += len(marker) + 1
            continue
        if src[i] == "\n":
            if not multiline:
                break   # an unterminated single-line string: stop at the line end
            code.append("\n")
        i += 1
    if src.startswith(end, i):
        i += len(end)
    return i, "".join(code)


@functools.lru_cache(maxsize=None)   # four checks read the same files
def code_only(src):
    """`src` with comments and the text of string literals blanked out (newlines kept, so line numbers stay): what is left
    is code a compiler would act on, including the code inside string interpolations. Handles //, nested /* */, "…" with
    escapes, raw #"…"# and multi-line triple-quoted strings."""
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        two = src[i:i + 2]
        if two == "//":
            while i < n and src[i] != "\n":
                i += 1
        elif two == "/*":
            depth = 1
            i += 2
            while i < n and depth:
                if src[i:i + 2] == "/*":
                    depth += 1
                    i += 2
                elif src[i:i + 2] == "*/":
                    depth -= 1
                    i += 2
                else:
                    out.append("\n" if src[i] == "\n" else " ")
                    i += 1
        elif c == '"' or (c == "#" and RAW_START.match(src, i)):
            i, inner = _scan_string(src, i)
            out.append(" " + inner)
        else:
            out.append(c)
            i += 1
    return "".join(out)


def network_problems(root=ROOT, allow=None):
    """One message per use of a network type in Widgets/ or Shared/ (outside NETWORK_ALLOW)."""
    allow = NETWORK_ALLOW if allow is None else allow
    problems = []
    for path in swift_files(*NETWORK_FREE_DIRS, root=root):
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        permitted = set(allow.get(rel, ((), ""))[0])
        code = code_only(read_text(path))
        for number, line in enumerate(code.split("\n"), 1):
            for m in NETWORK_NAMES.finditer(line):
                if m.group(1) not in permitted:
                    problems.append(f"[network] {rel}:{number}: {m.group(1)} – Widgets and Shared/ never touch the network (docs/WIDGETS.md §1)")
    return problems


def _background_modes(yml):
    """The `- value` lines under UIBackgroundModes in project.yml (the key of the app target's Info.plist)."""
    modes = []
    lines = yml.split("\n")
    for i, line in enumerate(lines):
        if re.match(r'\s*UIBackgroundModes:\s*$', line):
            indent = len(line) - len(line.lstrip())
            for follow in lines[i + 1:]:
                item = re.match(r'(\s*)-\s*([\w-]+)\s*(?:#.*)?$', follow)
                if item and len(item.group(1)) > indent:
                    modes.append(item.group(2))
                elif follow.strip() and not follow.lstrip().startswith("#"):
                    break
    return modes


def sideload_problems(root=ROOT, allowed_entitlements=None, allowed_modes=None):
    """One message per entitlement, background mode or missing usage string that a sideloaded build cannot carry. Skipped for a tree
    without project.yml (the unit tests build small trees)."""
    allowed_entitlements = ALLOWED_SIDELOAD_ENTITLEMENTS if allowed_entitlements is None else allowed_entitlements
    allowed_modes = ALLOWED_BACKGROUND_MODES if allowed_modes is None else allowed_modes
    yml_path = os.path.join(root, "project.yml")
    if not os.path.exists(yml_path):
        return []
    problems = []
    yml = read_text(yml_path)
    # 1. What the IPA is signed with: nothing that needs a paid Apple Developer account.
    for path in sorted(glob.glob(os.path.join(root, "App", "Supporting", "*.entitlements"))):
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        if "-Sideload." not in rel:
            continue
        try:
            with open(path, "rb") as f:
                keys = list(plistlib.load(f))
        except Exception as error:   # an unreadable file would sign nothing: say so instead of passing
            problems.append(f"[sideload] {rel}: not a property list ({error})")
            continue
        for key in keys:
            if key not in allowed_entitlements:
                problems.append(f"[sideload] {rel}: entitlement {key} needs a paid Apple Developer account – AltStore/SideStore could not install the app")
    # 2. Background modes: only the ones that need no entitlement and are in use.
    for mode in _background_modes(yml):
        if mode not in allowed_modes:
            problems.append(f"[sideload] project.yml: UIBackgroundModes {mode} is not on the reviewed list (scripts/check_integration.py)")
    # 3. A framework that asks for a usage string must find it, or the app crashes at the first call.
    code = {}
    for path in swift_files("App/Sources", "Shared", "Widgets/Sources", root=root):
        code[path] = code_only(read_text(path))
    for pattern, key in USAGE_STRINGS:
        users = [os.path.relpath(p, root).replace(os.sep, "/") for p, text in code.items() if pattern.search(text)]
        if users and not re.search(rf'^\s*{key}:', yml, re.M):
            problems.append(f"[sideload] project.yml: {key} is missing, but {users[0]} needs it (iOS ends the app at the first use without it)")
    if any(re.search(r'\ballowsBackgroundLocationUpdates\s*=\s*true\b', text) for text in code.values()) and "location" not in _background_modes(yml):
        problems.append("[sideload] project.yml: UIBackgroundModes lacks location, but the code sets allowsBackgroundLocationUpdates = true")
    return problems


# `#if` conditions of the app and the widget extension: ours, Xcode's DEBUG, and what the compiler evaluates itself (`canImport(…)`).
KNOWN_CONDITIONS = set(appstore_flavor.CONDITIONS) | {"DEBUG", "true", "false"}
IF_DIRECTIVE = re.compile(r'^\s*#(?:if|elseif)\b(.*)$')
COMPILER_CONDITION = re.compile(r'\b(?:canImport|os|arch|targetEnvironment|swift|compiler|hasFeature|hasAttribute|_runtime|_endian|_ptrauth)\s*\([^)]*\)')
FLAVOR_TARGETS = ("KlimaBilanz", "KlimaBilanzWidgets")


def if_conditions(src):
    """(line number, name) of every condition an `#if` or `#elseif` asks for by name."""
    if "#if" not in src:
        return
    for number, line in enumerate(code_only(src).split("\n"), 1):
        m = IF_DIRECTIVE.match(line)
        if m:
            for name in re.findall(r'[A-Za-z_]\w*', COMPILER_CONDITION.sub(" ", m.group(1))):
                yield number, name


def _holds(condition, conditions):
    """Whether an `#if` with this text is compiled for an iPhone, where everything the compiler evaluates itself is true but the simulator."""
    text = COMPILER_CONDITION.sub(lambda m: " false " if "simulator" in m.group() else " true ", condition)
    text = re.sub(r"[A-Za-z_]\w*", lambda m: str(m.group() == "true" or m.group() in conditions), text)
    if re.sub(r"True|False|&&|\|\||[!()\s]", "", text):
        raise ValueError(f"#if{condition}: not understood")
    return eval(text.replace("&&", " and ").replace("||", " or ").replace("!", " not "))   # only True, False, and, or, not, ( ) are left


def variant_source(src, conditions):
    """The lines of a Swift file that a build with these conditions compiles; the others are empty. For the tests that compare the texts of the
    store page and of the web pages with the app: a label that only the sideload build has does not count."""
    if "#if" not in src:
        return src
    out, stack = [], []   # stack: [this branch is compiled, one branch up to here was]
    for code, line in zip(code_only(src).split("\n"), src.split("\n")):
        directive = re.match(r"\s*#(if|elseif|else|endif)\b(.*)", code)
        if not directive:
            out.append(line if all(branch[0] for branch in stack) else "")
            continue
        word, condition = directive.groups()
        if word == "if":
            stack.append([_holds(condition, conditions)] * 2)
        elif word == "endif":
            stack.pop()
        else:
            compiled = not stack[-1][1] and (word == "else" or _holds(condition, conditions))
            stack[-1] = [compiled, compiled or stack[-1][1]]
        out.append("")
    return "\n".join(out)


def flavor_problems(root=ROOT):
    """One message per way the App Store conditions would silently do nothing, or something to the sideload build."""
    problems = []
    for path in swift_files("App/Sources", "Shared", "Widgets/Sources", root=root):
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        for number, name in if_conditions(read_text(path)):
            if name not in KNOWN_CONDITIONS:
                problems.append(f"[flavor] {rel}:{number}: #if {name} – no such condition (known: {', '.join(sorted(KNOWN_CONDITIONS - {'true', 'false'}))}; scripts/appstore_flavor.py)")
    for path in swift_files("Packages", root=root):
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        if "/.build/" in rel:
            continue
        for number, name in if_conditions(read_text(path)):
            if name in appstore_flavor.CONDITIONS:
                problems.append(f"[flavor] {rel}:{number}: #if {name} is never true here – the packages are compiled without KB_FLAVOR_CONDITIONS, decide it in the app target")
    yml_path = os.path.join(root, "project.yml")
    if not os.path.exists(yml_path):
        return problems
    section, target, default, wired = "", "", None, set()
    for line in read_text(yml_path).split("\n"):
        if re.match(r'\S', line) and not line.startswith("#"):
            section, target = line.split(":")[0], ""
        elif section == "targets" and re.match(r'  [\w-]+:\s*$', line):
            target = line.strip()[:-1]
        elif section == "settings" and re.match(r'\s*KB_FLAVOR_CONDITIONS:', line):
            default = line.split(":", 1)[1].split("#")[0].strip().strip("'\"")
        elif re.match(r'\s*SWIFT_ACTIVE_COMPILATION_CONDITIONS:', line) and "$(inherited)" in line and "$(KB_FLAVOR_CONDITIONS)" in line:
            wired.add(target)
    if default != "":
        problems.append(f"[flavor] project.yml: KB_FLAVOR_CONDITIONS must be \"\" in the project settings ({'missing' if default is None else repr(default)}) – the sideload build has no conditions")
    for name in FLAVOR_TARGETS:
        if name not in wired:
            problems.append(f"[flavor] project.yml: {name} needs SWIFT_ACTIVE_COMPILATION_CONDITIONS: \"$(inherited) $(KB_FLAVOR_CONDITIONS)\", or no `#if` of the store applies in it")
    return problems


# Where the texts of App Intents are written: titles, descriptions, parameters, phrases, names of entities and enum cases.
INTENT_TEXT = re.compile(r'\bIntentDescription\(|\b(?:Type)?DisplayRepresentation\(|@Parameter\(|\bAppShortcut\(|\bSummary\(|'
                         r'\b(?:LocalizedStringResource|(?:Type)?DisplayRepresentation|IntentDescription)\??\s*=\s*(?=")')


def _literals_after(src, i):
    """The string literals from `src[i]` on: of the whole call when a "(" stands before it, else the one literal that starts there."""
    depth, found = (1 if src[i - 1] == "(" else 0), []
    while i < len(src):
        c = src[i]
        if c == '"' or (c == "#" and RAW_START.match(src, i)):
            end = _scan_string(src, i)[0]
            found.append((i, src[i:end]))
            i = end
            if not depth:
                break
            continue
        if src.startswith("//", i):
            i = src.find("\n", i) if "\n" in src[i:] else len(src)
            continue
        depth += (c == "(") - (c == ")")
        if depth <= 0:
            break
        i += 1
    return found


def intent_text_problems(root=ROOT):
    """One message per text of an App Intent that names a product of Apple."""
    problems = []
    for path in swift_files("App/Sources", "Shared", "Widgets/Sources", root=root):
        src = read_text(path)
        if not re.search(r'^\s*import AppIntents\b', src, re.M):
            continue
        seen = set()
        for match in INTENT_TEXT.finditer(src):
            if "//" in src[src.rfind("\n", 0, match.start()) + 1:match.start()]:
                continue
            for at, literal in _literals_after(src, match.end()):
                word = check_appstore_build.APPLE_PRODUCTS.search(literal)
                if word and at not in seen:
                    seen.add(at)
                    rel = os.path.relpath(path, root).replace(os.sep, "/")
                    problems.append(f"[intents] {rel}:{src.count(chr(10), 0, at) + 1}: „{word.group(0)}“ in the text of an App Intent – App Store Connect refuses the build for it (ITMS-90626)")
    return problems


BETA = re.compile(r'(?<![\w-])Beta(?![\w])')


def string_literals(src):
    """(index, literal) of every string literal of the code; comments do not count."""
    i = 0
    while i < len(src):
        if src.startswith("//", i):
            i = src.find("\n", i) if "\n" in src[i:] else len(src)
        elif src.startswith("/*", i):
            depth, i = 1, i + 2
            while i < len(src) and depth:
                step = {"/*": 1, "*/": -1}.get(src[i:i + 2], 0)
                depth, i = depth + step, i + (2 if step else 1)
        elif src[i] == '"' or (src[i] == "#" and RAW_START.match(src, i)):
            end = _scan_string(src, i)[0]
            yield i, src[i:end]
            i = end
        else:
            i += 1


def beta_problems(root=ROOT):
    """One message per text of the app, or permission text, that says Beta."""
    problems, why = [], "App Review Guideline 2.2 – say what it cannot do instead"
    packages = [f"Packages/{name}/Sources" for name in sorted(os.listdir(os.path.join(root, "Packages")))] if os.path.isdir(os.path.join(root, "Packages")) else []
    for path in swift_files("App/Sources", "Shared", "Widgets/Sources", *packages, root=root):
        src = read_text(path)
        if not BETA.search(src):
            continue
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        for at, literal in string_literals(src):
            word = BETA.search(literal)
            if word:
                problems.append(f"[beta] {rel}:{src.count(chr(10), 0, at + word.start()) + 1}: a text of the app says „Beta“ ({why})")
    project = os.path.join(root, "project.yml")
    for number, line in enumerate(read_text(project).split("\n") if os.path.exists(project) else [], 1):
        if "UsageDescription" in line and BETA.search(line):
            problems.append(f"[beta] project.yml:{number}: a permission text says „Beta“ ({why})")
    return problems


# {folder of the bundle's PrivacyInfo.xcprivacy: where its code comes from}. The packages are linked into the binaries, so what they use
# counts for the bundle (the widget extension links KlimaCore only, project.yml).
PRIVACY_BUNDLES = {
    "App/Resources": ["App/Sources", "Shared", "Packages/KlimaCore/Sources", "Packages/KlimaCloud/Sources"],
    "Widgets/Resources": ["Widgets/Sources", "Shared", "Packages/KlimaCore/Sources"],
}


def _place(root, path, code, match):
    """„App/Sources/X.swift:12“ of a match in the code of a file."""
    return f"{os.path.relpath(path, root).replace(os.sep, '/')}:{code.count(chr(10), 0, match.start()) + 1}"


def privacy_problems(root=ROOT):
    """One message per thing App Store Connect would refuse in a privacy manifest, and per required-reason API it does not match. Skipped
    for a tree without project.yml (the unit tests build small trees)."""
    yml_path = os.path.join(root, "project.yml")
    if not os.path.exists(yml_path):
        return []
    yml, problems, seen = read_text(yml_path), [], {}
    for folder, sources in PRIVACY_BUNDLES.items():
        rel = f"{folder}/{privacy_manifest.MANIFEST}"
        used = {}
        for path in swift_files(*sources, root=root):
            if path not in seen:
                code = code_only(read_text(path))
                seen[path] = {category: f"{_place(root, path, code, match)} ({match.group(0).strip()})"
                              for category, match in privacy_manifest.used_in_source(code).items()}
                match = privacy_manifest.READS_THE_SYSTEMS_DEFAULTS.search(code)
                if match:
                    problems.append(f"[privacy] {_place(root, path, code, match)}: dictionaryRepresentation() also returns what the system wrote, no reason in {privacy_manifest.MANIFEST} covers that – use persistentDomain(forName:)")
            for category, place in seen[path].items():
                used.setdefault(category, place)
        if not re.search(rf'^\s*- path:\s*{re.escape(folder)}\s*(?:#.*)?$', yml, re.M):
            problems.append(f"[privacy] project.yml: {folder} is in no target, so {rel} would not be in the bundle")
        path = os.path.join(root, *rel.split("/"))
        if not os.path.exists(path):
            problems.append(f"[privacy] {rel} is missing – without it App Store Connect refuses the upload")
            continue
        try:
            manifest = privacy_manifest.load(path)
        except Exception as error:
            problems.append(f"[privacy] {rel}: not a property list ({error})")
            continue
        # A manifest that is not valid in itself is not compared with the code.
        for problem in (privacy_manifest.format_problems(manifest)
                        or privacy_manifest.missing_reasons(manifest, used) + privacy_manifest.unused_reasons(manifest, used)):
            problems.append(f"[privacy] {rel}: {problem}")
    return problems


# ios.yml builds the sideload flavor on every push. The App Store secrets live in the same repository, so a step there that reads
# one (or runs the signed build) needs the owner's explicit switch, and none of them may sit in a workflow- or job-wide `env:`.
SIGNING_USE = re.compile(r'\bsecrets\.(?:ASC_\w+|APPSTORE_\w+|APPLE_TEAM_ID)\b|\bsecrets\s*\[|\btoJSON\(\s*secrets\b|\bsigned_build\.sh\b')
SIGNED_GATE = re.compile(r"\bvars\.SIGNED_SIDELOAD\s*==\s*'true'")


def workflow_steps(text):
    """The steps of a GitHub workflow as (first line number, name, condition, text), plus the text outside of them. Line based, for
    our own workflows (the CI runner has no YAML parser): a step starts at a `- ` item of a `steps:` list and ends before the next
    item or at the end of the list. Comment lines are left out, folded `if: >-` conditions are joined."""
    steps, outside = [], []
    current, item_indent, list_indent = None, None, None
    for number, line in enumerate(text.split("\n"), 1):
        stripped = line.strip()
        indent = len(line) - len(line.lstrip())
        if stripped.startswith("#"):
            continue
        if list_indent is not None and stripped and indent <= list_indent and not (indent == list_indent and stripped.startswith("- ")):
            current, item_indent, list_indent = None, None, None
        if list_indent is None:
            outside.append(line)
            if re.match(r'\s*steps:\s*$', line):
                list_indent = indent
            continue
        if stripped.startswith("- ") and (item_indent is None or indent == item_indent):
            item_indent = indent
            current = [number, [line.replace("- ", "  ", 1)]]
            steps.append(current)
        elif current is not None:
            current[1].append(line)
    out = []
    for number, lines in steps:
        name, condition = "", ""
        key_indent = len(lines[0]) - len(lines[0].lstrip())
        for i, line in enumerate(lines):
            m = re.match(r'(\s*)(name|if):\s*(.*)$', line)
            if not m or len(m.group(1)) != key_indent:
                continue
            value = m.group(3).strip()
            if re.fullmatch(r'[|>][+-]?', value):
                folded = []
                for follow in lines[i + 1:]:
                    if follow.strip() and len(follow) - len(follow.lstrip()) <= key_indent:
                        break
                    folded.append(follow.strip())
                value = " ".join(part for part in folded if part)
            if m.group(2) == "name":
                name = value
            else:
                condition = value
        out.append((number, name, condition, "\n".join(lines)))
    return out, "\n".join(outside)


def workflow_problems(root=ROOT):
    """One message per step of ios.yml that the signing secrets alone would switch on, and per way to TestFlight in it."""
    rel = ".github/workflows/ios.yml"
    path = os.path.join(root, *rel.split("/"))
    if not os.path.exists(path):
        return []
    problems = []
    steps, outside = workflow_steps(read_text(path))
    for number, name, condition, text in steps:
        if SIGNING_USE.search(text):
            # `a || vars.SIGNED_SIDELOAD == 'true'` would run without the variable: the gate must hold for every run.
            if not SIGNED_GATE.search(condition) or "||" in condition:
                problems.append(f"[signing] {rel}:{number}: step „{name}“ uses the signing secrets – its if: must require vars.SIGNED_SIDELOAD == 'true' (docs/APP_STORE_PLAN.md, T0)")
        for m in re.finditer(r'\bTESTFLIGHT:[ \t]*(.*)$', text, re.M):
            if m.group(1).split(" #")[0].strip().strip("'\"") != "false":
                problems.append(f"[signing] {rel}:{number}: step „{name}“ sets TESTFLIGHT to {m.group(1).strip()} – the sideload flavor never goes to TestFlight")
    if SIGNING_USE.search(outside):
        problems.append(f"[signing] {rel}: a signing secret outside of a step reaches every step – read it only in the gated step")
    # The unsigned check of the store flavor runs on a commit tag; it promises to work without secrets.
    check_path = os.path.join(root, ".github", "workflows", "store-check.yml")
    if os.path.exists(check_path):
        for number, line in enumerate(read_text(check_path).split("\n"), 1):
            if re.search(r'\bsecrets\b', line.split("#")[0]):
                problems.append(f"[signing] .github/workflows/store-check.yml:{number}: the unsigned store check uses no secrets")
    if re.search(r'^\s*secrets:', outside, re.M):
        problems.append(f"[signing] {rel}: a called workflow gets no secrets from here")
    return problems


# What the App Store workflow must never do: hand a build to App Review, release or price a version, invite testers from outside.
PUBLIC_CALLS = re.compile(r'\b(?:reviewSubmissions?|reviewSubmissionItems|appStoreVersionSubmissions?|betaAppReviewSubmissions?|appStoreVersionReleaseRequests?|'
                          r'appPriceSchedules?|appAvailabilities|publicLinkEnabled|betaTesterInvitations)\b')


def appstore_workflow_problems(root=ROOT):
    """One message per thing in appstore.yml (and the scripts it runs) that would leak from the public repository or go further than the
    internal testers."""
    rel = ".github/workflows/appstore.yml"
    path = os.path.join(root, *rel.split("/"))
    problems = []
    for name in ["asc_api.py", *sorted(os.path.basename(p) for p in glob.glob(os.path.join(root, "scripts", "appstore_*")))]:
        script = os.path.join(root, "scripts", name)
        for number, line in enumerate(read_text(script).split("\n") if os.path.isfile(script) else [], 1):
            if PUBLIC_CALLS.search(line):
                problems.append(f"[appstore] scripts/{name}:{number}: {PUBLIC_CALLS.search(line).group(0)} – submitting, releasing and inviting are the owner's own steps in App Store Connect")
    if not os.path.exists(path):
        return problems
    steps, outside = workflow_steps(read_text(path))
    triggers = re.search(r'^on:[ \t]*(.*)\n((?:[ \t]+.*\n|\n)*)', outside + "\n", re.M)
    names = re.findall(r'^  (\w+):', triggers.group(2), re.M) if triggers else []
    if names != ["workflow_dispatch"] or triggers.group(1).strip():
        problems.append(f"[appstore] {rel}: starts by hand only (workflow_dispatch) – every run signs with the owner's account")
    if (re.findall(r'^[ \t]*permissions:[ \t]*(.*)$', outside, re.M) != [""]
            or re.findall(r'^[ \t]+([\w-]+:[ \t]*(?:write|read))[ \t]*$', outside, re.M) != ["contents: read"]):
        problems.append(f"[appstore] {rel}: permissions must be „contents: read“ and nothing else")
    if not re.search(r"^\s+if:.*github\.repository\s*==\s*'[^']+'", outside, re.M):
        problems.append(f"[appstore] {rel}: the first job needs if: github.repository == '…' – a fork has no business here")
    if SIGNING_USE.search(outside):
        problems.append(f"[appstore] {rel}: a signing secret outside of a step reaches every step")
    for number, name, _, text in steps:
        place = f"[appstore] {rel}:{number}: step „{name}“"
        if SIGNING_USE.search(text) and "source scripts/appstore_env.sh" not in text:
            problems.append(f"{place} reads a secret without scripts/appstore_env.sh – a pasted space would keep GitHub from hiding it")
        if "upload-artifact" in text and not re.search(r'^\s*path:\s*\S+/dSYMs\s*$', text, re.M):
            problems.append(f"{place} uploads something else than the dSYMs – an .ipa, an archive or a log names the account holder")
        calls = len(re.findall(r'\bxcodebuild\s+(?:archive|-exportArchive)\b|\bxcrun\s+altool\b', text))
        if calls != len(re.findall(r'>\s*build/[\w-]+\.log\s+2>&1', text)):
            problems.append(f"{place} shows the output of xcodebuild or altool – it names the account holder: „> build/….log 2>&1“ and scripts/appstore_hints.py")
    return problems


def run_checks(root=ROOT, contract=None, allow=None):
    """All problems as printable lines."""
    contract = CONTRACT if contract is None else contract
    problems = []
    for target, dirs in {"App": ["App/Sources", "Shared"], "Widgets": ["Widgets/Sources", "Shared"]}.items():
        seen = collections.defaultdict(list)
        for p in swift_files(*dirs, root=root):
            names, src = top_level_decls(p)
            for n in names:
                seen[n].append(os.path.relpath(p, root))
            if src.count("{") != src.count("}"):
                problems.append(f"[braces] {os.path.relpath(p, root)}: {{={src.count('{')} }}={src.count('}')}")
        for n, files in sorted(seen.items()):
            if len(files) > 1:
                problems.append(f"[dup:{target}] {n}: {', '.join(files)}")
        if target == "App":
            for c in contract:
                if c not in seen:
                    problems.append(f"[missing] contract type {c}")
    problems += network_problems(root, allow)
    problems += sideload_problems(root)
    problems += workflow_problems(root)
    problems += appstore_workflow_problems(root)
    problems += flavor_problems(root)
    problems += intent_text_problems(root)
    problems += beta_problems(root)
    problems += privacy_problems(root)
    return problems


def main(argv=None):
    root = ROOT
    if argv:
        root = os.path.abspath(argv[0])
    problems = run_checks(root)
    for line in problems:
        print(line)
    print(f"--- {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
