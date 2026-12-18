import CryptoKit
import Foundation
import Observation
import Synchronization

/// Where shape files may be found. Their names are made from their contents, so any folder that has one has the right one.
public enum MeshFiles {
  private static let places = Mutex<[URL]>([])
  public static func note(_ d: URL) { places.withLock { if !$0.contains(d) { $0.append(d); if $0.count > 60 { $0.removeFirst() } } } }
  public static func data(_ name: String) -> Data? {
    let n = (name as NSString).lastPathComponent
    for d in places.withLock({ $0 }).reversed() { if let x = try? Data(contentsOf: d.appending(path: n)) { return x } }
    return nil
  }
}

/// Folder of content-addressed blobs (images, models). Names are safe to store in the project.
public struct FileVault: Hashable, Sendable {
  public let directory: URL
  /// The project package this belongs to. Once that is gone, nothing is written, so a deleted project cannot reappear.
  private let package: URL?
  public init(directory: URL, package: URL? = nil) { self.directory = directory; self.package = package; MeshFiles.note(directory) }
  private func prepare() throws {
    if let package, !FileManager.default.fileExists(atPath: package.path) { throw ProjectError.missing }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }
  public func url(_ name: String) -> URL { directory.appending(path: (name as NSString).lastPathComponent) }
  public func data(_ name: String) -> Data? { try? Data(contentsOf: url(name)) }
  @discardableResult public func add(_ data: Data, ext: String) throws -> String {
    let hash = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    let name = "\(hash).\(ext.lowercased())", target = url(name)
    if !FileManager.default.fileExists(atPath: target.path) {
      try prepare()
      try data.write(to: target, options: .atomic)
    }
    return name
  }
  /// Copies blobs into another vault. Call when moving an asset between project and library.
  public func copy(_ names: some Sequence<String>, to other: FileVault) throws {
    guard other.directory != directory else { return }
    for n in names where !FileManager.default.fileExists(atPath: other.url(n).path) {
      try other.prepare()
      try FileManager.default.copyItem(at: url(n), to: other.url(n))
    }
  }
}

enum JSONFile {
  static func read<T: Decodable>(_ t: T.Type, _ url: URL) throws -> T {
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
    return try d.decode(t, from: Data(contentsOf: url))
  }
  static func write(_ v: some Encodable, _ url: URL) throws {
    let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
    try e.encode(v).write(to: url, options: .atomic)
  }
}

public enum ProjectError: LocalizedError {
  case newerFormat, missing
  public var errorDescription: String? {
    switch self {
    case .newerFormat: "This project was made with a newer version of Nook."
    case .missing: "The project file was moved or deleted."
    }
  }
}

/// A `.nook` package: project.json plus files/.
public enum ProjectFile {
  public static let ext = "nook"
  public static func vault(_ package: URL) -> FileVault { FileVault(directory: package.appending(path: "files"), package: package) }
  public static func read(_ package: URL) throws -> Project {
    let p = try JSONFile.read(Project.self, package.appending(path: "project.json"))
    guard p.format <= Project.currentFormat else { throw ProjectError.newerFormat }
    return p
  }
  /// Only `create` may make a new package; otherwise a late save would bring back a deleted project.
  public static func write(_ p: Project, to package: URL, create: Bool = false) throws {
    guard create || FileManager.default.fileExists(atPath: package.path) else { throw ProjectError.missing }
    try FileManager.default.createDirectory(at: package.appending(path: "files"), withIntermediateDirectories: true)
    try JSONFile.write(p, package.appending(path: "project.json"))
  }
}

/// Where the app keeps its data. `NOOK_HOME` overrides it for tests and demos.
public enum AppFolders {
  public static var root: URL {
    if let p = ProcessInfo.processInfo.environment["NOOK_HOME"] { return URL(filePath: p) }
    return URL.applicationSupportDirectory.appending(path: "Nook")
  }
  public static var projects: URL { root.appending(path: "Projects") }
  public static var library: URL { root.appending(path: "Library") }
}

