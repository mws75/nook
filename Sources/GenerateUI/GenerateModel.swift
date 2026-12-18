import CoreGraphics
import DesignCore
import Foundation
import Observation

/// Pieces the user picked by hand, with how many of each.
struct Pick: Identifiable, Hashable { var asset: Asset, count: Int; var id: UUID { asset.id } }

@MainActor @Observable final class GenerateModel {
  enum Mode: String, CaseIterable { case room, home; var title: String { self == .room ? "One room" : "Whole home" } }
  enum Colours: Hashable { case board, current, style, library(UUID), none }

  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  var mode = Mode.room { didSet { if mode != oldValue { followBoard() } } }
  var room: UUID?
  var automatic = true
  var picks: [Pick] = []
  var colours = Colours.style
  var style: DesignStyle?
  var preferences = LayoutPreferences()
  var keep = Keep.locked
  var useSaved = false

  private(set) var ideas: [Idea] = []
  /// What the ideas were made for, so the heading stays right when the panel changes.
  private(set) var ideasMode = Mode.room
  private(set) var ideasRoom: UUID?
  var selected: UUID?
  private(set) var running = false
  private(set) var progress = 0.0
  private(set) var status = ""
  private(set) var message: String?
  private(set) var pictures: [String: CGImage] = [:]
  private(set) var pictureMissing: Set<String> = []
  private var seed: UInt64 = 1
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var drawing: Set<String> = []
  @ObservationIgnored private var boardImages = 0
  @ObservationIgnored private var planMade: FloorPlan?
  /// Pieces the ideas were arranged around, and those that came from applying one, which the next idea may replace.
  @ObservationIgnored private var around: [PlacedItem] = []
  @ObservationIgnored private var keepMade = Keep.locked
  @ObservationIgnored private var applied: Set<UUID> = []

  /// Leaving the screen and coming back keeps the ideas.
  private static var last: GenerateModel?
  static func forget() { last?.cancel(); last = nil }
  static func shared(_ s: ProjectSession, _ w: Workspace, _ l: LibraryStore) -> GenerateModel {
    if let m = last, m.session === s, m.workspace === w { m.refresh(); return m }
    last?.cancel()
    let m = GenerateModel(s, w, l); last = m
    return m
  }
  init(_ s: ProjectSession, _ w: Workspace, _ l: LibraryStore) {
    session = s; workspace = w; library = l
    style = project.design.style ?? project.moodboard.style
    colours = project.moodboard.palette != nil ? .board : project.design.palette != nil ? .current : .style
    refresh()
  }

  var project: Project { session.project }
  var plan: FloorPlan { project.plan }
  var rooms: [Room] { plan.rooms }
  var roomNow: Room? { room.flatMap(plan.room) }
  var idea: Idea? { ideas.first { $0.id == selected } ?? ideas.first }
  var palette: Palette? {
    switch colours {
    case .board: project.moodboard.palette
    case .current: project.design.palette
    case .style: (style ?? .scandinavian).palette
    case .library(let id): library.library.palettes.first { $0.id == id }
    case .none: nil
    }
  }
  /// A whole home starts from the moodboard's pictures when there are any; one room needs a finished palette.
  private func followBoard() {
    boardImages = project.moodboard.images.count
    if mode == .home, boardImages > 0, colours == .style { colours = .board }
    if colours == .board, project.moodboard.palette == nil, mode == .room || boardImages == 0 { colours = .style }
  }
  /// Walls may have changed since the ideas were made.
  func refresh() {
    if project.moodboard.images.count != boardImages { followBoard() }
    if let r = workspace.room, plan.room(r) != nil { room = r }
    if room.flatMap(plan.room) == nil { room = (rooms.first { $0.kind == .living } ?? rooms.first)?.id }
    if let planMade, planMade.walls != plan.walls || planMade.corners != plan.corners || planMade.openings != plan.openings { clear(); message = "The floor plan changed, so the old ideas were cleared." }
    if planMade != nil, protected() != around { clear(); message = "The pieces to keep have changed, so the old ideas were cleared. Generate again to work around them." }
  }
  /// What must stay put now, by the rule the ideas were made with.
  private func protected() -> [PlacedItem] {
    let d = project.design, ids = ideasMode == .home ? plan.rooms.map(\.id) : [ideasRoom].compactMap { $0 }
    return ids.flatMap { Composer.kept(d, plan: plan, room: $0, keep: keepMade) }.filter { keepMade != .everything || !applied.contains($0.id) }
  }
  private func clear() { cancel(); ideas = []; selected = nil; pictures = [:]; pictureMissing = []; drawing = []; planMade = nil }

  // MARK: Choosing pieces

  func add(_ a: Asset, from vault: FileVault) {
    do { try vault.copy(a.files, to: session.vault) } catch { workspace.toast = "Could not copy that piece's files: \(error.localizedDescription)"; return }
    if let i = picks.firstIndex(where: { $0.asset == a }) { picks[i].count = min(12, picks[i].count + 1) } else { picks.append(Pick(asset: a, count: 1)) }
  }
  func count(_ a: Asset) -> Int { picks.first { $0.asset == a }?.count ?? 0 }
  func remove(_ a: Asset) {
    guard let i = picks.firstIndex(where: { $0.asset == a }) else { return }
    if picks[i].count > 1 { picks[i].count -= 1 } else { picks.remove(at: i) }
  }
  private var saved: [Asset] { useSaved ? library.library.assets : [] }
  /// Copies saved pieces' files in, dropping any that fail.
  private func usable(_ assets: [Asset]) -> [Asset] {
    assets.filter { a in a.files.isEmpty || a.files.allSatisfy { FileManager.default.fileExists(atPath: session.vault.url($0).path) } || (try? library.vault.copy(a.files, to: session.vault)) != nil }
  }
  func startFromSuggestion() {
    guard let room else { return }
    var out: [Pick] = []
    for a in usable(Composer.suggestion(plan: plan, room: room, style: style, saved: saved)) { if let i = out.firstIndex(where: { $0.asset == a }) { out[i].count += 1 } else { out.append(Pick(asset: a, count: 1)) } }
    picks = out
  }

