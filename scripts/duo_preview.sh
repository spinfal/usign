#!/usr/bin/env bash
# Builds Vallum for the simulator and saves screenshots:
#   duo-*   iPhone Duo cover display (the simulator boots folded and cannot be unfolded from the CLI)
#   ipad-*  iPad, a regular x regular stand-in for the Duo inner display layout
# Fails if any screenshot is blank.
# Usage: duo_preview.sh <output dir>
set -euo pipefail

OUT="$(cd "$(dirname "${1:-duo-screenshots}")" && pwd)/$(basename "${1:-duo-screenshots}")"
mkdir -p "$OUT"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"
BLANK=0

# Newest available iOS runtime that supports the given device type identifier.
runtime_for() {
	xcrun simctl list runtimes -j | DT="$1" python3 -c '
import json, os, sys
dt = os.environ["DT"]
rts = [
    r for r in json.load(sys.stdin)["runtimes"]
    if r.get("platform") == "iOS" and r.get("isAvailable")
    and any(t.get("identifier") == dt for t in r.get("supportedDeviceTypes", []))
]
rts.sort(key=lambda r: [int(p) for p in r["version"].split(".")])
print(rts[-1]["identifier"] if rts else "")
'
}

# First device type whose name contains every given word, preferring the last listed (newest).
device_type() {
	xcrun simctl list devicetypes -j | WORDS="$*" python3 -c '
import json, os, sys
words = os.environ["WORDS"].lower().split()
types = [t for t in json.load(sys.stdin)["devicetypes"] if all(w in t["name"].lower() for w in words)]
print(types[-1]["identifier"] if types else "")
'
}

# Number of distinct byte values in the decoded PNG pixels. A blank screen has very few.
png_variety() {
	python3 - "$1" <<'PY'
import struct, sys, zlib
data = open(sys.argv[1], "rb").read()
pos = 8
idat = b""
while pos < len(data):
    length = struct.unpack(">I", data[pos:pos + 4])[0]
    kind = data[pos + 4:pos + 8]
    if kind == b"IDAT":
        idat += data[pos + 8:pos + 8 + length]
    pos += 12 + length
print(len(set(zlib.decompress(idat)[:4000000])))
PY
}

# Saves <name>.png from device $1 (optionally display $3) and flags blank images.
shoot() {
	local udid="$1" name="$2" display="${3:-}"
	if [ -n "$display" ]; then
		xcrun simctl io "$udid" screenshot --display="$display" "$OUT/$name.png" > /dev/null
	else
		xcrun simctl io "$udid" screenshot "$OUT/$name.png" > /dev/null
	fi
	local variety
	variety="$(png_variety "$OUT/$name.png")"
	echo "$name.png: $(sips -g pixelWidth -g pixelHeight "$OUT/$name.png" | tail -2 | awk '{print $2}' | paste -sd x -), $variety byte values"
	if [ "$variety" -lt 12 ]; then
		echo "BLANK: $name.png"
		BLANK=$((BLANK + 1))
	fi
}

# Launches the app on a tab (debug builds read -vallumInitialTab).
launch_tab() {
	xcrun simctl terminate "$1" "$BID" > /dev/null 2>&1 || true
	xcrun simctl launch "$1" "$BID" -vallumInitialTab "$2" > /dev/null
	sleep 8
}

boot_device() {
	local udid
	udid="$(xcrun simctl create "$1" "$2" "$3")"
	xcrun simctl boot "$udid"
	xcrun simctl bootstatus "$udid" -b > /dev/null
	xcrun simctl install "$udid" "$APP"
	echo "$udid"
}

xcrun simctl list devicetypes > "$OUT/devicetypes.txt"

xcodebuild \
	-project "$ROOT/Vallum.xcodeproj" \
	-scheme Vallum \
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

# iPhone Duo, cover display
DUO_DT="$(device_type iphone duo)"
if [ -z "$DUO_DT" ]; then
	echo "NO_DUO_SIM"
else
	DUO="$(boot_device vallum-duo "$DUO_DT" "$(runtime_for "$DUO_DT")")"
	xcrun simctl io "$DUO" enumerate > "$OUT/duo-io-enumerate.txt" 2>&1 || true
	DISPLAYS="$(xcrun simctl io "$DUO" screenshot "$T/probe.png" 2>&1 | grep -E -- "--display=[0-9]+" || true)"
	echo "duo displays:"
	echo "$DISPLAYS"
	# Smaller pixel area is the cover display.
	COVER="$(echo "$DISPLAYS" | python3 -c '
import re, sys
rows = []
for line in sys.stdin:
    m = re.search(r"--display=(\d+).*?(\d+)x(\d+)", line)
    if m:
        rows.append((int(m.group(2)) * int(m.group(3)), m.group(1)))
rows.sort()
print(rows[0][1] if rows else "")
')"
	for tab in files library settings; do
		launch_tab "$DUO" "$tab"
		shoot "$DUO" "duo-cover-$tab" "$COVER"
	done
	xcrun simctl shutdown "$DUO" || true
	xcrun simctl delete "$DUO" || true
fi

# iPad, regular x regular stand-in for the Duo inner display
# iPad model supported by the newest runtime whose name contains $1 (any iPad if none match).
pick_ipad() {
	PREFER="$1" python3 -c '
import json, os, subprocess
def simctl(kind):
    return json.loads(subprocess.check_output(["xcrun", "simctl", "list", kind, "-j"]))[kind]
prefer = os.environ["PREFER"]
rts = [r for r in simctl("runtimes") if r.get("platform") == "iOS" and r.get("isAvailable")]
rts.sort(key=lambda r: [int(p) for p in r["version"].split(".")], reverse=True)
for rt in rts:
    ipads = [t for t in rt.get("supportedDeviceTypes", []) if t.get("name", "").startswith("iPad")]
    if ipads:
        preferred = [t for t in ipads if prefer in t["name"]]
        print((preferred or ipads)[-1]["identifier"], rt["identifier"])
        break
'
}

# iPad Pro (1024 pt wide) and iPad mini (744 pt, narrower than the Duo inner display at about 951 pt)
for model in Pro mini; do
	read -r IPAD_DT IPAD_RT < <(pick_ipad "$model")
	prefix="ipad"
	[ "$model" = "mini" ] && prefix="ipadmini"
	echo "$prefix device type: $IPAD_DT on $IPAD_RT"
	IPAD="$(boot_device "vallum-$prefix" "$IPAD_DT" "$IPAD_RT")"
	for tab in files library settings; do
		launch_tab "$IPAD" "$tab"
		shoot "$IPAD" "$prefix-$tab"
	done
	xcrun simctl shutdown "$IPAD" || true
	xcrun simctl delete "$IPAD" || true
done

# Crash reports from Vallum, if any
mkdir -p "$OUT/crashes"
find "$HOME/Library/Logs/DiagnosticReports" -name "*Vallum*" -exec cp {} "$OUT/crashes/" \; 2>/dev/null || true
echo "crash reports: $(ls "$OUT/crashes" | wc -l | tr -d ' ')"

if [ "$BLANK" -ne 0 ]; then
	echo "$BLANK blank screenshot(s)"
	exit 1
fi
echo "screenshots in $OUT"
