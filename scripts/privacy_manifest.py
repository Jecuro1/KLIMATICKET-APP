#!/usr/bin/env python3
"""The app's privacy manifests (App/Resources and Widgets/Resources/PrivacyInfo.xcprivacy) against Apple's rules and against what the
code and the finished binaries really use. Used by scripts/check_integration.py (source) and scripts/check_appstore_build.py (built app).

Source: Apple's pages "NSPrivacyAccessedAPIType", "NSPrivacyAccessedAPITypeReasons", "NSPrivacyCollectedDataTypes", "Describing use of
required reason API" and TN3181 "Debugging an invalid privacy manifest", read on 2026-12-25. Without a reason for an API on the list App
Store Connect refuses the upload (ITMS-91053), with a key or value it does not know as well (ITMS-91056).

What the app declares, and why:
  UserDefaults   CA92.1  the app's and the extension's own settings
                 1C8F.1  the App Group: widgets, Look & Feel, queued Fahrten (Shared/AppGroup.swift)
  FileTimestamp  C617.1  files in the app's own container: diagnostics older than 30 days are deleted (DiagnosticsStore), a backup copied
                         into Documents/Sicherungen is listed by its date (DataHubFolder)
Nothing else is on the list: elapsed times come from CACurrentMediaTime, and the free disk space is not read.

NSPrivacyCollectedDataTypes is empty because the first store version has no account and no live data: nothing leaves the iPhone. Before a
version with one of them is submitted it needs entries (each with Linked, Tracking = false and the purpose AppFunctionality):
  accounts   NSPrivacyCollectedDataTypeEmailAddress, …Name, …UserID, …PurchaseHistory (tickets), …OtherUserContent (Fahrten),
             …CoarseLocation (stops), all linked to the person
  live data  NSPrivacyCollectedDataTypeCoarseLocation, not linked (the position rounded to about 100 m that goes to the ÖBB)"""
import plistlib
import re

MANIFEST = "PrivacyInfo.xcprivacy"

FILE_TIMESTAMP = "NSPrivacyAccessedAPICategoryFileTimestamp"
BOOT_TIME = "NSPrivacyAccessedAPICategorySystemBootTime"
DISK_SPACE = "NSPrivacyAccessedAPICategoryDiskSpace"
KEYBOARDS = "NSPrivacyAccessedAPICategoryActiveKeyboards"
USER_DEFAULTS = "NSPrivacyAccessedAPICategoryUserDefaults"

# {category: reasons Apple accepts for it}, and the reasons only a third-party SDK may give.
REASONS = {
    FILE_TIMESTAMP: ("DDA9.1", "C617.1", "3B52.1", "0A2A.1"),
    BOOT_TIME: ("35F9.1", "8FFB.1", "3D61.1"),
    DISK_SPACE: ("85F4.1", "E174.1", "7D9E.1", "B728.1"),
    KEYBOARDS: ("3EC4.1", "54BD.1"),
    USER_DEFAULTS: ("CA92.1", "1C8F.1", "C56D.1", "AC6B.1"),
}
SDK_ONLY = ("0A2A.1", "C56D.1")

