import AppKit
import DesignCore
import Foundation
import simd

/// Things on the move. The project is written once, when they are put down.
struct Carry {
  /// The item the rules apply to comes first; the rest follow it rigidly.
  var start: [PlacedItem], items: [PlacedItem]
  var isNew: Bool, fromCatalog: Bool
  /// Follows the pointer with no button held.
  var sticky: Bool
  /// Resting on the lead, so they rise and fall with it.
  var riders: Set<UUID> = []
  /// From the pointer to the item, on the plan at height `planeY`, or on screen for things on tables and walls.
  var grab: Vec2 = .zero, planeY: Float = 0, offset = CGPoint.zero
  var autoRotate = true, snapping = true, moved = false
  var result: DragResult?
  var lead: PlacedItem { items[0] }
  var asset: Asset? { fromCatalog ? start[0].asset : nil }
  var ids: Set<UUID> { Set(items.map(\.id)) }
  /// Places the whole group by where the lead now is.
  mutating func follow(_ l: PlacedItem) {
    let s = start[0], turn = l.rotation - s.rotation
    items[0] = l
    for k in items.indices.dropFirst() {
      let o = start[k]
      items[k].position = l.position + Geo.rotate(o.position - s.position, turn)
      items[k].rotation = Geo.normalized(angle: o.rotation + turn)
      items[k].elevation = riders.contains(o.id) ? o.elevation + l.elevation - s.elevation : o.elevation
    }
  }
}

extension StudioController {
  /// Sticks a catalog asset to the pointer.
  func pickUp(_ a: Asset) {
    // Changing one's mind: put the last one back without clearing the new pick.
    if carry != nil { drop(keep: false, continuing: true); scene.revert() }
    cancelGesture()
    let center = camera.ray(CGPoint(x: size.width / 2, y: size.height / 2), size).plane(y: 0)?.plan ?? .zero
    var item = PlacedItem(asset: a, position: center)
    item.rotation = a.backToWall ? 0 : facingCamera()
    var c = Carry(start: [item], items: [item], isNew: true, fromCatalog: true, sticky: true)
    c.planeY = Float(min(0.4, a.size.y * 0.3))
    begin(c)
    takeFocus()
  }
  private func facingCamera() -> Double { (Double(camera.yaw) / (.pi / 2)).rounded() * .pi / 2 }

  /// Carries copies of the given items, or the items themselves.
  func carry(_ ids: Set<UUID>, lead: UUID? = nil, copy: Bool, sticky: Bool, from p: CGPoint? = nil, hit: SIMD3<Float>? = nil) {
    let d = design
    let free = d.items.filter { ids.contains($0.id) && (copy || !$0.locked) }
    guard let first = free.first(where: { $0.id == lead }) ?? free.first(where: { i in !free.contains { $0.id == i.parent } }) ?? free.first else { return }
    let riders = d.descendants(of: first.id)
    var list = [first] + riders
    for i in free where !list.contains(where: { $0.id == i.id }) { list.append(i); for r in d.descendants(of: i.id) where !list.contains(where: { $0.id == r.id }) { list.append(r) } }
    var c = Carry(start: list, items: list, isNew: copy, fromCatalog: false, sticky: sticky, riders: Set(riders.map(\.id)))
    if copy {
      let fresh = Dictionary(list.map { ($0.id, UUID()) }, uniquingKeysWith: { a, _ in a })
      c.start = list.map { i in var n = i; n.id = fresh[i.id] ?? UUID(); n.parent = i.parent.flatMap { fresh[$0] } ?? (i.id == first.id ? i.parent : nil); n.locked = false; return n }
      c.items = c.start; c.riders = Set(riders.compactMap { fresh[$0.id] })
    }
    c.autoRotate = list.count == riders.count + 1
    if let p {
      switch first.asset.support {
      case .floor, .rug, .ceiling:
        c.planeY = hit?.y ?? Float(first.elevation)
        if let q = camera.ray(p, size).plane(y: c.planeY) { c.grab = first.position - q.plan }
        // Nearly level with the eye, the plane runs away to the horizon.
        if simd_length(c.grab) > 4 { c.grab = .zero }
      case .surface, .wall:
        if let a = camera.project(anchor(first), size) { c.offset = CGPoint(x: a.x - p.x, y: a.y - p.y) }
      }
    } else { c.planeY = Float(first.elevation + min(0.4, first.asset.size.y * 0.3)) }
    begin(c)
  }
  /// Middle of the back for wall things, middle of the base for the rest.
  private func anchor(_ i: PlacedItem) -> SIMD3<Float> {
    guard i.asset.support == .wall else { return i.position.floor + [0, Float(i.elevation), 0] }
    return (i.position - Geo.facing(i.rotation) * (i.asset.size.z / 2)).floor + [0, Float(i.elevation + i.asset.size.y / 2), 0]
  }
  private func begin(_ c: Carry) {
    if carry != nil { drop(keep: false) }
    carry = c; isMoving = true; hover = nil; restDistances = nil
    if c.sticky, pointerInside { moveCarry(to: pointer, snapping: workspace.snapping) }
    // A catalog item appears when the pointer reaches the view.
    if !c.isNew || pointerInside { show() }
  }
  private func show() {
    guard let c = carry else { return }
    scene.place(c.items)
    if lift.ids != c.ids { scene.setLift(lift.ids, 0); lift = (c.ids, 0, 0.04) }
    if c.lead.asset.support == .wall || c.lead.asset.support == .ceiling { lift.goal = 0 } else { lift.goal = 0.04 }
    let status = level(c.result?.issues ?? [])
    scene.showFootprint(c.lead, status)
    refreshHighlight(); redraw()
  }
  func level(_ issues: [Issue]) -> FootprintStatus { issues.contains { $0.severity == .error } ? .bad : issues.isEmpty ? .good : .tight }

