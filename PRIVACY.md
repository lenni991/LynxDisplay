# Privacy

LynxDisplay runs locally. The app makes no network requests and has no analytics, advertising, accounts or crash reporting service. Homebrew downloads the source when you install or update it.

## What Lynx uses

- Display IDs, vendor, model, serial number and available modes help match monitors and their controls.
- The optional brightness key feature filters system media events for brightness up and down. It does not record typing or capture screen contents.
- **Active window** uses the frontmost process and window bounds. If needed it checks the visible window list for a matching frame. **Mouse cursor** uses pointer location. Lynx keeps no window or pointer history.

## What stays on your Mac

Preferences, per-display brightness, shortcuts and original colour profile references use macOS preferences under `app.lynxdisplay.LynxDisplay`. Software saturation can create profiles in `~/Library/Application Support/LynxDisplay/Profiles/`. macOS manages display settings, login items and permissions separately.

Choose **Brightness follows → Disabled** to stop filtering media events. Revoke access separately in **System Settings → Privacy & Security**. See [removal](docs/guide.md#remove) before deleting profiles or preferences.
