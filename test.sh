#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p .build
swiftc -whole-module-optimization Sources/LynxDisplay/{Displays,Hardware,Modes,Colour}.swift Tests/ReadOnly.swift -o .build/read-only
.build/read-only
swiftc -whole-module-optimization Sources/LynxDisplay/LevelControl.swift Tests/Controls.swift -o .build/controls-test
.build/controls-test
swiftc -whole-module-optimization Sources/LynxDisplay/Brightness.swift Tests/Stream.swift -o .build/stream-test
.build/stream-test
swiftc -O -whole-module-optimization Sources/LynxDisplay/{BrightnessKeys,Displays,Hardware}.swift Tests/Randomized.swift -o .build/randomized
.build/randomized
swiftc -whole-module-optimization Sources/LynxDisplay/LevelControl.swift Tests/FastDrag.swift -o .build/fast-drag
.build/fast-drag
