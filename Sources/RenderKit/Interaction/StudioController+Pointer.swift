import AppKit
import DesignCore
import Foundation
import simd

/// What a held button is doing.
enum Gesture {
  case none
  /// Pressed on an item; becomes a move after a few points.
  case press(item: UUID, hit: SIMD3<Float>, at: CGPoint, add: Bool)
  case pressEmpty(at: CGPoint, hit: PickHit?, add: Bool)
  case move(from: Vec2)
  case marquee(from: CGPoint, base: Set<UUID>)
  case look, pan
  case rotate(start: PlacedItem, riders: [PlacedItem], angle: Double)
  case rise(start: PlacedItem, riders: [PlacedItem], y: CGFloat, perPoint: Double)
  /// A tool already acted on press.
  case used
}

extension StudioController {
  static let slop: CGFloat = 4

  public func pointerMoved(_ p: CGPoint, _ m: InputModifiers, time: Double) {
    track(p, time)
    pointerInside = true
    if carry != nil { moveCarry(to: p, snapping: workspace.snapping && !m.contains(.option)); return }
    guard shownView != .walk || workspace.tool != .select else { return }
    let hit = scene.pick(camera.ray(p, size))
    var next = hit?.item
    switch workspace.tool {
    case .paint(let f): previewPaint(f, hit, room: m.contains(.shift)); next = nil
    case .measure: next = nil
    case .select where overlay.ring != nil || overlay.riser != nil: if handle(at: p) != nil { next = nil }
    default: break
    }
    if next != hover { hover = next; refreshHighlight() }
    updateCursor()
    if workspace.tool == .measure, measure.count == 1 { redraw() }
  }
  public func pointerExited() {
    pointerInside = false
    if hover != nil { hover = nil; refreshHighlight() }
    if case .paint = workspace.tool { scene.previewSurfaces(walls: [], floor: nil, finish: nil); scene.previewFinish(workspace.selection, workspace.finishPreview) }
  }
  private func track(_ p: CGPoint, _ time: Double) {
    let dt = time - pointerTime
    if dt > 0, dt < 0.2 { pointerSpeed = pointerSpeed * 0.6 + hypot(p.x - pointer.x, p.y - pointer.y) / dt * 0.4 } else { pointerSpeed = 0 }
    pointer = p; pointerTime = time
  }
  func updateCursor() {
    let next: StudioCursor = carry != nil ? .closed : workspace.tool != .select ? .cross : spaceDown ? .open : hover != nil ? .open : .arrow
    if next != cursor { cursor = next }
  }
  enum Handle { case ring, riser }
  func handle(at p: CGPoint) -> Handle? {
    if let r = overlay.riser, hypot(r.x - p.x, r.y - p.y) < 16 { return .riser }
    guard let r = overlay.ring else { return nil }
    if hypot(r.handle.x - p.x, r.handle.y - p.y) < 15 { return .ring }
    for k in r.points.indices {
      let a = r.points[k], b = r.points[(k + 1) % r.points.count]
      if Geo.closest(on: [a.x, a.y], [b.x, b.y], to: [p.x, p.y]).point.distance(to: p) < 7 { return .ring }
    }
    return nil
  }

  public func pointerDown(_ p: CGPoint, _ m: InputModifiers, clicks: Int = 1, time: Double) {
    track(p, time); pointerInside = true
    if adjusted != nil { cancelGesture() }
    if let c = carry {
      if c.sticky { moveCarry(to: p, snapping: workspace.snapping && !m.contains(.option)); place(another: m.contains(.shift)); gesture = .used; return }
      // The button came up somewhere the view never heard about.
      place(); gesture = .none
    }
    if spaceDown { gesture = .pan; return }
    let hit = scene.pick(camera.ray(p, size))
    switch workspace.tool {
    case .select: select(p, hit, m, clicks)
    case .eyedropper: gesture = .used; sample(hit, finishOnly: m.contains(.option))
    case .paint(let f): gesture = .used; paint(f, hit, room: m.contains(.shift), matching: m.contains(.option))
    case .measure: gesture = .used; addMeasure(p, straight: m.contains(.shift))
    case .delete:
      gesture = .used
      if let i = hit?.item { hover = nil; delete([i]) }
    }
  }
  private func select(_ p: CGPoint, _ hit: PickHit?, _ m: InputModifiers, _ clicks: Int) {
    if let h = handle(at: p), let i = soleSelection, !i.locked {
      let riders = design.descendants(of: i.id)
      switch h {
      case .ring:
        guard let a = angle(of: p, around: i) else { return }
        gesture = .rotate(start: i, riders: riders, angle: a)
      case .riser: gesture = .rise(start: i, riders: riders, y: p.y, perPoint: camera.metresPerPoint(at: i.position.floor + [0, Float(i.elevation), 0], size))
      }
      return
    }
    let add = m.contains(.shift) || m.contains(.command)
    if let h = hit, let id = h.item {
      if clicks > 1 { workspace.selection = [id]; frameSelection(); gesture = .used; return }
      if add { workspace.selection.formSymmetricDifference([id]) } else if !workspace.selection.contains(id) { workspace.selection = [id] }
      if let r = design.item(id).flatMap({ plan.room(at: $0.position) }) { workspace.room = r.id }
      gesture = .press(item: id, hit: h.point, at: p, add: add); refreshHighlight(); redraw(); return
    }
    if clicks > 1, case .floor(let r?)? = hit?.target, shownView != .walk { gesture = .used; frameRoom(r); return }
    gesture = shownView == .walk ? .look : .pressEmpty(at: p, hit: hit, add: add)
  }

