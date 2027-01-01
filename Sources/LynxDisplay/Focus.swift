import ApplicationServices
import Cocoa

extension NSScreen {
  var lynxID: DID? {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
  }
}

extension ScreenMap {
  static func capture() -> ScreenMap {
    let screens = NSScreen.screens
    let pointer = NSEvent.mouseLocation
    let cursor = screens.first(where: { $0.frame.contains(pointer) })?.lynxID
    return ScreenMap(
      frames: screens.compactMap { screen in
        guard let id = screen.lynxID, active(id) else { return nil }
        return (id, CGDisplayBounds(id))
      }, main: NSScreen.main?.lynxID, cursor: cursor)
  }
  // Read only the geometry. Never fetch window names, text or screen contents.
  static func focusedFrame(pid: pid_t) -> CGRect? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.03)
    var value: CFTypeRef?
    if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value)
      == .success,
      let ref = value, CFGetTypeID(ref) == AXUIElementGetTypeID()
    {
      let window = ref as! AXUIElement
      AXUIElementSetMessagingTimeout(window, 0.03)
      func attribute(_ name: String) -> AXValue? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, name as CFString, &result) == .success,
          let result, CFGetTypeID(result) == AXValueGetTypeID()
        else { return nil }
        return (result as! AXValue)
      }
      var p = CGPoint.zero
      var s = CGSize.zero
      if let pos = attribute(kAXPositionAttribute), let size = attribute(kAXSizeAttribute),
        AXValueGetValue(pos, .cgPoint, &p), AXValueGetValue(size, .cgSize, &s), s.width > 0,
        s.height > 0
      {
        return CGRect(origin: p, size: s)
      }
    }
    // Some applications expose no focused AX window. Take their foremost normal window.
    let info =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]]
    for row in info ?? [] {
      guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
        row[kCGWindowLayer as String] as? Int == 0,
        (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
        let data = row[kCGWindowBounds as String] as? [String: Any],
        let bounds = CGRect(dictionaryRepresentation: data as CFDictionary), bounds.width > 2,
        bounds.height > 2
      else { continue }
      return bounds
    }
    return nil
  }
}