  // MARK: Generating

  var canGenerate: Bool { !running && !rooms.isEmpty && (mode == .home || (roomNow != nil && (automatic || !picks.isEmpty))) }

  func generate(shuffle: Bool = false) {
    guard canGenerate else { return }
    if shuffle { seed = seed &* 6_364_136_223 &+ 1_442_695_040 }
    cancel(); clear(); message = nil
    running = true; progress = 0; planMade = plan
    let mode = mode, plan = plan, design = project.design, style = style, preferences = preferences, keep = keep, seed = seed, saved = usable(saved)
    ideasMode = mode; ideasRoom = room; keepMade = keep; applied = []; around = protected()
    if mode == .room, let r = roomNow {
      status = "Arranging the \(r.name.lowercased())"
      let kept = Composer.kept(design, plan: plan, room: r.id, keep: keep)
      let assets = automatic ? Composer.missing(Composer.suggestion(plan: plan, room: r.id, style: style, saved: saved), given: kept) : picks.flatMap { Array(repeating: $0.asset, count: $0.count) }
      let palette = palette
      task = Task {
        let found = await Composer.room(plan, r, design: design, assets: assets, keep: keep, palette: palette, style: style, preferences: preferences, seed: seed)
        guard !Task.isCancelled else { return }
        finish(found, none: "Nothing fitted. Try fewer pieces, or unlock some of the pieces already in the room.")
      }
    } else {
      let board = project.moodboard, vault = session.vault, chosen = colours == .style ? nil : palette, fromBoard = colours == .board
      status = board.images.isEmpty ? "Choosing colors" : "Looking at your pictures"
      task = Task {
        let seen = await Composer.inspiration(board, vault: vault)
        // A style picked in the panel wins over the one seen in the pictures.
        let look = style ?? seen.style, colours = chosen ?? (fromBoard ? seen.palette : nil)
        let all = Composer.directions(palette: colours, style: look), steps = Double(all.count * plan.rooms.count)
        var found: [Idea] = []
        for (k, d) in all.enumerated() {
          guard !Task.isCancelled else { return }
          status = "Designing \u{201C}\(d.title)\u{201D}"
          let done = Double(k * plan.rooms.count)
          if let i = await Composer.home(plan, direction: d, design: design, keep: keep, saved: saved, seed: seed &+ UInt64(k) &* 977, progress: { n in await self.advance((done + Double(n)) / steps) }) { found.append(i) }
        }
        guard !Task.isCancelled else { return }
        finish(found, none: "No room could be furnished. Check that the floor plan has closed rooms.")
      }
    }
  }
  private func advance(_ p: Double) { progress = p }
  private func finish(_ found: [Idea], none: String) {
    running = false; task = nil; ideas = found; selected = found.first?.id
    if found.isEmpty { message = none }
  }
  func cancel() { task?.cancel(); task = nil; running = false }

  // MARK: Results

  func design(_ i: Idea) -> Design { var d = project.design; i.apply(to: &d, plan: plan); return d }

  func apply(_ i: Idea) {
    refresh()
    guard ideas.contains(where: { $0.id == i.id }) else { return }
    let before = Set(project.design.items.map(\.id))
    if ideasMode == .home {
      var d = design(i)
      d.id = UUID(); d.name = i.title
      let names = Set(project.designs.map(\.name)); var n = 2
      while names.contains(d.name) { d.name = "\(i.title) \(n)"; n += 1 }
      session.edit("Super design") { $0.designs.append(d); $0.activeDesign = d.id }
      workspace.room = nil
      workspace.toast = "Saved as a new version, \u{201C}\(d.name)\u{201D}. Your earlier version is still there."
    } else {
      let name = roomName(ideasRoom)
      session.editDesign("Generate \(name.lowercased())") { i.apply(to: &$0, plan: plan) }
      workspace.room = ideasRoom
      workspace.toast = "\(name) furnished. Undo puts it back as it was."
    }
    applied.formUnion(project.design.items.map(\.id).filter { !before.contains($0) })
    workspace.selection = []; workspace.tool = .select; workspace.mode = .design; workspace.frameRequest += 1
  }
  func roomName(_ id: UUID?) -> String { id.flatMap(plan.room)?.name ?? "Room" }

  func picture(_ i: Idea, large: Bool) -> CGImage? { pictures["\(i.id)\(large)"] }
  func noPicture(_ i: Idea, large: Bool) -> Bool { workspace.preview == nil || pictureMissing.contains("\(i.id)\(large)") }
  /// Asks the renderer for a picture once. Without one the screen shows the plan drawing.
  func draw(_ i: Idea, large: Bool) async {
    let key = "\(i.id)\(large)"
    guard pictures[key] == nil, let preview = workspace.preview, drawing.insert(key).inserted else { return }
    var p = project
    p.design = design(i)
    let image = await preview(p, session.vault, ideasMode == .room ? ideasRoom : nil, large ? CGSize(width: 2160, height: 900) : CGSize(width: 612, height: 255))
    drawing.remove(key)
    guard ideas.contains(where: { $0.id == i.id }) else { return }
    if let image { pictures[key] = image } else { pictureMissing.insert(key) }
  }
}
