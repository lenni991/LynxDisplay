#!/bin/zsh
# Hardware tests are intentionally separate from the default suite.
set -eu
cd "${0:A:h}/.."
mkdir -p .build
case ${1:-} in
  --live-brightness)
    swiftc -O -whole-module-optimization -D LYNX_TESTING -target arm64-apple-macosx14.0 Sources/LynxDisplay/{Brand,Brightness,Controls,Displays,Hardware,Colour,Modes}.swift Tests/LiveBrightness.swift -o .build/live-brightness
    .build/live-brightness --live-brightness
    ;;
  --live-modes|--live-preview|--live-keys|--live-drag)
    ./Scripts/test-ui.sh
    .build/lynx-ui-test "$1"
    ;;
  *)
    echo 'Use --live-drag, --live-keys, --live-brightness, --live-preview or --live-modes to temporarily change the connected displays.' >&2
    exit 2
esac
