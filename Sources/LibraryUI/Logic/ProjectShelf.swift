import DesignCore
import Foundation

struct ProjectInfo: Identifiable, Sendable {
  var url: URL
  var modified: Date
  /// Nil when the file cannot be read.
  var project: Project?
  var problem: String?
  var id: URL { url }
  var name: String { project?.name ?? url.deletingPathExtension().lastPathComponent }
}

/// Projects in Nook's folder plus ones opened from elsewhere.
struct ProjectShelf: Sendable {
  var folder = AppFolders.projects
  var elsewhere = AppFolders.root.appending(path: "opened-elsewhere.json")

  func list() -> [ProjectInfo] {
    let inside = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    var seen: Set<String> = []
    return (inside + remembered()).filter { $0.pathExtension.lowercased() == ProjectFile.ext && seen.insert($0.standardizedFileURL.path.lowercased()).inserted }
      .map(Self.info).sorted { $0.modified > $1.modified }
  }
  static func info(_ url: URL) -> ProjectInfo {
    do {
      let p = try ProjectFile.read(url)
      return ProjectInfo(url: url, modified: p.modified, project: p)
    } catch {
      let json = url.appending(path: "project.json").path
      let date = (try? FileManager.default.attributesOfItem(atPath: json))?[.modificationDate] as? Date
      return ProjectInfo(url: url, modified: date ?? .distantPast, problem: (error as? ProjectError)?.errorDescription ?? "This file is damaged and cannot be read.")
    }
  }
  private func remembered() -> [URL] {
    guard let d = try? Data(contentsOf: elsewhere), let paths = try? JSONDecoder().decode([String].self, from: d) else { return [] }
    return paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(filePath: $0) }
  }
  func remember(_ url: URL) {
    guard url.deletingLastPathComponent().standardizedFileURL.path != folder.standardizedFileURL.path else { return }
    let paths = [url.path] + remembered().map(\.path).filter { $0 != url.path }
    try? FileManager.default.createDirectory(at: elsewhere.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? JSONEncoder().encode(Array(paths.prefix(30))).write(to: elsewhere, options: .atomic)
  }

  private func free(_ name: String, in dir: URL) -> URL {
    let base = Self.fileName(name)
    var u = dir.appending(path: "\(base).\(ProjectFile.ext)"), n = 2
    while FileManager.default.fileExists(atPath: u.path) { u = dir.appending(path: "\(base) \(n).\(ProjectFile.ext)"); n += 1 }
    return u
  }
  static func fileName(_ name: String) -> String {
    let s = name.map { "/:\\".contains($0) || $0.isNewline ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespaces)
    let t = s.hasPrefix(".") ? "-" + s.dropFirst() : s
    return t.isEmpty ? "Untitled" : String(t.prefix(120))
  }
  @discardableResult func rename(_ url: URL, to name: String) throws -> URL {
    var p = try ProjectFile.read(url)
    p.name = name
    try ProjectFile.write(p, to: url)
    guard Self.fileName(name) != url.deletingPathExtension().lastPathComponent else { return url }
    let dir = url.deletingLastPathComponent(), target: URL
    // A change of capitals only is the same file on a Mac disk.
    if Self.fileName(name).lowercased() == url.deletingPathExtension().lastPathComponent.lowercased() { target = dir.appending(path: "\(Self.fileName(name)).\(ProjectFile.ext)") }
    else { target = free(name, in: dir) }
    try FileManager.default.moveItem(at: url, to: target)
    remember(target)
    return target
  }
  @discardableResult func duplicate(_ url: URL) throws -> URL {
    var p = try ProjectFile.read(url)
    p.id = UUID(); p.name += " copy"; p.created = Date(); p.modified = Date()
    let dir = url.deletingLastPathComponent(), target = free(p.name, in: dir)
    try FileManager.default.copyItem(at: url, to: target)
    try ProjectFile.write(p, to: target)
    remember(target)
    return target
  }
  @discardableResult func trash(_ url: URL) throws -> URL? {
    var moved: NSURL?
    try FileManager.default.trashItem(at: url, resultingItemURL: &moved)
    return moved as URL?
  }

  /// New project whose plan needs image files beside it: from a saved plan or a plan picture.
  @MainActor func create(_ project: Project, files: [(name: String, from: FileVault)] = []) throws -> URL {
    let s = try ProjectSession.create(project, in: folder)
    for f in files { try f.from.copy([f.name], to: s.vault) }
    return s.url
  }
  /// The picture is stored whole-page as PNG or its original format; the scale is a guess until the user sets it.
  @MainActor func create(planImage data: Data, ext: String, pixels: Vec2, name: String, units: UnitSystem) throws -> URL {
    var p = Project(name: name)
    p.units = units
    let s = try ProjectSession.create(p, in: folder), file = try s.vault.add(data, ext: ext)
    p.plan.underlay = Underlay(file: file, pixelSize: pixels, metresPerPixel: 12 / max(pixels.x, pixels.y, 1))
    try ProjectFile.write(p, to: s.url)
    return s.url
  }
}