/// The open project. All edits go through here so undo and autosave always work.
@MainActor @Observable public final class ProjectSession {
  public private(set) var project: Project
  public let url: URL
  public let vault: FileVault
  public private(set) var canUndo = false
  public private(set) var canRedo = false
  public private(set) var undoName: String?
  public private(set) var redoName: String?
  public private(set) var saveError: String?

  /// `before` and `after` are the active versions on each side of the step, so undo shows the version it changes.
  private struct Step { var name: String, state: Project, before: UUID, after: UUID }
  @ObservationIgnored private var undoStack: [Step] = []
  @ObservationIgnored private var redoStack: [Step] = []
  /// Set by `close`. Work still running for a closed project can no longer change or save it.
  public private(set) var isClosed = false
  @ObservationIgnored private var lastKey: (key: String, time: Date)?
  @ObservationIgnored private var interaction: (name: String, start: Project)?
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  @ObservationIgnored private var dirty = false

  public init(project: Project, url: URL) {
    self.project = project; self.url = url; vault = ProjectFile.vault(url)
  }
  public static func open(_ url: URL) throws -> ProjectSession { ProjectSession(project: try ProjectFile.read(url), url: url) }
  /// Creates and saves a new package with a unique name.
  public static func create(_ project: Project, in folder: URL = AppFolders.projects) throws -> ProjectSession {
    let base = project.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    var u = folder.appending(path: "\(base).\(ProjectFile.ext)"), n = 2
    while FileManager.default.fileExists(atPath: u.path) { u = folder.appending(path: "\(base) \(n).\(ProjectFile.ext)"); n += 1 }
    try ProjectFile.write(project, to: u, create: true)
    return ProjectSession(project: project, url: u)
  }

  /// One undoable edit. Edits sharing a `coalesce` key within 0.6 s merge into one step (sliders, arrow nudges).
  public func edit(_ name: String, coalesce: String? = nil, _ body: (inout Project) -> Void) {
    guard !isClosed else { return }
    if interaction != nil { endInteraction() }
    let before = project
    var next = project
    body(&next)
    guard next != before else { return }
    let merge = coalesce != nil && lastKey?.key == coalesce && Date().timeIntervalSince(lastKey!.time) < 0.6 && !undoStack.isEmpty
    lastKey = coalesce.map { ($0, Date()) }
    if merge { undoStack[undoStack.count - 1].after = next.activeDesign; redoStack = []; refresh() } else { push(name, before, next.activeDesign) }
    project = next
    changed()
  }
  public func editDesign(_ name: String, coalesce: String? = nil, _ body: (inout Design) -> Void) {
    edit(name, coalesce: coalesce) { body(&$0.design) }
  }
  /// Change with no undo step, for view-like state such as time of day or the active design.
  /// Remembered states get it too, so undoing something else does not bring the old value back.
  public func editWithoutUndo(_ body: (inout Project) -> Void) {
    guard !isClosed else { return }
    let active = project.activeDesign
    body(&project)
    func carry(_ s: inout Project) {
      guard s.designs.contains(where: { $0.id == active }) else { return }
      let own = s.activeDesign
      s.activeDesign = active; body(&s); s.activeDesign = own
    }
    for i in undoStack.indices { carry(&undoStack[i].state) }
    for i in redoStack.indices { carry(&redoStack[i].state) }
    changed()
  }

  /// A drag: begin, any number of updates, then end (one undo step) or cancel (restores exactly).
  public func beginInteraction(_ name: String) { guard !isClosed else { return }; if interaction != nil { endInteraction() }; interaction = (name, project) }
  public func updateInteraction(_ body: (inout Project) -> Void) { if !isClosed { body(&project) } }
  public func endInteraction() {
    guard let i = interaction else { return }
    interaction = nil; lastKey = nil
    if i.start != project { push(i.name, i.start, project.activeDesign); changed() }
  }
  public func cancelInteraction() { if let i = interaction { project = i.start; interaction = nil } }

