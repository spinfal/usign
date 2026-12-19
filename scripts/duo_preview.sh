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

RT="$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
rts = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
rts.sort(key=lambda r: [int(p) for p in r["version"].split(".")])
print(rts[-1]["identifier"] if rts else "")
')"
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

shoot() {
	xcrun simctl io "$UDID" screenshot "$OUT/$1.png" > /dev/null
	sips -g pixelWidth -g pixelHeight "$OUT/$1.png" | tail -2
}

xcrun simctl launch "$UDID" "$BID"
sleep 10
shoot launch

xcrun simctl shutdown "$UDID" || true
xcrun simctl delete "$UDID" || true
echo "screenshots in $OUT"
