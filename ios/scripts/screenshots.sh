#!/usr/bin/env bash
# Takes simulator screenshots of the iPhone and Apple Watch app in a few states.
# Run from ios/.
#
#   scripts/screenshots.sh --boot                       # boot the simulators early (non-blocking)
#   scripts/screenshots.sh [derived-data-path] [output-dir]
#
# Expects a Debug simulator build in the derived data folder, e.g. from
#   xcodebuild test -scheme NextSet -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build
#
# SCREENSHOTS_ONLY=iphone|watch|ipad|duo takes one device only. simctl cannot
# move the hinge of the iPhone Duo: put it into the pose in the Simulator app
# first and name the files with DUO_POSE (closed, open, table or book).
set -euo pipefail

PHONE_NAME="iPhone 17"
IPAD_NAME="iPad Pro 13-inch"
DUO_NAME="iPhone Duo"

# Available simulator matching the name (exact match preferred, newest runtime first).
find_device() {
  xcrun simctl list devices available --json | python3 -c '
import json, re, sys
prefix = sys.argv[1]
runtimes = json.load(sys.stdin)["devices"]
def version(runtime):
    return [int(x) for x in re.findall(r"\d+", runtime.split(".")[-1])]
best = None
for runtime, devices in runtimes.items():
    for device in devices:
        if device["name"].startswith(prefix):
            # Prefer an exact name match, then the newest runtime, then a booted device.
            key = (device["name"] == prefix, version(runtime), device["state"] == "Booted", device["name"])
            if best is None or key > best[0]:
                best = (key, device["udid"], device["name"], runtime)
if not best:
    sys.exit(1)
print(best[1])
sys.stderr.write("%s (%s)\n" % (best[2], best[3].split(".")[-1]))
' "$1"
}

# The Ultra's 422 × 514 screenshots are a size App Store Connect accepts.
find_watch() {
  find_device "Apple Watch Ultra" || find_device "Apple Watch Series" || find_device "Apple Watch"
}

# Waits for a simulator to finish booting, giving up after the given seconds.
wait_for_boot() {
  local device=$1 limit=$2
  xcrun simctl boot "$device" 2>/dev/null || true
  xcrun simctl bootstatus "$device" -b >/dev/null 2>&1 &
  local pid=$!
  for ((i = 0; i < limit; i++)); do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid"
      return $?
    fi
    sleep 1
  done
  kill "$pid" 2>/dev/null || true
  echo "Simulator $device did not boot within ${limit}s" >&2
  return 1
}

if [[ "${1:-}" == "--boot" ]]; then
  for device in "$(find_device "$PHONE_NAME")" "$(find_watch)"; do
    [[ -n "$device" ]] && xcrun simctl boot "$device" 2>/dev/null || true
  done
  exit 0
fi

DERIVED=${1:-build}
OUT=${2:-screenshots}
# Which devices to capture: all (iPhone and watch), iphone, watch, ipad or duo.
ONLY=${SCREENSHOTS_ONLY:-all}
PHONE_APP="$DERIVED/Build/Products/Debug-iphonesimulator/NextSet.app"
WATCH_APP="$DERIVED/Build/Products/Debug-watchsimulator/NextSetWatch.app"
mkdir -p "$OUT"

