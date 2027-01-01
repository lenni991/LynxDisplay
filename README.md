# LynxDisplay

Free, open-source display control for Mac. Adjust your MacBook screen and external monitor from one menu bar icon.

<img src="Design/Lynx-dark.png" width="268" alt="LynxDisplay in dark mode with separate brightness sliders for a MacBook and an external monitor"> <img src="Design/Lynx-light.png" width="268" alt="LynxDisplay in light mode with Extend selected">

## Features

- Change hardware brightness on each display. External monitors need a DDC/CI connection.
- Use F1 and F2 on the screen with the active window or mouse pointer.
- Switch between MacBook only, Mirror, Extend and external only with **⌃⌥P**.
- Toggle HiDPI, change resolution and pick a refresh rate.
- Adjust colour saturation on supported displays and reset it anytime.

## Install with Homebrew

Requires Apple silicon, macOS 14+ and Xcode or Command Line Tools with macOS SDK 26+.

```sh
brew install lenni991/tap/lynxdisplay && lynxdisplay
```

This builds and opens LynxDisplay on your Mac. You can also [build it manually](docs/development.md). There is no Apple-notarized download.

To enable F1 and F2, choose **⚙ → Brightness follows → Active window**. The sliders work without this permission.

## License

LynxDisplay is free to use, modify and redistribute, including in commercial projects. Keep the copyright and [MIT license](LICENSE) with your copy. Contributions are welcome.

[Guide](docs/guide.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [Releases](https://github.com/lenni991/LynxDisplay/releases)
