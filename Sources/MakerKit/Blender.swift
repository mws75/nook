import Foundation

public enum BlenderError: LocalizedError, Equatable {
  case notInstalled, script(String), timedOut, stopped, other(String)
  public var errorDescription: String? {
    switch self {
    case .notInstalled: "Nook could not find Blender on this Mac. Detailed items need it. Install it from blender.org, or show Nook where it is."
    case .script: "Claude's model had a mistake that it could not fix. Try again, or use Careful instead."
    case .timedOut: "Blender took too long to build the model. Try again, or use Careful instead."
    case .stopped: "Stopped."
    case .other(let t): "Blender could not be used: \(t)"
    }
  }
}

/// Runs a script in the user's own Blender, without a window and boxed in: no network, no other programs,
/// nothing readable in the home folder and nothing writable but one scratch folder.
public enum Blender {
  public struct Built: Sendable { public var mesh: Data, report: String, blend: Data? }
  /// The app to open files with, when Blender is an app and not a bare program.
  public static func app(_ tool: URL) -> URL? { let p = tool.path; return p.range(of: ".app/").map { URL(filePath: String(p[..<$0.lowerBound]) + ".app") } }
  public static var chosenPath: String? {
    get { UserDefaults.standard.string(forKey: "nook.blenderPath") }
    set { UserDefaults.standard.set(newValue, forKey: "nook.blenderPath") }
  }
  public static func find() -> URL? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    var all = ["/Applications/Blender.app", "\(home)/Applications/Blender.app", "/opt/homebrew/bin/blender", "/usr/local/bin/blender"]
    if let c = chosenPath { all.insert(c, at: 0) }
    for p in all {
      let q = p.hasSuffix(".app") ? p + "/Contents/MacOS/Blender" : p
      if FileManager.default.isExecutableFile(atPath: q) { return URL(filePath: q) }
    }
    return nil
  }

  private final class Running: @unchecked Sendable { let process = Process(); let lock = NSLock(); var late = false }

  /// `files` are put beside the script. `blend` is a Blender file to open first, with its own scripts switched off. `save` also asks for an editable Blender file back.
  public static func run(_ script: String, tool: URL, files: [String: Data] = [:], blend: Data? = nil, save: Bool = false, timeout: Duration = .seconds(150)) async throws -> Built {
    let fm = FileManager.default
    let made = URL(filePath: NSTemporaryDirectory()).appending(path: "nook-blender-\(UUID().uuidString)")
    try fm.createDirectory(at: made, withIntermediateDirectories: true)
    // The rules need the true path; Foundation hides /private.
    func whole(_ path: String) -> String { realpath(path, nil).map { p in defer { free(p) }; return String(cString: p) } ?? path }
    let room = URL(filePath: whole(made.path))
    defer { try? fm.removeItem(at: room) }
    try Data(NookPy.source.utf8).write(to: room.appending(path: "nook.py"))
    try Data(script.utf8).write(to: room.appending(path: "script.py"))
    for (n, d) in files { try d.write(to: room.appending(path: (n as NSString).lastPathComponent)) }
    if let blend { try blend.write(to: room.appending(path: "in.blend")) }
    let real = whole(tool.path)
    // The whole app when it is one, so Blender can read its own files wherever it was installed.
    let home = real.range(of: ".app/").map { String(real[..<$0.lowerBound]) + ".app" } ?? (real as NSString).deletingLastPathComponent
    func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    let rules = """
    (version 1)(allow default)(deny network*)
    (deny file-write*)(allow file-write* (subpath \(q(room.path))) (subpath "/dev"))
    (deny file-read* (subpath "/Users") (subpath "/Volumes"))(allow file-read* (subpath \(q(room.path))) (subpath \(q(home))))
    (allow file-read-metadata (subpath "/Users"))
    """
    try Data(rules.utf8).write(to: room.appending(path: "box.sb"))
    let log = room.appending(path: "log.txt"); fm.createFile(atPath: log.path, contents: nil)
    let r = Running(), p = r.process
    p.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
    p.arguments = ["-f", room.appending(path: "box.sb").path, real, "-b", "--factory-startup", "--disable-autoexec"] + (blend == nil ? [] : [room.appending(path: "in.blend").path]) + ["--python-exit-code", "1",
                   "--python-expr", "import sys; sys.path.insert(0, r'''\(room.path)''')", "--python", room.appending(path: "script.py").path]
    var env = ["HOME": room.path, "TMPDIR": room.path, "PATH": "/usr/bin:/bin", "NOOK_OUT": room.path, "LANG": "en_US.UTF-8"]
    if blend != nil { env["NOOK_KEEP"] = "1" }; if save { env["NOOK_BLEND"] = room.appending(path: "out.blend").path }
    p.environment = env
    p.currentDirectoryURL = room
    let out = try FileHandle(forWritingTo: log)
    p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
    let clock = Task { try? await Task.sleep(for: timeout); if !Task.isCancelled { r.lock.withLock { r.late = true }; if p.isRunning { p.terminate() } } }
    defer { clock.cancel() }
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, any Error>) in
        p.terminationHandler = { _ in k.resume() }
        do { try p.run() } catch { p.terminationHandler = nil; k.resume(throwing: BlenderError.other(error.localizedDescription)) }
      }
    } onCancel: { if p.isRunning { p.terminate() } }
    try? out.close()
    if Task.isCancelled { throw BlenderError.stopped }
    if r.lock.withLock({ r.late }) { throw BlenderError.timedOut }
    let said = (try? String(decoding: Data(contentsOf: log), as: UTF8.self)) ?? ""
    guard p.terminationStatus == 0, said.contains("NOOK_DONE"), let mesh = try? Data(contentsOf: room.appending(path: "model.nookmesh")) else {
      let lines = said.split(separator: "\n").filter { !$0.hasPrefix("Blender ") && !$0.contains("Blender quit") }.suffix(30).joined(separator: "\n")
      let tail = String(lines.suffix(3000)).replacingOccurrences(of: room.path + "/", with: "")
      throw BlenderError.script(tail.isEmpty ? "Blender ended without making anything. The script must end with finish()." : tail)
    }
    let report = (try? String(decoding: Data(contentsOf: room.appending(path: "report.json")), as: UTF8.self)) ?? "{}"
    return Built(mesh: mesh, report: report, blend: try? Data(contentsOf: room.appending(path: "out.blend")))
  }
}
