import ColorSync
import CoreGraphics
import Foundation

/// A user-level ColorSync profile for matrix displays. Never rewrite an existing profile.
/// macOS can bypass profiles in HDR, unmanaged apps and some video presentation paths.
enum Colour {
  static let folder = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("LynxDisplay/Profiles", isDirectory: true)
  static let failure = Problem("This colour profile does not support saturation.")
  static let deviceClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
  static func data(_ profile: ColorSyncProfile, _ percent: Int) throws -> Data {
    guard (80...125).contains(percent),
      let output = ColorSyncProfileCreateMutableCopy(profile)?.takeRetainedValue(),
      let tags = ColorSyncProfileCopyTagSignatures(profile)?.takeRetainedValue() as? [String],
      !tags.contains(where: {
        $0.hasPrefix("A2B") || $0.hasPrefix("B2A") || $0.hasPrefix("D2B") || $0.hasPrefix("B2D")
      })
    else { throw failure }
    let xyz = ["rXYZ", "gXYZ", "bXYZ"]
    let values = try xyz.map { name -> [Double] in
      guard
        let tag = ColorSyncProfileCopyTag(profile, name as CFString)?.takeRetainedValue() as Data?,
        tag.count == 20, tag.prefix(4) == Data("XYZ ".utf8)
      else { throw failure }
      return [8, 12, 16].map { offset in
        let bits = tag[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) + UInt32($1) }
        return Double(Int32(bitPattern: bits)) / 65536
      }
    }
    let white = (0..<3).map { component in values.reduce(0.0) { $0 + $1[component] } }
    guard white[1] > 0.8 && white[1] < 1.2 else { throw failure }
    // Invert a luminance-preserving saturation transform in the device matrix.
    let strength = 100.0 / Double(percent)
    for i in 0...2 {
      var raw = Data([88, 89, 90, 32, 0, 0, 0, 0])
      for j in 0...2 {
        let value = values[i][j] * strength + (1 - strength) * white[j] * values[i][1] / white[1]
        guard value.isFinite, abs(value) < 3 else { throw failure }
        var be = Int32((value * 65536).rounded()).bigEndian
        withUnsafeBytes(of: &be) { raw.append(contentsOf: $0) }
      }
      ColorSyncProfileSetTag(output, xyz[i] as CFString, raw as CFData)
    }
    let label = "Lynx \(percent)%"
    let size = label.utf8.count + 1
    var desc = Data([100, 101, 115, 99, 0, 0, 0, 0, 0, 0, 0, UInt8(size)])
    desc.append(contentsOf: label.utf8)
    desc.append(Data(repeating: 0, count: 79))
    ColorSyncProfileRemoveTag(output, "dscm" as CFString)
    ColorSyncProfileSetTag(output, "desc" as CFString, desc as CFData)
    guard ColorSyncProfileVerify(output, nil, nil) else { throw failure }
    return ColorSyncProfileCopyData(output, nil).takeRetainedValue() as Data
  }
  struct Entry {
    let uuid: CFUUID, identity: String, custom: URL?, factory: URL
    var originalKey: String { "original." + identity }
    var own: Bool {
      custom?.deletingLastPathComponent().standardizedFileURL.path == Colour.folder.path
        && custom?.lastPathComponent.hasPrefix(identity + "-") == true
    }
    var level: Int {
      own
        ? Int(custom!.deletingPathExtension().lastPathComponent.split(separator: "-").last ?? "")
          ?? 100 : 100
    }
    init?(_ id: DID) {
      guard !builtin(id), let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
        let info = ColorSyncDeviceCopyDeviceInfo(Colour.deviceClass, uuid)?.takeRetainedValue()
          as? [String: Any],
        let profiles = info["FactoryProfiles"] as? [String: Any],
        let key = profiles["DeviceDefaultProfileID"] as? String,
        let defaultInfo = profiles[key] as? [String: Any],
        let base = defaultInfo["DeviceProfileURL"] as? URL
      else { return nil }
      let customProfiles = info["CustomProfiles"] as? [String: Any]
      self.uuid = uuid
      self.identity = CFUUIDCreateString(nil, uuid) as String
      self.factory = base
      self.custom =
        customProfiles?[key] as? URL ?? customProfiles?["DeviceDefaultProfileID"] as? URL
    }
    func set(_ url: URL?) throws {
      let value: Any = url.map { $0 as Any } ?? NSNull()
      let dict = [kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String: value]
      guard ColorSyncDeviceSetCustomProfiles(Colour.deviceClass, uuid, dict as CFDictionary) else {
        throw Problem("macOS declined the new colour profile.")
      }
    }
    func apply(_ percent: Int) throws {
      let settings = UserDefaults.standard
      if !own {
        if percent == 100 { return }
        settings.set(custom?.path ?? "", forKey: originalKey)
      }
      guard let saved = settings.string(forKey: originalKey) else {
        throw Problem("Select the original colour profile in Display Settings.")
      }
      let original = saved.isEmpty ? nil : URL(fileURLWithPath: saved)
      if percent == 100 {
        try set(original)
        return
      }
      guard
        let source = ColorSyncProfileCreateWithURL((original ?? factory) as CFURL, nil)?
          .takeRetainedValue()
      else { throw Colour.failure }
      let bytes = try Colour.data(source, percent)
      try FileManager.default.createDirectory(at: Colour.folder, withIntermediateDirectories: true)
      let target = Colour.folder.appendingPathComponent(identity + "-\(percent).icc")
      try bytes.write(to: target, options: .atomic)
      try set(target)
    }
  }
}
