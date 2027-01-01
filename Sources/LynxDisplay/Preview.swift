import Cocoa

/// A temporary CoreGraphics configuration belongs to its process. Giving the preview
/// its own lifetime lets WindowServer restore a mode that vanishes from the mode list.
/// No configuration is saved here. Only the main app can commit an accepted preview.
final class PreviewSession {
  private let worker = Process()
  private let lifetime = Pipe()
  func start(_ p: ModePreview) throws {
    guard let url = Bundle.main.executableURL else { throw Problem("Could not start preview.") }
    worker.executableURL = url
    worker.arguments = ["--hold-preview", String(p.screen), p.before.stamp, p.after.stamp]
    worker.standardInput = lifetime
    try worker.run()
  }
  var running: Bool { worker.isRunning }
  func close() {
    try? lifetime.fileHandleForWriting.close()
  }
  deinit { close() }

  static func runHelper() -> Never {
    let args = CommandLine.arguments
    var input = stat()
    guard fstat(STDIN_FILENO, &input) == 0, input.st_mode & S_IFMT == S_IFIFO,
      args.count == 5, let screen = DID(args[2]), let choices = Options(screen),
      choices.current.stamp == args[3],
      let choice = choices.all.first(where: { $0.stamp == args[4] }),
      active(screen), !mirrored(screen)
    else { exit(2) }
    // The parent holds stdin open. A crash or a hung UI cannot leave this running.
    alarm(21)
    do { try Options.set(choice, id: screen) } catch { exit(1) }
    _ = FileHandle.standardInput.readData(ofLength: 1)
    exit(0)
  }
}
