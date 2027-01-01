# Using Lynx

Click the menu bar icon for display controls. Open the gear menu or right-click the icon for shortcuts, brightness settings, icons and **Open at Login**.

## Layouts

<img src="../Design/Switcher.png" width="268" alt="Four display layouts and the current selection">

With a MacBook open and one external monitor connected, press **⌃⌥P**. Choose **1** for MacBook only, **2** for Mirror, **3** for Extend or **4** for external only. You can also use the arrow keys and Return. Available layouts depend on macOS and your setup.

Press **Escape** to dismiss or cancel a preview. **⌃⌥⇧P** restores Extend. The optional **⌘P** shortcut takes over Print while Lynx is running.

## Brightness

Enable DDC/CI in your monitor's menu. Try a direct connection if a hub blocks hardware control. If Lynx cannot identify the monitor reliably, the slider is unavailable.

**Brightness follows** starts disabled. Choose **Active window** or **Mouse cursor** to enable the brightness keys. Read the permission prompt first. If needed, use **Enable brightness keys…** and approve LynxDisplay in **System Settings → Privacy & Security** under Accessibility or System & App Protection Override, depending on macOS.

- A tap changes brightness by five percentage points. Hold **⌥⇧** for one point.
- Hold a key to keep adjusting the same display. Use **Fn** with F1/F2 if those keys act as standard function keys.
- For a window across two screens, the larger overlap wins. Mirrored screens can appear as one.
- Avoid running two brightness controllers together. **Restore brightness on reconnect** is optional.

## Resolution and colour

Lynx offers the modes macOS reports. Hover over HiDPI to see the proposed resolution. If no exact match exists, the desktop size can change. Confirm a preview within 15 seconds or it reverts.

**Colour** uses hardware saturation when available. On compatible displays the experimental software option assigns a separate ColorSync profile. Unmanaged apps and HDR may look different. **Reset** restores the original profile. You can also pick it manually in **System Settings → Displays**.

## Update

Quit Lynx, run `brew upgrade lenni991/tap/lynxdisplay`, then run `lynxdisplay`. Check the brightness key permission if the shortcut stops working.

## Remove

1. Reset any software colour adjustment while the display is connected. Turn off **Open at Login** and quit Lynx.
2. Run `brew uninstall lenni991/tap/lynxdisplay`. For a manual build, remove the app instead.
3. Revoke any control permission in Privacy & Security. To remove saved data, run `defaults delete app.lynxdisplay.LynxDisplay` and remove the [generated profiles](../PRIVACY.md) once no display uses them.
