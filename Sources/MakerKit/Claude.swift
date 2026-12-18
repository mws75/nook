import Foundation

public enum ClaudeError: LocalizedError, Equatable {
  case notInstalled, signedOut, limit(String), offline, timedOut, stopped, other(String)
  public var errorDescription: String? {
    switch self {
    case .notInstalled: "Nook could not find Claude Code on this Mac. Install it from claude.com/claude-code, or show Nook where it is."
    case .signedOut: "Claude Code is not signed in. Open Terminal, type claude auth login, and sign in. Then try again."
    case .limit(let t): "Claude has reached a usage limit. \(t)"
    case .offline: "Nook could not reach Claude. Check your internet connection and try again."
    case .timedOut: "Claude took too long to answer. Try again, or use fewer photos."
    case .stopped: "Stopped."
    case .other(let t): "Claude could not finish: \(t)"
    }
  }
  static func from(_ text: String) -> ClaudeError {
    let t = text.lowercased()
    if t.contains("not logged in") || t.contains("/login") || t.contains("auth login") || t.contains("authentication") || t.contains("oauth") { return .signedOut }
    if t.contains("limit") || t.contains("credit") { return .limit(String(text.prefix(200))) }
    if t.contains("unable to connect") || t.contains("econn") || t.contains("enotfound") || t.contains("network") { return .offline }
    return .other(text.isEmpty ? "no reason was given." : String(text.prefix(300)))
  }
}

/// Runs the user's own Claude Code in the background, signed in as they already are. It is given no tools, settings or plugins,
/// so it can only answer with text: words inside a photo cannot make it open files or run anything.
@MainActor public final class ClaudeSession {
  public enum Block: Sendable { case text(String), jpeg(Data) }

  /// Chosen by hand when Claude Code is somewhere unusual.
  public static var chosenPath: String? {
    get { UserDefaults.standard.string(forKey: "nook.claudePath") } set { UserDefaults.standard.set(newValue, forKey: "nook.claudePath") }
  }
  public static func find() -> URL? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path, fm = FileManager.default
    var tries = [chosenPath, "\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].compactMap { $0 }
    let nvm = "\(home)/.nvm/versions/node"
    let versions = ((try? fm.contentsOfDirectory(atPath: nvm)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    tries += versions.map { "\(nvm)/\($0)/bin/claude" }
    tries += ["\(home)/.volta/bin/claude", "\(home)/.bun/bin/claude", "\(home)/.npm-global/bin/claude"]
    return tries.first { fm.isExecutableFile(atPath: $0) }.map { URL(filePath: $0) }
  }
  /// Only what the program needs. Leaving out API keys keeps it on the user's own sign-in.
  static func environment(_ tool: URL) -> [String: String] {
    let now = ProcessInfo.processInfo.environment
    var e = now.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "SHELL", "LANG", "CLAUDE_CONFIG_DIR", "HTTPS_PROXY", "HTTP_PROXY", "NODE_EXTRA_CA_CERTS"].contains($0.key) }
    e["HOME"] = e["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
    e["PATH"] = "\(tool.deletingLastPathComponent().path):/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
    return e
  }

  private let process = Process(), input = Pipe(), output = Pipe()
  private var reader: Task<Void, Never>?
  private var waiting: CheckedContinuation<String, any Error>?
  private var text = "", lastError = ""
  /// The answer so far.
  public var onText: ((String) -> Void)?
  public var onRetry: (() -> Void)?

  public init(tool: URL, model: String, effort: String, system: String) throws {
    let room = FileManager.default.temporaryDirectory.appending(path: "nook-maker-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
    process.executableURL = tool; process.currentDirectoryURL = room; process.environment = Self.environment(tool)
    process.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--model", model, "--effort", effort,
                         "--tools", "", "--strict-mcp-config", "--safe-mode", "--permission-mode", "dontAsk", "--permission-prompts", "none", "--no-session-persistence", "--max-budget-usd", "10", "--system-prompt", system]
    process.standardInput = input; process.standardOutput = output; process.standardError = FileHandle.nullDevice
    // A closed pipe must be an error here, not the end of Nook.
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    process.terminationHandler = { _ in try? FileManager.default.removeItem(at: room) }
    try process.run()
    let lines = AsyncStream<Data> { [output] k in
      let held = Held()
      output.fileHandleForReading.readabilityHandler = { h in
        let d = h.availableData
        if d.isEmpty { h.readabilityHandler = nil; k.finish(); return }
        for l in held.add(d) { k.yield(l) }
      }
    }
    reader = Task { [weak self] in
      for await l in lines { self?.read(l) }
      self?.fail(.from(self?.lastError ?? ""))
    }
  }
  private final class Held: @unchecked Sendable { // touched only by the one reading handler
    private var d = Data()
    func add(_ more: Data) -> [Data] {
      d.append(more); var out: [Data] = []
      while let n = d.firstIndex(of: 10) { out.append(Data(d[d.startIndex..<n])); d = Data(d[(n + 1)...]) }
      return out
    }
  }

  /// Sends one message and waits for the whole answer.
  public func send(_ blocks: [Block], timeout: Duration = .seconds(600)) async throws -> String {
    guard waiting == nil else { throw ClaudeError.other("it is still answering.") }
    guard process.isRunning else { throw ClaudeError.from(lastError) }
    text = ""
    let content: [[String: Any]] = blocks.map { b in
      switch b {
      case .text(let t): ["type": "text", "text": t]
      case .jpeg(let d): ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d.base64EncodedString()]]
      }
    }
    var line = try JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": content], "parent_tool_use_id": NSNull()] as [String: Any])
    line.append(10)
    let pipe = input.fileHandleForWriting, ready = line
    let clock = Task { [weak self] in try? await Task.sleep(for: timeout); if !Task.isCancelled { self?.fail(.timedOut); self?.stop() } }
    defer { clock.cancel() }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { k in
        waiting = k
        // Photos are bigger than the pipe, so this waits for the other side to read.
        Task.detached { [weak self] in do { try pipe.write(contentsOf: ready) } catch { await self?.fail(.from(self?.lastError ?? "")) } }
      }
    } onCancel: { Task { @MainActor [weak self] in self?.fail(.stopped); self?.stop() } }
  }
  public func stop() { if process.isRunning { process.terminate() }; fail(.stopped) }
  isolated deinit { if process.isRunning { process.terminate() }; reader?.cancel() }

  private func fail(_ e: ClaudeError) { waiting?.resume(throwing: e); waiting = nil }
  private func read(_ d: Data) {
    guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let type = o["type"] as? String else { return }
    switch type {
    case "stream_event":
      guard let e = o["event"] as? [String: Any], e["type"] as? String == "content_block_delta", let t = (e["delta"] as? [String: Any])?["text"] as? String else { return }
      text += t; onText?(text)
    case "system": if o["subtype"] as? String == "api_retry" { lastError = o["error"] as? String ?? lastError; onRetry?() }
    case "result":
      let said = o["result"] as? String ?? ""
      if o["is_error"] as? Bool == true || o["subtype"] as? String != "success" {
        lastError = said.isEmpty ? (o["subtype"] as? String ?? "") : said; fail(.from(lastError))
      } else { waiting?.resume(returning: said.isEmpty ? text : said); waiting = nil }
    default: break
    }
  }
}
