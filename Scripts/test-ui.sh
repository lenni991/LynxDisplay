#!/bin/zsh
set -eu
cd "${0:A:h}/.."
mkdir -p .build
swiftc -O -whole-module-optimization -target arm64-apple-macosx14.0 -D LYNX_TESTING Sources/LynxDisplay/*.swift Tests/{UITests,KeyUI}.swift -o .build/lynx-ui-test
cd .build
./lynx-ui-test --check-menu
./lynx-ui-test --outside-test
./lynx-ui-test --click-test
./lynx-ui-test --check-keys

./lynx-ui-test --test-follow
