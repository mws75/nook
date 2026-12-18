import AppKit
import DesignCore
import Observation
import PlanKit
import simd

enum PlanTool: Hashable { case select, room, wall, measure, fixtures, opening(Opening.Kind), calibrate, moveImage }
enum PlanPick: Hashable { case corner(UUID), wall(UUID), opening(UUID), room(UUID), fixture(UUID) }

/// Keys held during a pointer event. Option turns snapping off.
struct PointerKeys { var option = false, shift = false, command = false }

/// Everything the plan editor does, free of views so it can be driven by tests.
@MainActor @Observable final class PlanEditor {
  let session: ProjectSession, workspace: Workspace, library: LibraryStore
  init(session: ProjectSession, workspace: Workspace, library: LibraryStore) {
    self.session = session; self.workspace = workspace; self.library = library
  }
  /// Kept out of init, which runs inside the parent's body and would tie it to every plan change.
  func prepare() {
    newHeight = plan.walls.first?.height ?? 2.6
    if plan.walls.isEmpty && plan.underlay == nil { tool = .room }
    workspace.cancelMove = { [weak self] in self?.cancelCarry() ?? false }
  }
  func finish() { _ = cancelCarry(); workspace.cancelMove = nil }

  // Viewport: screen = plan * scale + offset, both y down.
  var scale = 60.0
  var offset = Vec2(400, 300)
  var size = CGSize(width: 800, height: 600)
  @ObservationIgnored var fitted = false

  var tool: PlanTool = .select { didSet { if tool != oldValue { toolChanged(from: oldValue) } } }
  var selection: PlanPick? { didSet { if case .room(let r) = selection { workspace.room = r }; if selection != oldValue { moveEnd = true } } }
  var hover: PlanPick?
  /// Corners placed so far in the current run of walls.
  var chain: [Vec2] = []
  var snap: PlanSnap.Result?
  var typed = ""
  var ghost: Opening?
  var pointer: Vec2?
  var newThickness = 0.12
  var newHeight = 2.6
  /// Lengths while drawing are between wall faces (what a tape measures) rather than wall centres.
  var insideLengths = true
  /// Measurement being typed on the canvas.
  var editing: InsideDimension?
  var moveEnd = true

  // Rooms, see Designer.swift
  var newRoom = NewRoom()
  /// Rectangle being drawn with the room tool.
  var box: RoomBox?
  /// A room on the pointer: a new one, a copy, or one being moved.
  var carry: Carry?
  /// Distance being measured.
  var tape: Tape?

  /// Moving a wall leaves the rest of its straight line where it is. Holding Command does the same once.
  var partOnly = false

  // Fixtures, see Fixtures.swift
  /// What dragging along a wall makes.
  var run = Fixtures.Run.counter
  var carriedFixture: FixtureCarry?
  var stroke: Stroke?
  /// Where the pointer would start a run.
  var strokeHint: Stroke?
  /// Outlines of the design's furniture, for reference.
  var showFurniture = true

  // Snapping
  var snapping = true
  /// Grid step picked by the user. Nil follows the zoom.
  var gridChoice: Double?
  /// Turns a window point into a canvas point, or nil outside it.
  @ObservationIgnored var onCanvas: (CGPoint) -> CGPoint? = { _ in nil }
  @ObservationIgnored var focusCanvas: () -> Void = {}

  // Image
  var image: CGImage?
  @ObservationIgnored var imageFile: String?
  var calibration = Calibration()
  var pendingScale: PendingScale?
  var draft: DraftReview?
  var finding = false
  /// Detection run quietly after an import: gives the overall size check and any printed scale.
  var quiet: (file: String, draft: PlanDraft)?
  @ObservationIgnored var detection: Task<Void, Never>?

  var sheet: Sheet?
  enum Sheet: String, Identifiable { case saved, save; var id: String { rawValue } }