# The APIs of each category as they are written in Swift …
IN_SOURCE = {
    FILE_TIMESTAMP: re.compile(r"\.(?:creationDate|modificationDate|contentModificationDate|contentModificationDateKey|creationDateKey)\b"
                               r"|\bfile(?:Modification|Creation)Date\b|\b(?:f?getattrlist(?:at|bulk)?)\s*\("
                               r"|\b(?:stat|fstat|lstat|fstatat)\s*\([^()\n]*&|=\s*stat\(\s*\)"),   # not our own `stat(label: …)` views
    BOOT_TIME: re.compile(r"\bsystemUptime\b|\bmach_absolute_time\b"),
    DISK_SPACE: re.compile(r"\bvolumeAvailableCapacity\w*|\bvolumeTotalCapacity\w*|\.systemFreeSize\b|\.systemSize\b"
                           r"|\bf?stat(?:fs|vfs)\s*\("),
    KEYBOARDS: re.compile(r"\bactiveInputModes\b"),
    USER_DEFAULTS: re.compile(r"\bUserDefaults\b|@AppStorage\b"),
}
# … and as they stand in a binary: an imported symbol or an Objective-C selector, NUL-terminated.
IN_BINARY = {
    FILE_TIMESTAMP: ("_NSFileCreationDate", "_NSFileModificationDate", "_NSURLContentModificationDateKey", "_NSURLCreationDateKey",
                     "_stat", "_fstat", "_lstat", "_fstatat", "_getattrlist", "_getattrlistbulk", "_fgetattrlist", "_getattrlistat",
                     "fileModificationDate", "fileCreationDate"),
    BOOT_TIME: ("_mach_absolute_time", "systemUptime"),
    DISK_SPACE: ("_NSURLVolumeAvailableCapacityKey", "_NSURLVolumeAvailableCapacityForImportantUsageKey",
                 "_NSURLVolumeAvailableCapacityForOpportunisticUsageKey", "_NSURLVolumeTotalCapacityKey", "_NSFileSystemFreeSize",
                 "_NSFileSystemSize", "_statfs", "_statvfs", "_fstatfs", "_fstatvfs"),
    KEYBOARDS: ("activeInputModes",),
    USER_DEFAULTS: ("_OBJC_CLASS_$_NSUserDefaults",),
}

# `dictionaryRepresentation()` hands over every domain, the system's global one included. No reason covers reading that (CA92.1 "does not
# permit reading information that was written by other apps or the system"): `persistentDomain(forName:)` returns the app's own values.
READS_THE_SYSTEMS_DEFAULTS = re.compile(r"\bdictionaryRepresentation\b")

TOP_LEVEL = {"NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes", "NSPrivacyAccessedAPITypes"}
DATA_TYPES = {"NSPrivacyCollectedDataType" + name for name in (
    "Name EmailAddress PhoneNumber PhysicalAddress OtherUserContactInfo Health Fitness PaymentInfo CreditInfo OtherFinancialInfo "
    "PreciseLocation CoarseLocation SensitiveInfo Contacts EmailsOrTextMessages PhotosorVideos AudioData GameplayContent CustomerSupport "
    "OtherUserContent BrowsingHistory SearchHistory UserID DeviceID PurchaseHistory ProductInteraction AdvertisingData OtherUsageData "
    "CrashData PerformanceData OtherDiagnosticData EnvironmentScanning Hands Head OtherDataTypes").split()}
PURPOSES = {"NSPrivacyCollectedDataTypePurpose" + name for name in (
    "ThirdPartyAdvertising DeveloperAdvertising Analytics ProductPersonalization AppFunctionality Other").split()}


def short(category):
    return category.replace("NSPrivacyAccessedAPICategory", "")


def declared(manifest):
    """{category: [reasons]} of a manifest."""
    entries = manifest.get("NSPrivacyAccessedAPITypes") or []
    return {entry.get("NSPrivacyAccessedAPIType"): list(entry.get("NSPrivacyAccessedAPITypeReasons") or [])
            for entry in entries if isinstance(entry, dict)}


