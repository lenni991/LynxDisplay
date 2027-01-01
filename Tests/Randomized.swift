import Cocoa

/// Deterministic on every run, including CI. Set LYNX_SEED to replay a particular stream.
struct TrialRandom: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9e37_79b9_7f4a_7c15
    var z = state
    z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
    z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
    return z ^ (z >> 31)
  }
  mutating func number(_ lo: Int, _ hi: Int) -> Int { Int.random(in: lo...hi, using: &self) }
}
@main struct Randomized {
  static func check(_ ok: @autoclosure () -> Bool, _ label: String, _ index: Int = 0) {
    guard ok() else {
      print("FAIL", label, "case", index)
      exit(1)
    }
  }
  static func main() {
    let seed = UInt64(ProcessInfo.processInfo.environment["LYNX_SEED"] ?? "") ?? 20_270_101
    var rng = TrialRandom(state: seed)
    print("Seed", seed)
    func key(
      _ code: Int, _ state: Int = 10, _ flags: NSEvent.ModifierFlags = [], _ repeatFlag: Int = 0
    ) -> BrightnessKey? {
      BrightnessKey(subtype: 8, data: (code << 16) | (state << 8) | repeatFlag, flags: flags)
    }
    check(
      BrightnessFollow(saved: nil) == .disabled && BrightnessFollow(saved: "bad") == .disabled,
      "Defaults")
    for mode in BrightnessFollow.allCases {
      check(BrightnessFollow(saved: mode.rawValue) == mode, "Stored mode")
    }
    for flags in [NSEvent.ModifierFlags.option, .control, .command, [.shift, .command]] {
      check(key(2, 10, flags) == nil, "Preserve shortcuts")
    }
    check(
      key(3, 10, [.option, .shift])?.fine == true && key(2, 10, .function)?.direction == 1,
      "Fine and Fn")
    check(
      key(3, 11, .option)?.pressed == false && key(3, 10, [], 1)?.repeated == true,
      "Modifier and repeat")
    let plain = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [.function], timestamp: 0, windowNumber: 0,
      context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 122)!
    check(BrightnessKey(plain) == nil, "Ordinary F1")
    for i in 0..<10000 {
      let code = rng.number(0, 32)
      let state = rng.number(0, 16)
      let subtype = rng.number(6, 10)
      let event = BrightnessKey(subtype: subtype, data: (code << 16) | (state << 8), flags: [])
      let want = subtype == 8 && [2, 3].contains(code) && [10, 11].contains(state)
      check((event != nil) == want, "Media event filter", i)
    }
    print("PASS  10,000 media key packets and modifier combinations")
    let laptop = CGRect(x: 0, y: 0, width: 1800, height: 1169)
    let top = CGRect(x: -389, y: -1440, width: 2560, height: 1440)
    let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
    let screens: [(DID, CGRect)] = [(1, laptop), (2, top), (3, left)]
    let map = ScreenMap(frames: screens, main: 1, cursor: 2)
    check(map.target(.active, window: nil) == 1, "No window")
    check(
      map.target(.active, window: CGRect(x: -50, y: 0, width: 100, height: 200)) == 1, "Exact tie")
    check(
      map.target(.active, window: left) == 3 && map.target(.cursor, window: left) == 2,
      "Focus versus pointer")
    check(
      ScreenMap(frames: [], main: 1, cursor: 1).target(.active, window: top) == nil, "Disconnected")
    check(
      ScreenMap(frames: [(3, left)], main: 1, cursor: 2).target(.active, window: top) == 3,
      "Clamshell or single")
    for i in 0..<20000 {
      let x = rng.number(-3000, 3000)
      let y = rng.number(-2600, 2200)
      let w = rng.number(1, 3500)
      let h = rng.number(1, 2200)
      let window = CGRect(x: x, y: y, width: w, height: h)
      let coverage = screens.map { (_, f) -> Int in
        let width = max(0, min(Int(f.maxX), x + w) - max(Int(f.minX), x))
        let height = max(0, min(Int(f.maxY), y + h) - max(Int(f.minY), y))
        return width * height
      }
      let winner = DID(coverage.firstIndex(of: coverage.max()!)! + 1)
      check(map.target(.active, window: window) == winner, "Window overlap", i)
      check(
        map.target(.cursor, window: window) == 2 && map.target(.disabled, window: window) == nil,
        "Cursor / disabled", i)
    }
    print("PASS  20,000 random windows across three displays, negative origins and ties")
    var hold = BrightnessHold()
    var value = 50.0
    for i in 0..<20000 {
      let up = rng.number(0, 1) == 1
      let fine = rng.number(0, 3) == 0
      let code = up ? 2 : 3
      let event = key(code, 10, fine ? [.shift, .option] : [])!
      let id = DID(rng.number(1, 3))
      check(hold.begin(event, target: id, now: 0), "Press", i)
      check(
        !hold.begin(key(code, 10, [], 1)!, target: 9, now: 0.1) && hold.target == id, "Repeat lock",
        i)
      for j in 0...rng.number(0, 22) {
        let level = hold.level(value, now: Double(j) * 0.078, holding: j > 0)
        let amount: Double = fine ? 1 : (j == 0 ? 5 : 3)
        value = min(100, max(1, value + (up ? amount : -amount)))
        check(level == value, "Hold step", i)
      }
      hold.release(key(up ? 3 : 2, 11)!)
      check(
        hold.target == id && hold.level(value, now: 5, holding: true) == nil,
        "Wrong key release and lost key-up", i)
      check(hold.level(.nan, now: 0, holding: false) == nil, "NaN", i)
      if i % 2 == 0 { hold.release(key(code, 11)!) } else { hold.cancel() }
      check(hold.target == nil && hold.level(value, now: 0, holding: true) == nil, "Cancel", i)
    }
    print("PASS  20,000 press, hold, boundary, release and cancellation sequences")
    for i in 0..<10000 {
      let n = rng.number(0, 65535)
      var reply: [UInt8] = [0x6e, 0x88, 2, 0, 0x10, 0, 255, 255, UInt8(n >> 8), UInt8(n & 255)]
      reply.append(reply.reduce(UInt8(0x50), ^))
      check(DDCFrame.decode(reply, .brightness)?.value == n, "DDC round trip", i)
      reply[rng.number(0, 10)] ^= UInt8(rng.number(1, 255))
      check(DDCFrame.decode(reply, .brightness) == nil, "Corrupt DDC", i)
      let m = Mode.allCases[rng.number(0, 3)]
      let paired = rng.number(0, 1) == 1
      let lid = rng.number(0, 1) == 1
      let can = rng.number(0, 1) == 1
      let allowed = Mode.enabled(paired: paired, lidOpen: lid, canDisconnect: can, current: m)
      check((lid && paired) || allowed.isEmpty, "Unsafe mode", i)
      check(can || allowed.isDisjoint(with: [.laptop, .external]), "Single-screen fallback", i)
    }
    print("PASS  10,000 DDC round trips, damaged replies and mode availability combinations")
  }
}