  /// Moves what is carried so it follows `p`.
  func moveCarry(to p: CGPoint, snapping: Bool) {
    guard var c = carry else { return }
    let lead = c.lead, ids = c.ids
    var q = DragQuery(item: lead, target: lead.position)
    q.snapping = snapping; q.autoRotate = c.autoRotate; q.pointerSpeed = pointerSpeed; q.active = c.result?.guides ?? []
    q.grid = workspace.showGrid ? (units == .imperial ? 3 * Length.inch : 0.05) : nil
    q.metresPerPoint = camera.metresPerPoint(at: anchor(lead), size)
    switch lead.asset.support {
    case .floor, .rug, .ceiling:
      guard let t = camera.ray(p, size).plane(y: c.planeY)?.plan else { return }
      q.target = t + c.grab
    case .surface, .wall:
      let ray = camera.ray(CGPoint(x: p.x + c.offset.x, y: p.y + c.offset.y), size), hangs = lead.asset.support == .wall
      let hit = scene.pick(ray, ignoring: ids)
      if hangs, !(lead.asset.category == .electronics && hit?.item != nil), let f = scene.face(ray) {
        q.target = f.point.plan; q.wall = (f.wall, f.side); q.elevation = Double(f.point.y) - lead.asset.size.y / 2
      } else {
        guard let h = hit else { return }
        q.target = h.point.plan
        if let on = h.item { q.surfaceItem = on; q.elevation = hangs ? nil : Double(h.point.y) }
      }
    }
    if let b = plan.bounds {
      // Pointing near the horizon should not fling things away.
      q.target = simd_min(b.max + 2, simd_max(b.min - 2, q.target))
    }
    let r = services.resolve(q, plan, design.items.filter { !ids.contains($0.id) })
    let fresh = Set(r.guides.map(\.key)).subtracting(c.result?.guides.map(\.key) ?? [])
    if !fresh.isEmpty, snapping { haptic() }
    c.result = r; c.snapping = snapping
    if r.item != lead { c.moved = true }
    c.follow(r.item)
    carry = c
    show()
  }
  private func haptic() {
    guard pointerTime - lastHaptic > 0.1 else { return }
    lastHaptic = pointerTime
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
  }
  /// Turns what is carried. Automatic turning then stops until it is put down.
  func turnCarry(_ f: (PlacedItem) -> Double) {
    guard var c = carry, c.lead.asset.support != .wall else { return }
    var l = c.lead; l.rotation = Geo.normalized(angle: f(l))
    c.autoRotate = false; c.moved = true; c.follow(l); carry = c
    if pointerInside || !c.sticky { moveCarry(to: pointer, snapping: c.snapping) } else { show() }
  }

  /// Puts things down. With `another`, a fresh copy stays on the pointer.
  func place(another: Bool = false) {
    guard let c = carry else { return }
    if c.isNew, let b = plan.bounds {
      let p = c.lead.position
      if p.x < b.min.x - 0.5 || p.y < b.min.y - 0.5 || p.x > b.max.x + 0.5 || p.y > b.max.y + 0.5 { workspace.toast = "Move the pointer into a room, then click to place it."; return }
    }
    let items = c.items.map(\.tidy)
    let name = c.lead.asset.name.lowercased()
    if c.isNew {
      session.editDesign("Add \(name)") { $0.items += items }
    } else if c.moved {
      let by = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), from = Dictionary(c.start.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      session.editDesign(items.count > 1 && c.riders.count + 1 < items.count ? "Move items" : "Move \(name)") { d in
        for k in d.items.indices { if let n = by[d.items[k].id], let o = from[n.id], !n.same(as: o) { d.items[k] = n } }
      }
    }
    workspace.selection = c.isNew ? [c.lead.id] : workspace.selection.union([c.lead.id])
    let next = another && c.isNew ? c : nil
    drop(keep: true, continuing: next != nil)
    if var n = next {
      let fresh = Dictionary(n.start.map { ($0.id, UUID()) }, uniquingKeysWith: { a, _ in a }), end = n.items
      n.start = end.map { i in var k = i; k.id = fresh[i.id] ?? UUID(); k.parent = i.parent.flatMap { fresh[$0] ?? $0 }; return k }
      n.items = n.start; n.riders = Set(n.riders.compactMap { fresh[$0] }); n.result = nil
      begin(n); sync()
    }
  }
  /// Ends the carry. Without `keep` everything returns to where the project says.
  func drop(keep: Bool, continuing: Bool = false) {
    guard carry != nil else { return }
    carry = nil; isMoving = false
    if !continuing, workspace.carrying != nil { workspace.carrying = nil }
    scene.showFootprint(nil, .good)
    lift.goal = 0
    if continuing { scene.setLift(lift.ids, 0); lift = ([], 0, 0); return }
    if keep { sync() } else { scene.setLift(lift.ids, 0); lift = ([], 0, 0); scene.revert() }
    refreshHighlight(); updateCursor(); redraw()
  }
}

extension PlacedItem {
  /// Stored to 1 mm and 0.1 degree.
  var tidy: PlacedItem {
    var i = self
    i.position = (position * 1000).rounded(.toNearestOrAwayFromZero) / 1000
    i.elevation = (elevation * 1000).rounded() / 1000
    i.rotation = (Geo.normalized(angle: rotation) * 1800 / .pi).rounded() / 1800 * .pi
    return i
  }
  /// Equal but for rounding.
  func same(as o: PlacedItem) -> Bool {
    simd_distance(position, o.position) < 0.0006 && abs(elevation - o.elevation) < 0.0006 && abs(remainder(rotation - o.rotation, 2 * .pi)) < 0.0011 && parent == o.parent
  }
}
