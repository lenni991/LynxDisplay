#!/bin/zsh
# Explicit opt-in only. This script submits a Developer ID signed app to Apple.
set -eu
set -o pipefail
cd "${0:A:h}/.."
if [[ ${1:-} != --notarize || ${DEVELOPER_ID:-} != 'Developer ID Application: '* || -z ${NOTARY_PROFILE:-} ]]; then
  echo 'Set DEVELOPER_ID and NOTARY_PROFILE, then run Scripts/release.sh --notarize.' >&2
  exit 2
fi
if ! security find-identity -v -p codesigning | grep -F "\"$DEVELOPER_ID\"" >/dev/null; then
  echo 'No matching Developer ID signing identity in the current keychain.' >&2
  exit 2
fi
./test.sh
./Scripts/test-ui.sh
./build.sh
app=.build/LynxDisplay.app
codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
stage=$(mktemp -d "$PWD/.build/release.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto -c -k --keepParent "$app" "$stage/submit.zip"
xcrun notarytool submit "$stage/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute -vv "$app"
codesign --verify --strict --deep "$app"
file="LynxDisplay-$version-arm64.zip"
ditto -c -k --keepParent "$app" "$stage/$file"
mkdir -p dist
mv "$stage/$file" dist/
(cd dist && shasum -a 256 "$file" > "$file.sha256")
echo "Release ready in dist/$file"
