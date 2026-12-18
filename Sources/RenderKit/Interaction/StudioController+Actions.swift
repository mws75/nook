import AppKit
import DesignCore
import Foundation
import simd

extension StudioController {
  var selectedItems: [PlacedItem] { design.items.filter { workspace.selection.contains($0.id) } }

  /// Turns the selection, or what is being carried, to the next step from the nearest wall's direction.
  public func rotate(clockwise: Bool, step degrees: Double) {
    let step = degrees * .pi / 180
    func next(_ i: PlacedItem) -> Double {
      let base = wallAngle(near: i.position), k = (i.rotation - base) / step
      return base + (clockwise ? (k - 0.02).rounded(.up) - 1 : (k + 0.02).rounded(.down) + 1) * step
    }
    if carry != nil { turnCarry(next); return }
    edit("Rotate", selectedItems.filter { $0.asset.support != .wall }) { $0.rotation = next($0) }
  }
  public func setRotation(degrees: Double) { edit("Rotate", selectedItems.filter { $0.asset.support != .wall }) { $0.rotation = degrees * .pi / 180 } }

  /// One undoable change to several items, each checked against the walls. Things resting on them come along.
  func edit(_ name: String, coalesce: String? = nil, _ items: [PlacedItem], settle: Bool = true, _ f: (inout PlacedItem) -> Void) {
    let free = items.filter { !$0.locked }
    if free.isEmpty { if !items.isEmpty { workspace.toast = "That is locked. Unlock it to change it." }; return }
    let ids = Set(free.map(\.id))
    var changed: [UUID: PlacedItem] = [:]
    // Riders of something that also moves are carried by it.
    for i in free where !(i.parent.map(ids.contains) ?? false) {
      var l = i; f(&l)
      if settle { let r = settled(l).item; l.position = r.position; l.elevation = r.elevation; l.rotation = r.rotation; l.parent = r.parent }
      let riders = design.descendants(of: i.id)
      var c = Carry(start: [i] + riders, items: [i] + riders, isNew: false, fromCatalog: false, sticky: false, riders: Set(riders.map(\.id)))
      c.follow(l)
      for n in c.items { changed[n.id] = n.tidy }
    }
    session.editDesign(name, coalesce: coalesce) { d in for k in d.items.indices { if let n = changed[d.items[k].id], !n.same(as: d.items[k]) { d.items[k] = n } } }
    sync()
  }
  /// `right` and `down` are screen directions, matched to the nearest wall direction.
  public func nudge(right: Double, down: Double, by step: Double) {
    let items = selectedItems
    guard !items.isEmpty else { return }
    let key = "nudge:" + items.map(\.id.uuidString).sorted().joined()
    edit("Nudge", coalesce: key, items) { i in
      if i.asset.support == .wall {
        let side = Geo.rotate([1, 0], i.rotation), toRight = simd_dot(side, Geo.rotate([1, 0], Double(camera.yaw))) >= 0 ? 1.0 : -1.0
        i.position += side * toRight * right * step; i.elevation -= down * step
      } else {
        let base = wallAngle(near: i.position), q = Double.pi / 2, a = base + ((Double(camera.yaw) - base) / q).rounded() * q
        i.position += Geo.rotate(Vec2(right, down) * step, a)
      }
    }
  }
  public func raise(by step: Double) { edit("Raise or lower", coalesce: "raise", selectedItems.filter { $0.asset.support == .wall }) { $0.elevation += step } }

  public func duplicate() {
    guard !workspace.selection.isEmpty else { return }
    carry(workspace.selection, copy: true, sticky: true)
  }
  /// Sticks the selection to the pointer.
  public func pickUpSelection() { carry(workspace.selection, copy: false, sticky: true) }

