#!/usr/bin/env bash
# Usage: store_screenshots.sh <path/to/App.app> <outdir>
# The pictures of the App Store page (docs/APP_STORE.md): every scene of SCENES once, in both sizes App Store Connect takes for an app that
# runs on iPhone only, as JPEG (no alpha channel) with the numbers in the order they belong on the page.
#   iphone-6.3  1206 × 2622  iPhone with Dynamic Island (medium display) – at least one of these is required
#   iphone-6.9  1320 × 2868  iPhone with Dynamic Island (large display)  – without it App Store Connect asks for the older large one
# (developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications, December 2026)
# The app is a Debug simulator build of the variant store: only Debug builds have the scenes, and the pictures must show what is reviewed.
# Demo year, light, German, 9:41, full battery. No picture of the ticket card, the logos or a coat of arms: the store page must not look
# like the official app. Started by store-check.yml with „screens“ = store.
set -euo pipefail
APP="$1"; OUT="$2"
BUNDLE_ID="${BUNDLE_ID:-com.knitelarlberg.klimabilanz}"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# scene (RootView.swift › ScreenshotRouter) = name of the picture. The first three stand in the search results.
SCENES="${SCENES:-dashboard=uebersicht addTrip=fahrt-erfassen stats=statistik tripDetail=fahrt trips=fahrten widgets=widgets siriAnswer=siri}"

# GitHub's Intel Mac (macos-26-intel) is slower: more time until a screen is complete.
SLOW=1; if [ "$(uname -m)" = "x86_64" ]; then SLOW=3; fi

shoot() {   # <folder> <simulator> <width> <height>
  local folder="$1" name="$2" width="$3" height="$4" udid number=0 entry scene file size
  udid=$(KB_SIM_NAME="$name" python3 scripts/pick_simulator.py)
  mkdir -p "$OUT/$folder"
  xcrun simctl bootstatus "$udid" -b >/dev/null   # -b starts it first
  # German maps and system parts; read when the device starts.
  xcrun simctl spawn "$udid" defaults write -g AppleLanguages -array de-AT
  xcrun simctl spawn "$udid" defaults write -g AppleLocale -string de_AT
  xcrun simctl shutdown "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl ui "$udid" appearance light
  xcrun simctl status_bar "$udid" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState discharged --batteryLevel 100
  xcrun simctl install "$udid" "$APP"
  xcrun simctl privacy "$udid" grant location "$BUNDLE_ID" 2>/dev/null || true
  export SIMCTL_CHILD_TZ="Europe/Vienna"
  # The first launch after a start of the device is slow, and system banners show up with it.
  xcrun simctl launch "$udid" "$BUNDLE_ID" -KBScreenshot dashboard -KBDemo YES >/dev/null
  sleep "${WARM_UP:-$((25 * SLOW))}"
  for entry in $SCENES; do
    scene="${entry%%=*}"
    number=$((number + 1))
    file="$OUT/$folder/$(printf '%02d' "$number")-${entry#*=}.jpg"
    xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl launch "$udid" "$BUNDLE_ID" -KBScreenshot "$scene" -KBDemo YES >/dev/null
    sleep "${SHOT_DELAY:-$((8 * SLOW))}"
    case "$scene" in map*|tripDetail*|stopDetail*) sleep "${MAP_TILE_DELAY:-$((6 * SLOW))}" ;; esac   # map tiles come over the network
    xcrun simctl io "$udid" screenshot --type=png --mask=ignored build/store-shot.png >/dev/null 2>&1
    sips -s format jpeg -s formatOptions 95 build/store-shot.png --out "$file" >/dev/null
    size="$(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixel/ {print $2}' | paste -sd x -)"
    if [ "$size" != "${width}x${height}" ]; then
      echo "::error title=Falsche Bildgröße::$folder/$(basename "$file") hat $size, App Store Connect will ${width}x${height}"
      exit 1
    fi
    echo "$folder/$(basename "$file") $size"
  done
  xcrun simctl shutdown "$udid" 2>/dev/null || true
}

mkdir -p build
shoot iphone-6.3 "iPhone 17 Pro" 1206 2622
shoot iphone-6.9 "iPhone 17 Pro Max" 1320 2868
rm -f build/store-shot.png
