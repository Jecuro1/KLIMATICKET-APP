#!/usr/bin/env python3
"""Writes the ExportOptions.plist for `xcodebuild -exportArchive` of an App Store build (docs/APP_STORE_PLAN.md, T7).

  appstore_export_options.py --out FILE --destination export|upload --team ID --profile BUNDLE_ID=NAME … [--internal-only]

export writes an .ipa to look at, upload sends the same archive to App Store Connect. --internal-only: the build can never be given to
external testers or submitted for review (variant intern). The keys are described in `xcodebuild -help`."""
import argparse
import os
import plistlib
import sys


def options(destination, team, profiles, internal_only):
    return {
        "method": "app-store-connect",
        "destination": destination,
        "teamID": team,
        "signingStyle": "manual",
        "signingCertificate": "Apple Distribution",
        "provisioningProfiles": profiles,
        # The build number is ours (asc_api.py next-build); Xcode would otherwise pick another one while it uploads.
        "manageAppVersionAndBuildNumber": False,
        "uploadSymbols": True,
        "testFlightInternalTestingOnly": internal_only,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True)
    parser.add_argument("--destination", choices=("export", "upload"), required=True)
    parser.add_argument("--team", required=True)
    parser.add_argument("--profile", action="append", required=True, metavar="BUNDLE_ID=NAME")
    parser.add_argument("--internal-only", action="store_true")
    args = parser.parse_args(argv)
    profiles = {}
    for pair in args.profile:
        bundle_id, separator, name = pair.partition("=")
        if not separator or not bundle_id or not name.strip():
            parser.error("--profile needs BUNDLE_ID=NAME")
        profiles[bundle_id] = name
    fd = os.open(args.out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)   # it names the team
    with os.fdopen(fd, "wb") as f:
        plistlib.dump(options(args.destination, args.team, profiles, args.internal_only), f)
    return 0


if __name__ == "__main__":
    sys.exit(main())