bundle_id() { /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$1/Info.plist"; }

# shoot <device> <bundle-id> <file> <launch arguments…>
# SETTLE (seconds) gives the app time to launch before the screenshot.
shoot() {
  local device=$1 bundle=$2 file=$3
  shift 3
  xcrun simctl terminate "$device" "$bundle" >/dev/null 2>&1 || true
  xcrun simctl launch "$device" "$bundle" "$@" >/dev/null
  sleep "${SETTLE:-5}"
  xcrun simctl io "$device" screenshot ${DISPLAY_ID:+--display="$DISPLAY_ID"} "$file" >/dev/null
  echo "  $file"
}

# Launch arguments for a rest that is in its last seconds when the screenshot
# is taken: about 6 s left, inside the demo's 10 s countdown even when the
# launch or the screenshot takes a few seconds longer.
countdown() {
  echo -demo countdown -demoEnd $(($(date +%s) + ${SETTLE:-5} + 6))
}

# store_shots <device> <prefix>: the App Store set, in English and German.
store_shots() {
  local device=$1 prefix=$2 bundle language
  xcrun simctl status_bar "$device" override --time "9:41" --batteryState charged --batteryLevel 100 \
    --cellularMode active --cellularBars 4 --wifiBars 3 || true
  xcrun simctl install "$device" "$PHONE_APP"
  bundle=$(bundle_id "$PHONE_APP")
  for language in en de; do
    local arguments=(-AppleLanguages "($language)" -AppleLocale "$([[ $language == de ]] && echo de_DE || echo en_US)")
    xcrun simctl ui "$device" appearance light
    for state in idle running finished; do
      shoot "$device" "$bundle" "$OUT/$prefix-$language-$state.png" -demo "$state" "${arguments[@]}"
    done
    shoot "$device" "$bundle" "$OUT/$prefix-$language-countdown.png" $(countdown) "${arguments[@]}"
    xcrun simctl ui "$device" appearance dark
    shoot "$device" "$bundle" "$OUT/$prefix-$language-running-dark.png" -demo running "${arguments[@]}"
  done
  xcrun simctl ui "$device" appearance light
}

if [[ "$ONLY" == "ipad" ]]; then
  IPAD=${DEVICE:-$(find_device "$IPAD_NAME")}
  wait_for_boot "$IPAD" 420
  store_shots "$IPAD" ipad
  exit 0
fi

if [[ "$ONLY" == "duo" ]]; then
  DUO=${DEVICE:-$(find_device "$DUO_NAME")}
  wait_for_boot "$DUO" 420
  POSE=${DUO_POSE:-closed}
  # The outer display is screen 1, the inner one screen 3.
  DISPLAY_ID=$([[ $POSE == closed ]] && echo 1 || echo 3)
  store_shots "$DUO" "duo-$POSE"
  exit 0
fi

if [[ "$ONLY" != "watch" ]]; then
PHONE=$(find_device "$PHONE_NAME")
wait_for_boot "$PHONE" 420
xcrun simctl status_bar "$PHONE" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$PHONE" "$PHONE_APP"
PHONE_BUNDLE=$(bundle_id "$PHONE_APP")
echo "iPhone screenshots:"
xcrun simctl ui "$PHONE" appearance light
for state in idle running finished settings; do
  shoot "$PHONE" "$PHONE_BUNDLE" "$OUT/iphone-$state.png" -demo "$state"
done
shoot "$PHONE" "$PHONE_BUNDLE" "$OUT/iphone-countdown.png" $(countdown)
shoot "$PHONE" "$PHONE_BUNDLE" "$OUT/iphone-countdown-de.png" $(countdown) -AppleLanguages "(de)" -AppleLocale de_DE
xcrun simctl ui "$PHONE" appearance dark
for state in running settings; do
  shoot "$PHONE" "$PHONE_BUNDLE" "$OUT/iphone-$state-dark.png" -demo "$state"
done
fi

if [[ "$ONLY" == "iphone" ]]; then
  exit 0
fi

# Give the watch simulator the machine to itself (the tests leave the iPhone booted).
xcrun simctl shutdown "${PHONE:-$(find_device "$PHONE_NAME" 2>/dev/null || true)}" >/dev/null 2>&1 || true

# watch_shoot <file> <launch arguments…>: like shoot, but takes the screenshot
# again while the watch still shows its launch screen (a nearly black image,
# far smaller as PNG than any app screen).
watch_shoot() {
  local file=$1
  shift
  SETTLE=15 shoot "$WATCH" "$WATCH_BUNDLE" "$file" "$@"
  for _ in 1 2 3; do
    (($(wc -c <"$file") > 30000)) && return 0
    echo "  still launching, trying again in 20 s"
    sleep 20
    xcrun simctl io "$WATCH" screenshot "$file" >/dev/null
  done
  echo "  $file still shows the launch screen. Recent log of the app:"
  xcrun simctl spawn "$WATCH" log show --last 3m --style compact \
    --predicate 'process == "NextSetWatch"' 2>/dev/null | tail -60 || true
}

if WATCH=$(find_watch) && wait_for_boot "$WATCH" 420; then
  xcrun simctl install "$WATCH" "$WATCH_APP"
  WATCH_BUNDLE=$(bundle_id "$WATCH_APP")
  echo "Apple Watch screenshots:"
  for state in idle running finished keep; do
    watch_shoot "$OUT/watch-$state.png" -demo "$state"
  done
  # No second tries here: the last seconds would be over by then.
  SETTLE=15 shoot "$WATCH" "$WATCH_BUNDLE" "$OUT/watch-countdown.png" $(SETTLE=15 countdown)
  # German, for the German App Store page.
  GERMAN=(-AppleLanguages "(de)" -AppleLocale de_DE)
  for state in idle running finished; do
    watch_shoot "$OUT/watch-$state-de.png" -demo "$state" "${GERMAN[@]}"
  done
  SETTLE=15 shoot "$WATCH" "$WATCH_BUNDLE" "$OUT/watch-countdown-de.png" $(SETTLE=15 countdown) "${GERMAN[@]}"
else
  echo "Skipping Apple Watch screenshots"
fi