  var plan: FloorPlan { session.project.plan }
  @ObservationIgnored private var cached: PlanShape?
  var shape: PlanShape {
    let p = carry?.rest ?? plan
    if let c = cached, c.plan == p { return c }
    let s = PlanShape(p); cached = s; return s
  }
  var units: UnitSystem { session.project.units }
  func text(_ m: Double) -> String { Length.format(m, units) }

  // MARK: Edits

  func edit(_ name: String, coalesce: String? = nil, _ body: (inout FloorPlan) -> Void) {
    session.edit(name, coalesce: coalesce) { p in
      let old = p.plan
      body(&p.plan)
      Fixtures.follow(&p.designs, from: old, to: p.plan)
      PlanEdits.carryFinishes(from: old, to: p.plan, in: &p.designs)
    }
    tidySelection()
  }
  /// Drops references to things that no longer exist, after edits and undo.
  func tidySelection() {
    let p = plan
    func alive(_ k: PlanPick?) -> Bool {
      switch k {
      case .corner(let i): p.corner(i) != nil
      case .wall(let i): p.wall(i) != nil
      case .opening(let i): p.openings.contains { $0.id == i }
      case .room(let i): p.room(i) != nil
      case .fixture(let i): fixture(i) != nil
      case nil: true
      }
    }
    if !alive(selection) { selection = nil }
    if !alive(hover) { hover = nil }
    while chain.count > 1, let l = chain.last, !p.corners.contains(where: { simd_distance($0.position, l) < 0.02 }) { chain.removeLast() }
    if let e = editing, p.corner(e.from) == nil || p.corner(e.to) == nil { editing = nil }
  }

  private func toolChanged(from old: PlanTool) {
    chain = []; typed = ""; snap = nil; ghost = nil; hover = nil; editing = nil; box = nil; tape = nil; strokeHint = nil; cancelCarry()
    if tool != .select { if case .opening = tool {} else { selection = nil } }
    if tool == .calibrate { calibration = Calibration() }
  }

  // MARK: Viewport

