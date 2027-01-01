#!/bin/zsh
# Verify the locally built product before it can be packaged.
set -euo pipefail
cd "${0:A:h}/.."
app=.build/LynxDisplay.app
exe="$app/Contents/MacOS/LynxDisplay"
fail() { print -u2 "Security check failed — $1"; exit 1; }
codesign --verify --strict --deep "$app"
info=$(codesign -dv --verbose=3 "$app" 2>&1)
[[ "$info" == *'Identifier=app.lynxdisplay.LynxDisplay'* ]] || fail 'unexpected signing identifier'
[[ "$info" == *'runtime)'* ]] || fail 'hardened runtime missing'
entitlements=$(codesign -d --entitlements - "$app" 2>/dev/null)
[[ -z "$entitlements" ]] || fail 'review new entitlements'
[[ -z "$(find "$app" -type l -print)" ]] || fail 'unexpected symbolic link'
contents=$(cd "$app/Contents" && find . -type f | LC_ALL=C sort)
[[ "$contents" == $'./Info.plist\n./MacOS/LynxDisplay\n./Resources/Lynx.icns\n./_CodeSignature/CodeResources' ]] || fail 'unexpected bundle contents'
libs=$(otool -L "$exe" | awk 'NR > 1 { print $1 }')
[[ -n "$libs" ]] || fail 'no linked libraries found'
for lib in ${(f)libs}; do
  [[ "$lib" == /System/Library/* || "$lib" == /usr/lib/* ]] || fail "review linked library $lib"
done
if LC_ALL=C grep -aE -- '--(live-|check-menu|outside-test|test-follow|click-test|check-keys|capture)' "$exe" >/dev/null; then
  fail 'test entry point found in the release executable'
fi
# Tripwires for code review, not a general network or permissions audit.
if grep -En 'URLSession|NSURLConnection|NWConnection|import (Network|WebKit|ScreenCaptureKit)|CGDisplayCreateImage|CGWindowListCreateImage|CGEventType\.key(Down|Up)|addGlobalMonitorForEvents' Sources/LynxDisplay/*.swift; then
  fail 'review new networking, capture or global input APIs'
fi
grep -Fq 'let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue' Sources/LynxDisplay/KeyDriver.swift || fail 'review the media event mask'
echo "PASS  Signature, hardened runtime, bundle contents, links and privacy checks"