  public func delete(_ ids: Set<UUID>? = nil) {
    if carry != nil { cancel(); return }
    let want = design.items.filter { (ids ?? workspace.selection).contains($0.id) }, gone = want.filter { !$0.locked }
    guard !gone.isEmpty else { if !want.isEmpty { workspace.toast = "That is locked. Unlock it to remove it." }; return }
    // What stands on an item goes with it, as in the inspector. Undo brings everything back.
    let out = gone.reduce(into: Set<UUID>()) { $0.insert($1.id); $0.formUnion(design.descendants(of: $1.id).map(\.id)) }, also = out.subtracting(want.map(\.id)).count
    session.editDesign(gone.count == 1 ? "Remove \(gone[0].asset.name.lowercased())" : "Remove items") { $0.items.removeAll { out.contains($0.id) } }
    if also > 0 { workspace.toast = also == 1 ? "Also removed the item standing on it." : "Also removed \(also) items standing on it." }
    workspace.selection.subtract(out); sync()
  }
  public func toggleLock() {
    let items = selectedItems
    guard !items.isEmpty else { return }
    let lock = items.contains { !$0.locked }, ids = Set(items.map(\.id))
    session.editDesign(lock ? "Lock" : "Unlock") { d in for k in d.items.indices where ids.contains(d.items[k].id) { d.items[k].locked = lock } }
    sync()
  }
  public func selectAll() {
    let room = workspace.room.flatMap(plan.room)
    let inside = room.map { r in let p = plan.polygon(r); return design.items.filter { Geo.contains(p, $0.position) } } ?? design.items
    workspace.selection = Set((inside.isEmpty ? design.items : inside).map(\.id)); sync()
  }
  public func selectNext(back: Bool) {
    let room = (soleSelection.flatMap { plan.room(at: $0.position) } ?? workspace.room.flatMap(plan.room)).map(plan.polygon)
    var list = design.items.filter { i in room.map { Geo.contains($0, i.position) } ?? true }
    if list.isEmpty { list = design.items }
    guard !list.isEmpty else { return }
    let now = list.firstIndex { workspace.selection.contains($0.id) }
    workspace.selection = [list[now.map { ($0 + (back ? list.count - 1 : 1)) % list.count } ?? 0].id]; sync()
  }
  public func show(_ issue: Issue) { workspace.selection = Set(issue.items); sync(); frameSelection() }

  // MARK: finishes

  /// Copies a whole item, or only its finish.
  func sample(_ hit: PickHit?, finishOnly: Bool) {
    switch hit?.target {
    case .item(let id, let channel)?:
      guard let i = design.item(id) else { return }
      if finishOnly, let f = i.asset.finishes[channel] { workspace.tool = .paint(f); workspace.toast = "Finish copied. Click something to paint it." }
      else { workspace.tool = .select; carry([id], copy: true, sticky: true) }
    case .wall(let w, let side)?: workspace.tool = .paint(design.wallFinish(w, side)); workspace.toast = "Wall finish copied. Click a wall to paint it."
    case .floor(let r?)?: workspace.tool = .paint(design.floorFinish(r)); workspace.toast = "Floor finish copied. Click a floor to use it."
    default: return
    }
    sync()
  }
  /// A plain colour keeps the material it lands on: a green sofa stays fabric.
  private func blend(_ f: Finish, over old: Finish?) -> Finish {
    guard let old, f.kind == .paint, f.image == nil, old.kind != .paint else { return f }
    return Finish(f.color, old.kind)
  }
  private func wallKeys(_ w: UUID, _ side: WallSide, room: Bool) -> Set<String> {
    if room, let r = plan.rooms.first(where: { plan.faces(of: $0).contains { $0.wall.id == w && $0.side == side } }) { return roomKeys(r) }
    return [Design.wallKey(w, side)]
  }
  private func roomKeys(_ r: Room) -> Set<String> { Set(plan.faces(of: r).map { Design.wallKey($0.wall.id, $0.side) }) }