  public func pointerDragged(_ p: CGPoint, _ m: InputModifiers, time: Double) {
    let last = pointer
    track(p, time)
    switch gesture {
    case .press(let id, let hit, let at, let add):
      guard hypot(p.x - at.x, p.y - at.y) > Self.slop, !add else { return }
      guard let i = design.item(id) else { return }
      if i.locked { gesture = .used; workspace.toast = "\(i.asset.name) is locked. Unlock it to move it."; return }
      gesture = .move(from: i.position)
      carry(workspace.selection.contains(id) ? workspace.selection : [id], lead: id, copy: m == .option, sticky: false, from: at, hit: hit)
      moveDrag(p, m)
    case .move: moveDrag(p, m)
    case .pressEmpty(let at, _, let add):
      guard hypot(p.x - at.x, p.y - at.y) > Self.slop else { return }
      gesture = .marquee(from: at, base: add ? workspace.selection : []); marquee(to: p)
    case .marquee: marquee(to: p)
    case .look: orbit(dx: p.x - last.x, dy: p.y - last.y)
    case .pan: pan(dx: p.x - last.x, dy: p.y - last.y)
    case .rotate(let start, _, let from):
      guard let a = angle(of: p, around: start) else { return }
      var turned = start.rotation + a - from
      if !m.contains(.option) && workspace.snapping {
        let step = Double.pi / 12, base = wallAngle(near: start.position), n = ((turned - base) / step).rounded() * step + base
        if abs(n - turned) < 4 * .pi / 180 { turned = n }
      }
      adjust { i in i.rotation = Geo.normalized(angle: turned) }
    case .rise(let start, _, let y, let per):
      let want = start.elevation + Double(y - p.y) * per
      adjust { i in i.elevation = want }
    case .none, .used: break
    }
  }
  private func moveDrag(_ p: CGPoint, _ m: InputModifiers) {
    guard case .move(let from) = gesture else { return }
    var q = p
    if m.contains(.shift), let c = carry, let a = camera.project(from.floor, size) {
      // Hold to one wall direction: take out the part of the movement that goes the other way.
      let base = wallAngle(near: from), per = camera.ray(p, size).plane(y: c.planeY)?.plan
      if let t = per {
        let want = t + c.grab - from, ex = Geo.rotate([1, 0], base), ez = Geo.rotate([0, 1], base), x = simd_dot(want, ex), z = simd_dot(want, ez)
        let held = from + (abs(x) >= abs(z) ? ex * x : ez * z) - c.grab
        if let s = camera.project([Float(held.x), c.planeY, Float(held.y)], size) { q = s } else { q = a }
      }
    }
    moveCarry(to: q, snapping: workspace.snapping && !m.contains(.option))
  }
  private func marquee(to p: CGPoint) {
    guard case .marquee(let from, let base) = gesture else { return }
    let r = CGRect(x: min(from.x, p.x), y: min(from.y, p.y), width: abs(p.x - from.x), height: abs(p.y - from.y))
    overlay.marquee = r
    workspace.selection = base.union(design.items.filter { i in
      camera.project(i.position.floor + [0, Float(i.elevation + i.asset.size.y / 2), 0], size).map(r.contains) ?? false
    }.map(\.id))
    refreshHighlight(); redraw()
  }

