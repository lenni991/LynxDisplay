#!/bin/zsh
set -eu
cd "${0:A:h}"
if [[ "$(uname -m)" != arm64 ]]; then
  echo "LynxDisplay requires an Apple silicon Mac and native arm64 build tools." >&2
  exit 1
fi
sdk=$(xcrun --sdk macosx --show-sdk-version)
if (( ${sdk%%.*} < 26 )); then
  echo "Update the Command Line Tools or Xcode to provide macOS SDK 26 or later." >&2
  exit 1
fi
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/product.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
bundle="$stage/LynxDisplay.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$stage/.build/Lynx.iconset"
plutil -lint Assets/Info.plist
cp Assets/Info.plist "$bundle/Contents/Info.plist"
swiftc Sources/LynxDisplay/Brand.swift Scripts/Icons.swift -o "$stage/icons"
(cd "$stage" && ./icons && iconutil -c icns .build/Lynx.iconset -o "$bundle/Contents/Resources/Lynx.icns")
swiftc -O -whole-module-optimization -swift-version 5 -target arm64-apple-macosx14.0 Sources/LynxDisplay/*.swift -o "$bundle/Contents/MacOS/LynxDisplay"
signing=(--sign -)
if [[ -n "${DEVELOPER_ID:-}" ]]; then
  signing=(--sign "$DEVELOPER_ID" --timestamp)
fi
codesign --force --options runtime "${signing[@]}" --identifier app.lynxdisplay.LynxDisplay "$bundle"
codesign --verify --deep --strict "$bundle"
if [[ -e .build/LynxDisplay.app ]]; then
  mv .build/LynxDisplay.app "$stage/previous.app"
fi
mv "$bundle" .build/LynxDisplay.app
echo "Built .build/LynxDisplay.app"
