#!/usr/bin/env bash
# Builds usign for the simulator, boots an iPhone Duo simulator and saves screenshots.
# Usage: duo_preview.sh <output dir>
# Prints NO_DUO_SIM and exits 0 when the installed Xcode has no iPhone Duo simulator.
set -euo pipefail

OUT="$(cd "$(dirname "${1:-duo-screenshots}")" && pwd)/$(basename "${1:-duo-screenshots}")"
mkdir -p "$OUT"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"

echo "== iPhone Duo device types"
xcrun simctl list devicetypes > "$OUT/devicetypes.txt"
grep -i duo "$OUT/devicetypes.txt" || true

echo "== fold or posture commands"
xcrun simctl help > "$OUT/simctl-help.txt" 2>&1 || true
grep -i -E "fold|posture|hinge" "$OUT/simctl-help.txt" || true
xcrun simctl help ui > "$OUT/simctl-help-ui.txt" 2>&1 || true
xcrun simctl help io > "$OUT/simctl-help-io.txt" 2>&1 || true
cat "$OUT/simctl-help-ui.txt"

DT="$(xcrun simctl list devicetypes -j | python3 -c '
import json, sys
types = json.load(sys.stdin)["devicetypes"]
duo = [t["identifier"] for t in types if "duo" in t["name"].lower()]
print(duo[0] if duo else "")
')"
if [ -z "$DT" ]; then
	echo "NO_DUO_SIM"
	exit 0
fi
echo "device type: $DT"

# Pick the newest iOS runtime that lists the Duo as a supported device type.
RT="$(xcrun simctl list runtimes -j | DT="$DT" python3 -c '
import json, os, sys
dt = os.environ["DT"]
rts = [
    r for r in json.load(sys.stdin)["runtimes"]
    if r.get("platform") == "iOS" and r.get("isAvailable")
    and any(t.get("identifier") == dt for t in r.get("supportedDeviceTypes", []))
]
rts.sort(key=lambda r: [int(p) for p in r["version"].split(".")])
print(rts[-1]["identifier"] if rts else "")
')"
if [ -z "$RT" ]; then
	echo "NO_DUO_RUNTIME"
	exit 1
fi
echo "runtime: $RT"

xcodebuild \
	-project "$ROOT/Ksign.xcodeproj" \
	-scheme Ksign \
	-configuration Debug \
	-sdk iphonesimulator \
	-destination "generic/platform=iOS Simulator" \
	-derivedDataPath "$T" \
	-skipPackagePluginValidation \
	CODE_SIGNING_ALLOWED=NO \
	build > "$OUT/xcodebuild.log" 2>&1 || { tail -40 "$OUT/xcodebuild.log"; exit 1; }

APP="$(find "$T/Build/Products" -maxdepth 2 -name "*.app" -type d | head -1)"
BID="$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")"
echo "app: $APP ($BID)"

UDID="$(xcrun simctl create usign-duo "$DT" "$RT")"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b > /dev/null
xcrun simctl install "$UDID" "$APP"

# The Duo has two displays. simctl lists them when no --display is given.
DISPLAYS="$(xcrun simctl io "$UDID" screenshot "$T/probe.png" 2>&1 | grep -E -- "--display=[0-9]+" || true)"
echo "displays:"
echo "$DISPLAYS"
if [ -z "$DISPLAYS" ]; then
	echo "NO_DUAL_DISPLAY"
	exit 1
fi

# Larger pixel area is the inner display, smaller is the cover display.
read -r INNER COVER < <(echo "$DISPLAYS" | python3 -c '
import re, sys
rows = []
for line in sys.stdin:
    m = re.search(r"--display=(\d+).*?(\d+)x(\d+)", line)
    if m:
        rows.append((int(m.group(2)) * int(m.group(3)), m.group(1)))
rows.sort(reverse=True)
print(rows[0][1], rows[1][1])
')
echo "inner display: $INNER, cover display: $COVER"

# Saves <name>.png from the given display.
shoot() {
	xcrun simctl io "$UDID" screenshot --display="$2" "$OUT/$1.png" > /dev/null || return 0
	echo "$1.png: $(sips -g pixelWidth -g pixelHeight "$OUT/$1.png" | tail -2 | awk '{print $2}' | paste -sd x -)"
}

# simctl has no fold command, so try the Simulator app's Device menu.
open -a Simulator --args -CurrentDeviceUDID "$UDID" || true
sleep 15
MENU="$(osascript -e 'tell application "System Events" to tell process "Simulator" to get name of every menu item of menu "Device" of menu bar 1' 2>&1 || true)"
echo "Device menu: $MENU"

# Clicks the first Device menu item whose name contains the given word.
device_menu() {
	osascript -e "tell application \"System Events\" to tell process \"Simulator\" to click (first menu item of menu \"Device\" of menu bar 1 whose name contains \"$1\")" 2>&1 || true
	sleep 6
}

# Launches the app on a tab (debug builds read -usignInitialTab).
launch_tab() {
	xcrun simctl terminate "$UDID" "$BID" > /dev/null 2>&1 || true
	xcrun simctl launch "$UDID" "$BID" -usignInitialTab "$1" > /dev/null || true
	sleep 8
}

launch_tab files
shoot folded-files "$COVER"

# Experiment 1: power on the inner display, leave the cover on
xcrun simctl io "$UDID" screenConfig --display="$INNER" power on || true
sleep 6
shoot exp1-inner "$INNER"
shoot exp1-cover "$COVER"

# Experiment 2: Device menu unfold
echo "unfold: $(device_menu Unfold)"
shoot exp2-inner "$INNER"
shoot exp2-cover "$COVER"

for tab in library settings; do
	launch_tab "$tab"
	shoot "unfolded-$tab" "$INNER"
done

# Live fold and unfold with Library open
launch_tab library
echo "fold: $(device_menu Fold)"
shoot folded-library "$COVER"
echo "unfold: $(device_menu Unfold)"
shoot refolded-library "$INNER"

xcrun simctl shutdown "$UDID" || true
xcrun simctl delete "$UDID" || true
echo "screenshots in $OUT"