def format_problems(manifest):
    """What App Store Connect would call invalid, and tracking, which this app does not do."""
    if not isinstance(manifest, dict):
        return ["kein Dictionary"]
    problems = [f"unbekannter Schlüssel {key}" for key in sorted(set(manifest) - TOP_LEVEL)]
    if manifest.get("NSPrivacyTracking") is not False:
        problems.append("NSPrivacyTracking muss false sein – die App trackt nicht")
    if "NSPrivacyTrackingDomains" in manifest:
        problems.append("NSPrivacyTrackingDomains gehört ohne Tracking nicht hinein (TN3181)")

    types = manifest.get("NSPrivacyAccessedAPITypes")
    if not isinstance(types, list) or not types:
        problems.append("NSPrivacyAccessedAPITypes muss eine nicht leere Liste sein")
        types = []
    seen = set()
    for entry in types:
        if not isinstance(entry, dict) or set(entry) != {"NSPrivacyAccessedAPIType", "NSPrivacyAccessedAPITypeReasons"}:
            problems.append(f"ein Eintrag in NSPrivacyAccessedAPITypes braucht genau Type und TypeReasons: {entry}")
            continue
        category, reasons = entry["NSPrivacyAccessedAPIType"], entry["NSPrivacyAccessedAPITypeReasons"]
        if category not in REASONS:
            problems.append(f"unbekannte Kategorie {category}")
            continue
        if category in seen:
            problems.append(f"{short(category)} steht zweimal da")
        seen.add(category)
        if not isinstance(reasons, list) or not reasons:
            problems.append(f"{short(category)} braucht mindestens einen Grund")
            continue
        for reason in reasons:
            if reason not in REASONS[category]:
                problems.append(f"{reason} ist kein Grund für {short(category)} (möglich: {', '.join(REASONS[category])})")
            elif reason in SDK_ONLY:
                problems.append(f"{reason} dürfen nur SDKs von Dritten angeben")

    collected = manifest.get("NSPrivacyCollectedDataTypes")
    if not isinstance(collected, list):
        problems.append("NSPrivacyCollectedDataTypes muss eine Liste sein (leer: es wird nichts erhoben)")
        collected = []
    keys = {"NSPrivacyCollectedDataType", "NSPrivacyCollectedDataTypeLinked", "NSPrivacyCollectedDataTypeTracking", "NSPrivacyCollectedDataTypePurposes"}
    for entry in collected:
        if not isinstance(entry, dict) or set(entry) != keys:
            problems.append(f"ein Eintrag in NSPrivacyCollectedDataTypes braucht Type, Linked, Tracking und Purposes: {entry}")
            continue
        name = entry["NSPrivacyCollectedDataType"]
        if name not in DATA_TYPES:
            problems.append(f"unbekannte Datenart {name}")
        if not isinstance(entry["NSPrivacyCollectedDataTypeLinked"], bool):
            problems.append(f"{name}: Linked muss true oder false sein")
        if entry["NSPrivacyCollectedDataTypeTracking"] is not False:
            problems.append(f"{name}: Tracking muss false sein")
        purposes = entry["NSPrivacyCollectedDataTypePurposes"]
        if not isinstance(purposes, list) or not purposes or not set(purposes) <= PURPOSES:
            problems.append(f"{name}: Purposes nennt keinen gültigen Zweck")
    return problems


def missing_reasons(manifest, used):
    """`used`: {category: where it is used, as text}. An API without a reason stops the upload."""
    have = declared(manifest)
    return [f"{short(category)} fehlt im Manifest, benutzt in {where}" for category, where in sorted(used.items()) if category not in have]


def unused_reasons(manifest, used):
    """Apple asks to remove the entry of an API the app does not use (TN3181), but does not refuse it."""
    return [f"{short(category)} steht im Manifest, wird aber nicht benutzt"
            for category in sorted(set(declared(manifest)) & set(REASONS)) if category not in used]


def used_in_source(code):
    """{category: the first match} for Swift code whose comments and strings are blanked out (check_integration.code_only)."""
    found = {}
    for category, pattern in IN_SOURCE.items():
        match = pattern.search(code)
        if match:
            found[category] = match
    return found


def used_in_binary(data):
    """{category: [symbols]} of a Mach-O binary: exact names between NUL bytes, as the list of imports (which stays in a stripped archive)
    and the list of selectors hold them."""
    found = {}
    for category, names in IN_BINARY.items():
        hits = [name for name in names if b"\0" + name.encode("ascii") + b"\0" in data]
        if hits:
            found[category] = [name.replace("_OBJC_CLASS_$_", "").lstrip("_") for name in hits]
    return found


def load(path):
    with open(path, "rb") as f:
        return plistlib.load(f)


def describe(manifest):
    """„UserDefaults CA92.1 1C8F.1, FileTimestamp C617.1; erhobene Daten: keine“"""
    apis = ", ".join(" ".join([short(category), *reasons]) for category, reasons in declared(manifest).items())
    data = ", ".join(entry.get("NSPrivacyCollectedDataType", "?").replace("NSPrivacyCollectedDataType", "")
                     for entry in manifest.get("NSPrivacyCollectedDataTypes") or [])
    return f"{apis}; erhobene Daten: {data or 'keine'}"