  func previewPaint(_ f: Finish, _ hit: PickHit?, room: Bool) {
    var walls: Set<String> = [], floor: UUID?, item: (Set<UUID>, (channel: String, finish: Finish))?
    switch hit?.target {
    case .wall(let w, let s)?: walls = wallKeys(w, s, room: room)
    case .floor(let r)?: floor = r; if room, let r = r.flatMap(plan.room) { walls = roomKeys(r); floor = nil }
    case .item(let id, let c)?: item = ([id], (c, blend(f, over: design.item(id)?.asset.finishes[c])))
    case nil: break
    }
    scene.previewSurfaces(walls: walls, floor: floor, finish: walls.isEmpty && floor == nil ? nil : f)
    scene.previewFinish(item?.0 ?? [], item?.1)
  }
  func paint(_ f: Finish, _ hit: PickHit?, room: Bool, matching: Bool) {
    switch hit?.target {
    case .wall(let w, let side)?:
      let keys = wallKeys(w, side, room: room)
      session.editDesign(room ? "Paint room" : "Paint wall") { d in for k in keys { d.wallFinishes[k] = f } }
    case .floor(let r?)?:
      if room, let m = plan.room(r) { let keys = roomKeys(m); session.editDesign("Paint room") { d in for k in keys { d.wallFinishes[k] = f } } }
      else { session.editDesign("Change floor") { $0.floorFinishes[r.uuidString] = f } }
    case .item(let id, let channel)?:
      guard let i = design.item(id) else { return }
      session.editDesign("Paint \(i.asset.name.lowercased())") { d in
        for k in d.items.indices where d.items[k].id == id || matching && d.items[k].asset.source == i.asset.source { d.items[k].asset.finishes[channel] = blend(f, over: d.items[k].asset.finishes[channel]) }
      }
    default: return
    }
    sync()
  }
  /// Steps the main finish of the selection through the design's palette.
  public func nextSwatch(back: Bool) {
    let colors = (design.palette?.swatches.map(\.color)).flatMap { $0.isEmpty ? nil : $0 } ?? ["#F1EDE6", "#C9B79C", "#8C6A4A", "#7C8F7A", "#2F5D73", "#B4533C", "#D9A441", "#3A3F45"].compactMap { RGB(hex: $0) }
    let ids = Set(selectedItems.filter { !$0.locked }.map(\.id))
    guard !ids.isEmpty else { return }
    session.editDesign("Change color", coalesce: "swatch") { d in
      for k in d.items.indices where ids.contains(d.items[k].id) {
        guard let c = Self.mainChannel(d.items[k].asset), let old = d.items[k].asset.finishes[c] else { continue }
        let n = colors.firstIndex(of: old.color).map { ($0 + (back ? colors.count - 1 : 1)) % colors.count } ?? 0
        d.items[k].asset.finishes[c]?.color = colors[n]; d.items[k].asset.finishes[c]?.image = nil
      }
    }
    sync()
  }
  static func mainChannel(_ a: Asset) -> String? {
    let parts = GeometryCache.shared.entry(a).geometry.parts.map(\.channel)
    return ["fabric", "upholstery", "body", "top", "wood", "frame"].first { a.finishes[$0] != nil } ?? parts.first { a.finishes[$0] != nil } ?? a.finishes.keys.sorted().first
  }

  // MARK: measuring

  /// Corner of a wall near the pointer, or the surface under it.
  func measurePoint(_ p: CGPoint, straight: Bool) -> SIMD3<Float>? {
    var q = scene.pick(camera.ray(p, size))?.point
    var best: CGFloat = 12
    for s in scene.segments { for end in [s.a, s.b] { for side in WallSide.allCases { for k in [-1.0, 1] {
      let c = (end + s.normal(side) * s.thickness / 2 + s.direction * s.thickness / 2 * k).floor
      if let v = camera.project(c, size), hypot(v.x - p.x, v.y - p.y) < best { best = hypot(v.x - p.x, v.y - p.y); q = c }
    } } } }
    if straight, measure.count == 1, let z = q, let a = measure.first { let d = simd_abs(z - a), m = d.max(); q = a + SIMD3(d.x == m ? z.x - a.x : 0, d.y == m && d.x != m ? z.y - a.y : 0, d.z == m && d.x != m && d.y != m ? z.z - a.z : 0) }
    return q
  }
  func addMeasure(_ p: CGPoint, straight: Bool) {
    guard let q = measurePoint(p, straight: straight) else { return }
    if measure.count == 1 { measure.append(q) } else { measure = [q] }
    redraw()
  }

  /// Moves the selected item so that one of its distances becomes `metres`.
  public func setDistance(_ index: Int, to metres: Double) {
    guard let i = soleSelection, let all = restDistances, all.item.id == i.id, all.labels.indices.contains(index) else { return }
    let l = all.labels[index], d = l.to - l.from
    guard simd_length(d) > 1e-6 else { return }
    edit("Set distance", [i]) { $0.position += simd_normalize(d) * (l.metres - metres) }
  }
}
