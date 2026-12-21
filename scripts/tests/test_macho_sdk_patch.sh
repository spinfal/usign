#!/usr/bin/env bash
# Tests LCPatchMachOSDKVersion against thin, FAT, version-min and no-version binaries.
# Needs macOS with Xcode (clang, lipo, vtool, otool).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
FAILS=0

pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; FAILS=$((FAILS + 1)); }

clang -fobjc-arc -fmodules -framework Foundation \
	-I "$ROOT/Vallum/Utilities/MachO" \
	"$ROOT/Vallum/Utilities/MachO/MachOUtils.m" \
	"$ROOT/scripts/tests/macho_patch_cli.m" \
	-o "$T/patch"

echo 'int main(void) { return 0; }' > "$T/main.c"
build() { xcrun --sdk iphoneos clang -isysroot "$SDK" -arch "$1" -target "$1-apple-ios15.0" "$T/main.c" -o "$2"; }

build arm64 "$T/thin"
build arm64 "$T/fat_a"
build arm64e "$T/fat_e"
lipo -create "$T/fat_a" "$T/fat_e" -output "$T/fat"
cp "$T/thin" "$T/vmin_src"
vtool -set-version-min ios 11.0 15.0 -replace -output "$T/vmin" "$T/vmin_src"
cp "$T/thin" "$T/none_src"
vtool -remove-build-version ios -output "$T/none" "$T/none_src"

# thin: LC_BUILD_VERSION sdk becomes 27.1
"$T/patch" "$T/thin" 1B0100
if vtool -show-build "$T/thin" | grep -qE "sdk 27\.1$"; then pass "thin sdk 27.1"; else fail "thin sdk 27.1"; fi

# fat: every slice patched
"$T/patch" "$T/fat" 1B0100
for arch in arm64 arm64e; do
	if vtool -arch "$arch" -show-build "$T/fat" | grep -qE "sdk 27\.1$"; then pass "fat $arch sdk 27.1"; else fail "fat $arch sdk 27.1"; fi
done

# version-min only: LC_VERSION_MIN_IPHONEOS sdk becomes 27.1
"$T/patch" "$T/vmin" 1B0100
if otool -l "$T/vmin" | grep -A3 LC_VERSION_MIN_IPHONEOS | grep -qE "sdk 27\.1$"; then pass "vmin sdk 27.1"; else fail "vmin sdk 27.1"; fi

# no version command: file untouched and reported
before="$(shasum "$T/none" | cut -d' ' -f1)"
out="$("$T/patch" "$T/none" 1B0100)"
after="$(shasum "$T/none" | cut -d' ' -f1)"
if echo "$out" | grep -q "no version command found"; then pass "none reported"; else fail "none reported: $out"; fi
if [ "$before" = "$after" ]; then pass "none untouched"; else fail "none untouched"; fi

# every patched file still has a readable header
for f in thin fat vmin; do
	if otool -h "$T/$f" > /dev/null; then pass "$f header readable"; else fail "$f header readable"; fi
done

if [ "$FAILS" -ne 0 ]; then
	echo "$FAILS test(s) failed"
	exit 1
fi
echo "All Mach-O patch tests passed"