  func toScreen(_ p: Vec2) -> CGPoint { CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y) }
  func toPlan(_ p: CGPoint) -> Vec2 { (Vec2(p.x, p.y) - offset) / scale }
  func zoom(_ f: Double, at p: CGPoint) {
    let s = min(1200, max(6, scale * f)), q = toPlan(p)
    scale = s; offset = Vec2(p.x, p.y) - q * s
  }
  func zoomCentre(_ f: Double) { zoom(f, at: CGPoint(x: size.width / 2, y: size.height / 2)) }
  func pan(_ d: Vec2) { offset += d }

  func fit() {
    var pts = plan.segments.flatMap { $0.footprint.corners }
    if let u = plan.underlay { pts += imageCorners(u) }
    guard let f = pts.first, size.width > 50, size.height > 50 else { scale = 60; offset = Vec2(size.width / 2, size.height / 2); return }
    let lo = pts.reduce(f) { simd_min($0, $1) }, hi = pts.reduce(f) { simd_max($0, $1) }, d = simd_max(hi - lo, [0.5, 0.5])
    // Leave room for the banner above, and the hint and zoom buttons below.
    let top = 64.0, bottom = 68.0, side = 40.0
    scale = min(400, max(6, min((size.width - 2 * side) / d.x, (size.height - top - bottom) / d.y)))
    let middle = Vec2(size.width / 2, top + (size.height - top - bottom) / 2)
    offset = middle - (lo + hi) * (scale / 2)
  }
  func resized(_ s: CGSize) {
    guard s != size || !fitted, s.width > 50, s.height > 50 else { return }
    let old = size
    size = s
    if fitted { offset += Vec2(Double(s.width - old.width), Double(s.height - old.height)) * 0.5 } else { fitted = true; fit() }
  }

  /// Grid step for snapping: the finest round step that is at least 5 points on screen. Fine when tracing, so the image wins.
  var gridStep: Double {
    let steps = gridSteps
    if let g = gridChoice, steps.contains(g) { return g }
    let s = steps.first { $0 * scale >= 5 } ?? steps[steps.count - 1]
    return plan.underlay == nil ? s : min(s, steps[0])
  }
  var gridSteps: [Double] { units == .metric ? [0.01, 0.05, 0.1, 0.25, 0.5] : [1, 3, 6, 12, 24].map { $0 * Length.inch } }
  /// Option does the opposite of the snap switch.
  func snaps(_ k: PointerKeys) -> Bool { snapping != k.option }
  var bias: Double { insideLengths ? newThickness : 0 }
  func snapOptions(_ k: PointerKeys, reach: Double = 10) -> PlanSnap.Options { .init(reach: reach / scale, grid: gridStep, lengthBias: bias, enabled: snaps(k)) }

  // MARK: Pointer

  @ObservationIgnored private var drag: Drag?
  private enum Drag {
    case pending(PlanPick, at: CGPoint, plan: FloorPlan)
    case moving(PlanPick, from: Vec2, plan: FloorPlan, designs: [Design])
    case calibrate(Int)
    case image(from: Vec2, underlay: Underlay)
    case wall(CGPoint, moved: Bool), box(CGPoint, moved: Bool), tape(CGPoint), carry, stroke, pan(CGPoint)
  }
  func beginCalibrationDrag(_ i: Int) { drag = .calibrate(i) }
  var dragging: Bool { if case .moving = drag { true } else { false } }

  func pointerMoved(_ at: CGPoint, _ k: PointerKeys = .init()) {
    let p = toPlan(at)
    pointer = p
    if carrying { moveCarried(p, k); return }
    switch tool {
    case .fixtures:
      let h = grabbable(at: p).map { PlanPick.fixture($0.id) }
      if h != hover { hover = h }
      strokeHint = h == nil ? strokeStart(p, k) : nil
    case .room: moveBox(p, k)
    case .measure: moveTape(p, k)
    case .select: let h = pick(at); if h != hover { hover = h }
    case .wall: snap = snapForWall(p, k)
    case .opening(let kind):
      if case .opening(let id)? = pick(at) { ghost = nil; hover = .opening(id) } else { hover = nil; ghost = ghostOpening(kind, p) }
    default: break
    }
  }
  func pointerLeft() { pointer = nil; strokeHint = nil; snap = chain.isEmpty && box == nil ? nil : snap; ghost = nil; hover = nil }

  func pointerDown(_ at: CGPoint, clicks: Int = 1, _ k: PointerKeys = .init()) {
    let p = toPlan(at)
    pointer = p; editing = nil
    if draft != nil { toggleDraft(at); return }
    if carrying { moveCarried(p, k); dropCarried(); return }
    switch tool {
    case .fixtures:
      strokeHint = nil
      if let f = grabbable(at: p) { selection = .fixture(f.id); drag = .pending(.fixture(f.id), at: at, plan: plan); return }
      selection = nil
      stroke = strokeStart(p, k)
      if stroke != nil { drag = .stroke } else if plan.rooms.isEmpty { workspace.toast = "Draw a room first, then add counters and fixtures to it." } else { drag = .pan(at) }
    case .room:
      if box == nil { selection = nil; moveBox(p, k); box = snap.map { RoomBox(a: $0.point, b: $0.point) }; drag = .box(at, moved: false) } else { moveBox(p, k); finishBox() }
    case .measure:
      moveTape(p, k)
      if let t = tape, !t.done { tape?.done = true } else { tape = snap.map { Tape(a: $0.point, b: $0.point) }; drag = .tape(at) }
    case .wall:
      if clicks > 1 { endChain(); return }
      place(snapForWall(p, k).point)
      if !chain.isEmpty { drag = .wall(at, moved: false) }
    case .opening(let kind):
      if case .opening(let id)? = pick(at) { selection = .opening(id); drag = .pending(.opening(id), at: at, plan: plan); return }
      guard let o = ghostOpening(kind, p) else { workspace.toast = plan.walls.isEmpty ? "Draw a wall first, then add doors and windows to it." : "Point at a wall with enough free space."; return }
      edit("Add \(Self.name(kind).lowercased())") { PlanEdits.setOpening(&$0, o) }
      ghost = nil; selection = .opening(o.id); drag = .pending(.opening(o.id), at: at, plan: plan)
    case .calibrate: calibrateDown(p)
    case .moveImage: if let u = plan.underlay { session.beginInteraction("Move image"); drag = .image(from: p, underlay: u) }
    case .select:
      if let d = dimension(at: at) { selection = .room(d.room); editing = d; return }
      let hit = pick(at)
      if clicks > 1, case .room(let r)? = hit { selection = .room(r); renameRequest += 1; return }
      selection = hit
      drag = hit.map { .pending($0, at: at, plan: plan) } ?? .pan(at)
    }
  }
  /// Increment to focus the room name field.
  var renameRequest = 0

  func pointerDragged(_ at: CGPoint, _ k: PointerKeys = .init()) {
    let p = toPlan(at)
    pointer = p
    func far(_ s: CGPoint, _ d: Double) -> Bool { hypot(at.x - s.x, at.y - s.y) > d }
    if case .pending(.room(let r), let start, _) = drag {
      // A room takes a firmer pull than a wall, so a sloppy click never shifts it.
      guard far(start, 7) else { return }
      drag = liftRoom(r, at: toPlan(start)) ? .carry : nil
    }
    if case .pending(.fixture(let f), let start, _) = drag {
      guard far(start, 4) else { return }
      liftFixture(f, at: toPlan(start)); drag = .carry
    }
    if case .pending(let pick, let start, let base) = drag, far(start, 3) {
      session.beginInteraction(pick.moveName); drag = .moving(pick, from: toPlan(start), plan: base, designs: session.project.designs)
    }
    switch drag {
    case .moving(let pick, let from, let base, var designs):
      let next = moved(pick, from: from, to: p, base, k)
      Fixtures.follow(&designs, from: base, to: next)
      session.updateInteraction { $0.plan = next; $0.designs = designs }
    case .calibrate(let i): if let u = plan.underlay { calibration.move(i, to: u.pixel(planPoint: p)) }
    case .carry: moveCarried(p, k)
    case .stroke: moveStroke(p, k)
    case .wall(let s, let moved): if moved || far(s, 6) { drag = .wall(s, moved: true); if !chain.isEmpty { snap = snapForWall(p, k) } }
    case .box(let s, let moved): if moved || far(s, 6) { drag = .box(s, moved: true); moveBox(p, k) }
    case .tape: moveTape(p, k)
    case .pan(let s): pan([at.x - s.x, at.y - s.y]); drag = .pan(at)
    case .image(let from, let u): session.updateInteraction { $0.plan.underlay = u; $0.plan.underlay?.origin = u.origin + p - from }
    default: break
    }
  }
  func pointerUp(_ at: CGPoint) {
    switch drag {
    case .moving(_, _, let base, _):
      session.updateInteraction { PlanEdits.carryFinishes(from: base, to: $0.plan, in: &$0.designs) }
      session.endInteraction(); tidySelection()
    case .image: session.endInteraction()
    case .carry: dropCarried()
    case .stroke: finishStroke()
    case .wall(_, moved: true): if !chain.isEmpty, let s = snap { place(s.point); endChain() }
    case .box(_, moved: true): finishBox()
    case .tape(let s): if hypot(at.x - s.x, at.y - s.y) > 6 { tape?.done = true }
    default: break
    }
    drag = nil; snap = tool == .wall || tool == .room || tool == .measure ? snap : nil
    if tool == .calibrate { calibration.released(slip: 6 / scale / (plan.underlay?.metresPerPixel ?? 1)) }
  }

  private func moved(_ pick: PlanPick, from: Vec2, to p: Vec2, _ base: FloorPlan, _ k: PointerKeys) -> FloorPlan {
    var next = base
    switch pick {
    case .corner(let id):
      guard let c = base.corner(id) else { break }
      let s = PlanSnap.snap(c + p - from, ignoring: [id], in: base, snapOptions(k))
      snap = s; PlanEdits.moveCorner(&next, id, to: s.point)
    case .wall(let id):
      guard let s = base.wall(id).flatMap({ base.segment($0) }) else { break }
      let d = simd_dot(p - from, s.normal(.a))
      if k.command || partOnly { PlanEdits.pushWall(&next, id, by: wallShift(base, s, d, k, PlanEdits.part(base, id))) } else { PlanEdits.moveWall(&next, id, by: wallShift(base, s, d, k)) }
    case .opening(let id):
      guard var o = base.openings.first(where: { $0.id == id }), let s = base.wall(o.wall).flatMap({ base.segment($0) }) else { break }
      let target = s.point(at: o.offset) + p - from
      // Stay on this wall unless the pointer is clearly at another one.
      let near = PlanSnap.nearestWall(base, to: p, within: 14 / scale), same = simd_distance(Geo.closest(on: s.a, s.b, to: p).point, p) < 30 / scale
      if !same, let near, near.segment.id != s.id { o.wall = near.segment.id; o.offset = near.offset; o.swing = near.segment.side(of: p) }
      else { o.offset = simd_dot(target - s.a, s.direction) }
      if snaps(k), let t = next.wall(o.wall).flatMap({ next.segment($0) }) { o.offset = snapOffset(next, o, t) }
      PlanEdits.setOpening(&next, o)
    case .room, .fixture: break
    }
    return next
  }
  private func wallShift(_ base: FloorPlan, _ s: WallSegment, _ d: Double, _ k: PointerKeys, _ part: Set<UUID>? = nil) -> Double {
    guard snaps(k) else { return d }
    let n = s.normal(.a), run = part ?? PlanEdits.straightRun(base, s.id)
    let mine = Set(base.walls.filter { run.contains($0.id) }.flatMap { [$0.start, $0.end] })
    let lines = base.corners.filter { !mine.contains($0.id) }.map { simd_dot($0.position - s.a, n) } + [0]
    if let l = lines.min(by: { abs($0 - d) < abs($1 - d) }), abs(l - d) < 7 / scale { return l }
    return (d / gridStep).rounded() * gridStep
  }
  /// Snaps an opening to the middle of its wall, or so its distance from the corner is round.
  private func snapOffset(_ p: FloorPlan, _ o: Opening, _ s: WallSegment) -> Double {
    let g = gaps(p, o, s)
    if abs(o.offset - g.middle) < 8 / scale { return g.middle }
    return ((g.before / gridStep).rounded() * gridStep) + g.low + o.width / 2
  }
  /// Free wall between an opening and the corners on each side.
  func gaps(_ p: FloorPlan, _ o: Opening, _ s: WallSegment) -> (before: Double, after: Double, low: Double, middle: Double) {
    let w = p.wall(s.id)
    func reach(_ c: UUID?) -> Double {
      p.walls.filter { $0.id != s.id && ($0.start == c || $0.end == c) }.compactMap { p.segment($0) }
        .filter { abs(Geo.cross($0.direction, s.direction)) > 0.1 }.map { $0.thickness / 2 }.max() ?? 0
    }
    let low = reach(w?.start), high = s.length - reach(w?.end)
    return (o.offset - o.width / 2 - low, high - o.offset - o.width / 2, low, (low + high) / 2)
  }

  // MARK: Drawing walls

  private func snapForWall(_ p: Vec2, _ k: PointerKeys) -> PlanSnap.Result {
    guard k.shift, let a = chain.last else { return PlanSnap.snap(p, from: chain.last, in: plan, snapOptions(k)) }
    // Shift keeps the wall level or upright whatever is nearby.
    let flat = abs(p.x - a.x) >= abs(p.y - a.y)
    func level(_ q: Vec2) -> Vec2 { flat ? [q.x, a.y] : [a.x, q.y] }
    var r = PlanSnap.snap(level(p), from: a, in: plan, snapOptions(k))
    r.point = level(r.point)
    return r
  }

  /// Length to show for the wall being drawn.
  var liveLength: Double? {
    guard let a = chain.last, let b = snap?.point else { return nil }
    return max(0, simd_distance(a, b) - bias)
  }
  func place(_ p: Vec2) {
    typed = ""
    guard let last = chain.last else { chain = [p]; return }
    guard simd_distance(last, p) >= PlanEdits.shortestWall else { return }
    let rooms = plan.rooms.count, closes = chain.dropLast().contains { simd_distance($0, p) < 0.02 }
    edit("Draw wall") { PlanEdits.addWalls(&$0, [last, p], thickness: newThickness, height: newHeight) }
    if plan.rooms.count > rooms || closes {
      endChain(); nameRooms(new: plan.rooms.count - rooms)
      if plan.rooms.count > rooms { workspace.toast = plan.rooms.count == 1 ? "That closes your first room. Keep drawing, or add doors and windows." : "Room added" }
    } else { chain.append(p); snap = nil }
  }
  /// Uses names printed on the picture for rooms that were just closed.
  private func nameRooms(new: Int) {
    guard new > 0, let u = plan.underlay, let d = quiet, d.file == u.file else { return }
    let named = d.draft.labels.compactMap { l in l.kind.flatMap { k in plan.room(at: u.planPoint(pixel: l.center)).map { ($0, k) } } }.filter { PlanNames.isAutomatic($0.0.name) && $0.0.kind != $0.1 }
    // One label per room, or the name would be a guess while the home is still one big outline.
    let clear = named.filter { n in named.filter { $0.0.id == n.0.id }.count == 1 }
    if !clear.isEmpty { edit("Draw wall", coalesce: "name") { p in for (r, k) in clear { PlanEdits.setKind(&p, r.id, k) } } }
  }
  func endChain() { chain = []; typed = ""; snap = nil }
  private func commitTyped() {
    guard let last = chain.last, let dir = snap.map({ $0.point - last }), simd_length(dir) > 1e-6 else { return }
    guard let v = Length.parse(typed, bare: units == .imperial ? .feet : .metres), v > 0.05, v < 100 else { workspace.toast = "Type a length such as \(units == .imperial ? "12'6\"" : "3.8 m")."; return }
    place(last + simd_normalize(dir) * (v + bias))
  }

  // MARK: Openings

  static func name(_ k: Opening.Kind) -> String { switch k { case .door: "Door"; case .frenchDoor: "French doors"; case .slidingDoor: "Sliding door"; case .window: "Window"; case .passage: "Opening" } }

  func ghostOpening(_ kind: Opening.Kind, _ p: Vec2) -> Opening? {
    guard let w = PlanSnap.nearestWall(plan, to: p, within: 26 / scale) else { return nil }
    var o = Opening(wall: w.segment.id, kind: kind, offset: w.offset)
    o.swing = w.segment.side(of: p)
    o.offset = snapOffset(plan, o, w.segment)
    // Hinge on the side nearer a corner, so the door opens against a wall.
    let g = gaps(plan, o, w.segment); o.hingeAtStart = g.before <= g.after
    guard let f = PlanEdits.fit(plan, o), abs(f.offset - w.offset) < 1.5 else { return nil }
    return f
  }

  // MARK: Keyboard

  /// Returns false when the key means nothing here.
  func key(_ chars: String, code: UInt16, _ k: PointerKeys = .init()) -> Bool {
    if k.command { return false }
    if designerKey(chars, code: code) { return true }
    switch code {
    case 53: escape(); return true
    case 36, 76:
      if tool == .wall, !chain.isEmpty { typed.isEmpty ? endChain() : commitTyped(); return true }
      return false
    case 51, 117:
      if tool == .wall, !typed.isEmpty { typed.removeLast(); return true }
      if tool == .wall, !chain.isEmpty { if chain.count > 1 { session.undo(); tidySelection() } else { endChain() }; return true }
      deleteSelection(); return true
    case 123...126:
      let step = (units == .metric ? 0.01 : Length.inch) * (k.shift ? 10 : 1)
      nudge([[-step, 0], [step, 0], [0, step], [0, -step]][Int(code) - 123]); return true
    default: break
    }
    if tool == .wall, !chain.isEmpty, let c = chars.first, c.isNumber || "'\"./ ”’cmftin".contains(c), !(typed.isEmpty && !c.isNumber && c != ".") { typed.append(c); return true }
    switch chars.lowercased() {
    case "v": tool = .select
    case "w": tool = .wall
    case "r": tool = .room
    case "m": tool = .measure
    case "c": tool = .fixtures
    case "d": tool = .opening(.door)
    case "n": tool = .opening(.window)
    case "o": tool = .opening(.passage)
    case "0", "f": fit()
    case "+", "=": zoomCentre(1.25)
    case "-": zoomCentre(0.8)
    default: return false
    }
    return true
  }
  private func escape() {
    if cancelCarry() { drag = nil } else if box != nil { box = nil; typed = ""; drag = nil } else if tape != nil { tape = nil; drag = nil }
    else if draft != nil { draft = nil } else if editing != nil { editing = nil } else if case .moving = drag { session.cancelInteraction(); drag = nil; snap = nil }
    else if !typed.isEmpty { typed = "" } else if !chain.isEmpty { endChain() } else if tool != .select { tool = .select } else { selection = nil }
  }
  private func nudge(_ d: Vec2) {
    guard let selection else { return }
    let name = selection.moveName
    switch selection {
    case .corner(let id): if let c = plan.corner(id) { edit(name, coalesce: "nudge") { PlanEdits.moveCorner(&$0, id, to: c + d) } }
    case .wall(let id):
      if let s = plan.wall(id).flatMap({ plan.segment($0) }) { let m = simd_dot(d, s.normal(.a)); if abs(m) > simd_length(d) * 0.5 { edit(name, coalesce: "nudge") { PlanEdits.moveWall(&$0, id, by: m) } } }
    case .opening(let id):
      if var o = plan.openings.first(where: { $0.id == id }), let s = plan.wall(o.wall).flatMap({ plan.segment($0) }) {
        o.offset += simd_dot(d, s.direction); edit(name, coalesce: "nudge") { PlanEdits.setOpening(&$0, o) }
      }
    case .fixture(let id): editFixture(id, name, coalesce: "nudge") { $0.position += d }
    case .room: break
    }
  }
  func deleteSelection() {
    switch selection {
    case .corner(let id):
      var ok = true
      edit("Delete corner") { ok = PlanEdits.deleteCorner(&$0, id) }
      if !ok { workspace.toast = "Several walls meet at this corner. Delete one of the walls instead." }
    case .wall(let id): edit("Delete wall") { PlanEdits.deleteWalls(&$0, [id]) }
    case .opening(let id): edit("Delete \(Self.name(plan.openings.first { $0.id == id }?.kind ?? .door).lowercased())") { $0.openings.removeAll { $0.id == id } }
    case .room(let id):
      let w = PlanEdits.ownWalls(plan, room: id)
      if w.isEmpty { workspace.toast = "All of this room's walls are shared with other rooms. Delete a wall to join them." }
      else { edit("Delete room") { PlanEdits.deleteWalls(&$0, w) } }
    case .fixture(let id): deleteFixture(id)
    case nil: break
    }
  }

  // MARK: Finding things

  func pick(_ at: CGPoint) -> PlanPick? {
    let p = toPlan(at), px = 1 / scale
    // Fixtures stand right against walls, so inside one's outline only the wall itself comes first.
    if let f = fixture(at: p), !plan.segments.contains(where: { $0.footprint.contains(p) }) { return .fixture(f.id) }
    if let c = plan.corners.min(by: { simd_distance($0.position, p) < simd_distance($1.position, p) }), simd_distance(c.position, p) < 9 * px { return .corner(c.id) }
    if let w = PlanSnap.nearestWall(plan, to: p, within: 6 * px) {
      if let o = plan.openings(on: w.segment.id).first(where: { abs($0.offset - w.offset) <= $0.width / 2 }) { return .opening(o.id) }
      return .wall(w.segment.id)
    }
    return plan.room(at: p).map { .room($0.id) }
  }

  struct DimensionLabel { var dimension: InsideDimension, text: NSAttributedString, size: CGSize, center: CGPoint, angle: Double, a: CGPoint, b: CGPoint }

  /// Inside measurements that fit on screen, without repeating equal opposite walls.
  func dimensionLabels(_ color: NSColor = .labelColor) -> [DimensionLabel] {
    var out: [DimensionLabel] = []
    let fixtures = shownItems.filter { $0.asset.isFixture && $0.asset.support == .floor && $0.asset.category != .bath && $0.asset.type != "kitchen_island" }
    for r in shape.rooms {
      var shown: [(Vec2, Double)] = []
      for d in r.dimensions where d.length > 0.05 {
        let u = (d.b - d.a) / d.length, focus = isFocus(d)
        if !focus && shown.contains(where: { abs(Geo.cross($0.0, u)) < 0.02 && abs($0.1 - d.length) < 0.006 }) { continue }
        let t = NSAttributedString(string: text(d.length), attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: focus ? .bold : .medium), .foregroundColor: color])
        let s = t.size(), run = d.length * scale
        guard run > s.width + (focus ? 2 : 22) else { continue }
        shown.append((u, d.length))
        let n = Vec2(-u.y, u.x)
        // In front of any counter along the wall rather than across it.
        let behind = fixtures.filter { f in (3...5).contains { f.footprint.contains(d.a + (d.b - d.a) * (Double($0) / 8) + n * 0.15) } }.map { f in f.footprint.corners.map { simd_dot($0 - d.a, n) }.max() ?? 0 }.max() ?? 0
        let inward = n * (behind * scale + 13), a = toScreen(d.a), b = toScreen(d.b)
        var angle = atan2(u.y, u.x)
        if angle > .pi / 2 - 0.01 { angle -= .pi } else if angle <= -.pi / 2 - 0.01 { angle += .pi }
        out.append(.init(dimension: d, text: t, size: s, center: CGPoint(x: (a.x + b.x) / 2 + inward.x, y: (a.y + b.y) / 2 + inward.y), angle: angle,
                         a: CGPoint(x: a.x + inward.x, y: a.y + inward.y), b: CGPoint(x: b.x + inward.x, y: b.y + inward.y)))
      }
    }
    return out
  }
  private func isFocus(_ d: InsideDimension) -> Bool {
    switch selection { case .wall(let w): d.walls.contains(w); case .room(let r): d.room == r; case .corner(let c): d.from == c || d.to == c; default: false }
  }
  func dimension(at: CGPoint) -> InsideDimension? {
    dimensionLabels().first { l in
      let q = Geo.rotate(Vec2(at.x - l.center.x, at.y - l.center.y), l.angle), w = Double(l.size.width), h = Double(l.size.height)
      return abs(q.x) < w / 2 + 5 && abs(q.y) < h / 2 + 2
    }?.dimension
  }
  func setDimension(_ d: InsideDimension, _ v: Double) {
    edit("Set wall length") { PlanMetrics.set(d, to: v, moveEnd: moveEnd, in: &$0) }
    editing = nil
  }
}

extension PlanPick {
  var moveName: String { switch self { case .corner: "Move corner"; case .wall: "Move wall"; case .opening: "Move opening"; case .room: "Move room"; case .fixture: "Move fixture" } }
}
