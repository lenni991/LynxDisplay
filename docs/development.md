# Build from source

Use an Apple silicon Mac with macOS 14 or later and the macOS 26 SDK or newer. Install Command Line Tools with `xcode-select --install` if needed. Check the SDK with `xcrun --sdk macosx --show-sdk-version`.

Download and extract the [latest source release](https://github.com/lenni991/LynxDisplay/releases/latest). From the extracted folder, run the following commands.

```sh
./build.sh
./Scripts/check-security.sh
open .build/LynxDisplay.app
```

Quit any existing copy first. To keep a manual build, copy the app to Applications before opening it. No third-party Swift packages or paid developer account are required.

## Tests

- `./test.sh` checks display options, DDC packets, sample profiles, brightness updates, 2,000 fast drags and 60,000 randomized cases. Set `LYNX_SEED` to reproduce a run.
- `./Scripts/test-ui.sh` requires an interactive MacBook session with one external monitor. It intercepts layout changes and checks the menu, keyboard shortcuts and indicator.
- `./Scripts/test-hardware.sh` requires a flag and changes real hardware settings. Save your work first. Use `--live-brightness`, `--live-keys`, `--live-drag` (start at 90% or higher), `--live-preview` or `--live-modes`. Start in Extend with the lid open. Windows may move.

Development testing used a MacBook Pro and Lenovo P27h-20 over USB-C. Check physical keys, permissions, sleep, reconnect and colour reset on other configurations.

## Package

Run `./Scripts/source.sh` to create the source ZIP and checksum in `dist/`. The source release excludes built apps, logs and preferences. The separate Developer ID release script is optional and only for maintainers with signing and notarization credentials.

## Technical references

- [Apple display mode APIs](https://developer.apple.com/documentation/coregraphics/cgdisplaysetdisplaymode(_:_:_:))
- [Apple ColorSync devices](https://developer.apple.com/documentation/colorsync/color-devices)
- [DDC/CI control codes](https://www.ddcutil.com/vcpinfo_output/)
- [Apple silicon DDC examples in MonitorControl](https://github.com/MonitorControl/MonitorControl/blob/main/MonitorControl/Support/Arm64DDC.swift)
- [WindowServer display enumeration and switching](https://github.com/jjongkwann/MacDisplay)