  public func pointerUp(_ p: CGPoint, _ m: InputModifiers, time: Double) {
    track(p, time)
    let g = gesture
    gesture = .none
    switch g {
    case .press(let id, _, _, let add): if !add { workspace.selection = [id] }
    case .move: place()
    case .pressEmpty(_, let hit, let add):
      if !add { workspace.selection = [] }
      if case .floor(let r)? = hit?.target { workspace.room = r }
      else if case .wall(let w, let side)? = hit?.target, let r = plan.rooms.first(where: { plan.faces(of: $0).contains { $0.wall.id == w && $0.side == side } }) { workspace.room = r.id }
    case .marquee: overlay.marquee = nil
    case .rotate(let s, _, _), .rise(let s, _, _, _): commitAdjust(s)
    default: break
    }
    refreshHighlight(); updateCursor(); redraw()
  }

  // MARK: turning and raising in place

  var soleSelection: PlacedItem? { workspace.selection.count == 1 ? workspace.selection.first.flatMap(design.item) : nil }
  private func angle(of p: CGPoint, around i: PlacedItem) -> Double? {
    camera.ray(p, size).plane(y: Float(i.elevation)).map { q in let d = q.plan - i.position; return atan2(d.x, d.y) }
  }
  /// Shows a change to the item under the active handle without writing it.
  private func adjust(_ f: (inout PlacedItem) -> Void) {
    let (start, riders): (PlacedItem, [PlacedItem])
    switch gesture { case .rotate(let s, let r, _): (start, riders) = (s, r); case .rise(let s, let r, _, _): (start, riders) = (s, r); default: return }
    var l = start; f(&l)
    let r = settled(l)
    var c = Carry(start: [start] + riders, items: [start] + riders, isNew: false, fromCatalog: false, sticky: false, riders: Set(riders.map(\.id)))
    c.follow(r.item); c.result = r
    adjusted = c
    scene.place(c.items); scene.showFootprint(c.lead, level(r.issues)); redraw()
  }
  private func commitAdjust(_ start: PlacedItem) {
    guard let c = adjusted else { return }
    adjusted = nil; scene.showFootprint(nil, .good)
    let by = Dictionary(c.items.map { ($0.id, $0.tidy) }, uniquingKeysWith: { a, _ in a })
    if !c.lead.tidy.same(as: start) {
      session.editDesign(c.lead.elevation != start.elevation ? "Raise or lower" : "Rotate") { d in for k in d.items.indices { if let n = by[d.items[k].id] { d.items[k] = n } } }
    }
    sync(); scene.revert()
  }
  /// The same item checked against walls and neighbours, with nothing pulling at it.
  func settled(_ i: PlacedItem) -> DragResult {
    var q = DragQuery(item: i, target: i.position, surfaceItem: i.parent, elevation: i.elevation)
    q.snapping = false; q.autoRotate = false
    if i.asset.support == .wall, let s = scene.nodes[i.id]?.wall.flatMap({ w in scene.segments.first { $0.id == w } }) { q.wall = (s.id, s.side(of: i.position)) }
    let inside = design.descendants(of: i.id).map(\.id) + [i.id]
    return services.resolve(q, plan, design.items.filter { !inside.contains($0.id) })
  }
  /// Direction of the nearest wall, so steps follow angled rooms.
  func wallAngle(near p: Vec2) -> Double {
    guard let s = scene.segments.min(by: { simd_distance(Geo.closest(on: $0.a, $0.b, to: p).point, p) < simd_distance(Geo.closest(on: $1.a, $1.b, to: p).point, p) }) else { return 0 }
    let a = Geo.angle(facing: s.normal(.a)), q = Double.pi / 2
    return a - (a / q).rounded(.down) * q
  }

  /// Stops whatever is going on and puts it back as it was.
  func cancelGesture() {
    if carry != nil { drop(keep: false) }
    if adjusted != nil { adjusted = nil; scene.showFootprint(nil, .good); scene.revert() }
    if case .marquee = gesture { overlay.marquee = nil }
    gesture = .none
  }
  public func cancel() { cancelGesture(); if workspace.carrying != nil { workspace.carrying = nil } }
}
private extension Vec2 { func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) } }

extension StudioController {
  /// Right-clicking an item selects it first, unless it is already part of the selection.
  public func selectForMenu(at p: CGPoint) {
    let hit = scene.pick(camera.ray(p, size))
    if let id = hit?.item { if !workspace.selection.contains(id) { workspace.selection = [id] } } else {
      workspace.selection = []
      if case .floor(let r)? = hit?.target { workspace.room = r }
    }
    sync()
  }
  public func smartZoom(at p: CGPoint) {
    switch scene.pick(camera.ray(p, size))?.target {
    case .item(let id, _)?: workspace.selection = [id]; sync(); frameSelection()
    case .floor(let r?)?: frameRoom(r)
    default: frameAll()
    }
  }
}