  public func undo() {
    cancelInteraction()
    guard !isClosed, let s = undoStack.popLast() else { return }
    redoStack.append(Step(name: s.name, state: showing(s.after), before: s.before, after: s.after)); restore(s.state)
  }
  public func redo() {
    cancelInteraction()
    guard !isClosed, let s = redoStack.popLast() else { return }
    undoStack.append(Step(name: s.name, state: showing(s.before), before: s.before, after: s.after)); restore(s.state)
  }
  /// The project as it is, with another version active.
  private func showing(_ id: UUID) -> Project {
    var p = project
    if p.designs.contains(where: { $0.id == id }) { p.activeDesign = id }
    return p
  }
  private func restore(_ p: Project) { project = p; lastKey = nil; refresh(); changed() }
  private func push(_ name: String, _ state: Project, _ after: UUID) {
    undoStack.append(Step(name: name, state: state, before: state.activeDesign, after: after))
    if undoStack.count > 200 { undoStack.removeFirst() }
    redoStack = []
    refresh()
  }
  private func refresh() {
    canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty; undoName = undoStack.last?.name; redoName = redoStack.last?.name
  }
  private func changed(after seconds: Double = 1) {
    dirty = true
    saveTask?.cancel()
    saveTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { self?.save() }
    }
  }
  /// Writes now if anything changed. False when that failed; it is then tried again every few seconds.
  @discardableResult public func save() -> Bool {
    guard !isClosed, dirty else { return true }
    do {
      var p = project; p.modified = Date()
      try ProjectFile.write(p, to: url)
      dirty = false; saveError = nil
      return true
    } catch {
      saveError = error.localizedDescription
      changed(after: 8)
      return false
    }
  }
  /// Saves, then refuses any later edit or save. Returns false, still open, when the last changes could not be saved.
  public func close(discarding: Bool = false) -> Bool {
    endInteraction()
    guard save() || discarding else { return false }
    isClosed = true; saveTask?.cancel()
    return true
  }
  /// A complete copy somewhere else, for when the project's own place cannot be written.
  public func saveCopy(to target: URL) throws {
    try ProjectFile.write(project, to: target, create: true)
    if FileManager.default.fileExists(atPath: vault.directory.path) {
      try vault.copy(FileManager.default.contentsOfDirectory(atPath: vault.directory.path), to: ProjectFile.vault(target))
    }
  }
}

/// The shared library, saved on every change.
@MainActor @Observable public final class LibraryStore {
  public private(set) var library: Library
  public let vault: FileVault
  public private(set) var saveError: String?
  @ObservationIgnored private let file: URL

  public init(folder: URL = AppFolders.library) {
    file = folder.appending(path: "library.json")
    vault = FileVault(directory: folder.appending(path: "files"))
    if FileManager.default.fileExists(atPath: file.path) {
      do { library = try JSONFile.read(Library.self, file) } catch {
        // Keep the unreadable file rather than overwrite it.
        let aside = folder.appending(path: "library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: file, to: aside)
        library = Library(); saveError = "Your library could not be read. It was kept as \(aside.lastPathComponent)."
      }
    } else { library = Library() }
  }
  public func edit(_ body: (inout Library) -> Void) {
    var next = library
    body(&next)
    guard next != library else { return }
    library = next
    do {
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONFile.write(library, file); saveError = nil
    } catch { saveError = error.localizedDescription }
  }
  /// Saves a copy of a project asset, with its files, under a new id.
  /// Puts a changed item in the place of the saved one it came from, or saves it as new when that one is gone.
  @discardableResult public func replace(_ id: UUID, with asset: Asset, from source: FileVault) throws -> Asset {
    guard library.assets.contains(where: { $0.id == id }) else { return try save(asset, from: source) }
    var a = asset; a.id = id
    try source.copy(a.files, to: vault)
    edit { l in if let i = l.assets.firstIndex(where: { $0.id == id }) { l.assets[i] = a } }
    return a
  }
  @discardableResult public func save(_ asset: Asset, from source: FileVault) throws -> Asset {
    var a = asset; a.id = UUID()
    try source.copy(a.files, to: vault)
    edit { $0.assets.append(a) }
    return a
  }
}
