# LynxDisplay

Control your MacBook and external monitor from the menu bar. Adjust hardware brightness, switch layouts, toggle HiDPI and pick a refresh rate.

<img src="Design/Lynx-dark.png" width="282" alt="Lynx in dark mode with the Extend layout selected"> <img src="Design/Lynx-light.png" width="282" alt="Lynx in light mode">

## Install

Apple silicon · macOS 14+ · Xcode or Command Line Tools with macOS SDK 26+

```sh
brew install lenni991/tap/lynxdisplay
lynxdisplay
```

The [Homebrew formula](https://github.com/lenni991/homebrew-tap/blob/main/Formula/lynxdisplay.rb) builds from source on your Mac. This release has no Apple-notarized download. [Build manually](docs/development.md) if you prefer.

## Start here

- Press **⌃⌥P** to switch layouts. **⌃⌥⇧P** restores Extend.
- Choose **⚙ → Brightness follows → Active window** to use the brightness keys on the focused screen. This permission is optional. Sliders work without it.
- External brightness needs a monitor and connection that support DDC/CI.

[Guide](docs/guide.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [MIT license](LICENSE)
