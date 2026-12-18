import DesignCore
import Foundation
import simd

/// Places rugs, lamps, art, curtains and lights by rule, once the furniture stands.
struct Finisher {
  let geo: PlanGeometry, space: RoomSpace, shape: ShapeProvider, fixed: [PlacedItem]
  var items: [PlacedItem]
  var queue: [(index: Int, asset: Asset)] = []
  /// Items that found no place, with the reason.
  var left: [Int: String] = [:]
  private var dressed: Set<UUID> = []

  init(geo: PlanGeometry, space: RoomSpace, shape: @escaping ShapeProvider, fixed: [PlacedItem], items: [PlacedItem]) {
    self.geo = geo; self.space = space; self.shape = shape; self.fixed = fixed; self.items = items
  }
  private var all: [PlacedItem] { fixed + items }
  private func find(_ r: Role...) -> [PlacedItem] { r.flatMap { k in all.filter { $0.asset.role == k && $0.asset.support == .floor } } }
  private func find(type: String...) -> [PlacedItem] { type.flatMap { t in all.filter { $0.asset.type == t } } }

  mutating func run() {
    // Things that others are arranged around come first.
    var order: [String: Int] = ["tv_55": 1, "tv_65": 1, "range_hood": 2, "wall_cabinet": 3, "medicine_cabinet": 3, "curtains": 4, "wall_mirror": 5, "wall_art": 6, "monitor": 10, "microwave": 10, "soundbar": 10, "table_lamp": 11, "desk_lamp": 11]
    if !find(.nightstand).isEmpty { order["table_lamp"] = 4 } // Bedside lamps matter more than art on the same stretch of wall.
    func rank(_ a: Asset) -> Int { a.support == .rug ? 0 : order[a.type ?? ""] ?? (a.support == .wall ? 7 : a.support == .surface ? 12 : 20) }
    queue = queue.enumerated().sorted { (rank($0.element.asset), $0.offset) < (rank($1.element.asset), $1.offset) }.map(\.element)
    while !queue.isEmpty {
      let (i, a) = queue.removeFirst()
      if let why = put(a) { left[i] = why }
    }
  }
  private mutating func put(_ a: Asset) -> String? {
    switch a.support {
    case .rug: rug(a)
    case .wall: hang(a)
    case .surface: stand(a)
    case .ceiling: light(a)
    case .floor: nil
    }
  }
  private mutating func add(_ a: Asset, _ p: Vec2, y: Double, rotation: Double, parent: UUID? = nil) {
    items.append(PlacedItem(asset: a, position: (p * 1000).rounded(.toNearestOrAwayFromZero) / 1000, elevation: max(0, y), rotation: Geo.normalized(angle: rotation), parent: parent))
  }

  // MARK: Rugs

  private mutating func rug(_ a: Asset) -> String? {
    let w = a.size.x, d = a.size.z
    var spots: [(id: UUID, center: Vec2, rotation: Double)] = []
    func spot(_ i: PlacedItem, _ local: Vec2, turned: Bool = false) { spots.append((i.id, i.position + Geo.rotate(local, i.rotation), i.rotation + (turned ? .pi / 2 : 0))) }
    if max(w, d) / min(w, d) > 2.2 { // Runner
      for c in find(.counter) where Piece(c.asset, index: 0, shape: .bounding(c.asset)).unit == .wet { spot(c, [0, c.asset.size.z / 2 + d / 2 + 0.15]) }
      for b in find(.bed) { for s in [-1.0, 1] { spot(b, [s * (b.asset.size.x / 2 + d / 2 + 0.05), 0.1], turned: true) } }
    } else {
      for s in find(.sofa) {
        let n = Grouping.notch(Piece(s.asset, index: 0, shape: shape(s.asset)))
        spot(s, [n.x, n.y - 0.25 + d / 2])
        if w > d * 1.05 { spot(s, [n.x, n.y - 0.25 + w / 2], turned: true) }
      }
      for t in find(.diningTable) where w > t.asset.size.x + 0.6 && d > t.asset.size.z + 0.6 { spot(t, .zero) }
      for b in find(.bed) { spot(b, [0, b.asset.size.z / 2 + 0.55 - d / 2]) }
      if let c = find(.armchair).first { spot(c, [0, 0.5]) }
      if let t = find(.desk).first { spot(t, [0, t.asset.size.z / 2 + 0.5]) }
    }
    // Nothing to sit under: the middle of the open floor, along the room.
    let long = space.bounds.w >= space.bounds.h
    spots.append((space.room.id, space.toPlan(space.contains(space.bounds.center) ? space.bounds.center : Geo.centroid(space.inner)), space.angle + (long == (w >= d) ? 0 : .pi / 2)))
    for s in spots where !dressed.contains(s.id) {
      let f = Footprint(center: space.toRoom(s.center), half: [w / 2, d / 2], rotation: s.rotation - space.angle), r = Rect(f.corners), b = space.bounds
      // Nudge it off the walls, but not far from what it belongs to.
      let dx = max(b.x0 + 0.05 - r.x0, 0) - max(r.x1 - b.x1 + 0.05, 0), dy = max(b.y0 + 0.05 - r.y0, 0) - max(r.y1 - b.y1 + 0.05, 0)
      let m = Rect(r.x0 + dx, r.y0 + dy, r.x1 + dx, r.y1 + dy)
      guard abs(dx) < 0.6, abs(dy) < 0.6, space.outside(m).depth < 0.01, m.x0 > b.x0, m.x1 < b.x1, m.y0 > b.y0, m.y1 < b.y1 else { continue }
      if all.contains(where: { $0.asset.support == .rug && Rect($0.footprint.corners.map(space.toRoom)).overlap(m) > 0.1 * m.area }) { continue }
      dressed.insert(s.id)
      add(a, space.toPlan(m.center), y: 0, rotation: s.rotation)
      return nil
    }
    return "The rug is bigger than the open floor."
  }

  // MARK: Walls

  private typealias Face = PlanGeometry.Face
  /// Faces of the room's own walls.
  private var faces: [Face] {
    var out: [Face] = []
    for w in geo.walls {
      for side in WallSide.allCases {
        let p = (w.seg.a + w.seg.b) / 2 + w.seg.normal(side) * (w.seg.thickness / 2 + 0.05)
        guard space.contains(space.toRoom(p)), let f = geo.face(w.seg.id, side), !out.contains(where: { simd_distance($0.origin, f.origin) < 1e-6 && simd_distance($0.normal, f.normal) < 1e-6 && abs($0.length - f.length) < 1e-6 }) else { continue }
        out.append(f)
      }
    }
    return out
  }
  private func along(_ f: Face, _ p: Vec2) -> Double { simd_dot(p - f.origin, f.dir) }
  /// The wall an item backs on to.
  private func behind(_ i: PlacedItem) -> Face? {
    let back = i.position - i.footprint.axes.front * i.footprint.half.y
    return faces.filter { simd_dot($0.normal, i.footprint.axes.front) > 0.99 && abs(simd_dot(back - $0.origin, $0.normal) - $0.offset) < 0.3 && along($0, back) > 0 && along($0, back) < $0.length }.first
  }
  /// Free stretches for something hung between two heights, clear of openings, other hung things and tall furniture.
  private func gaps(_ f: Face, _ a: Asset, y: Double, over host: UUID? = nil) -> [ClosedRange<Double>] {
    var out = geo.free(f, depth: a.size.z, y0: y, y1: y + a.size.y, ignoringWindows: a.role == .curtains)
    for i in all where i.id != host && i.asset.support != .rug && i.asset.support != .ceiling && !(a.role == .curtains && i.asset.support != .wall) {
      let rel = simd_dot(i.position - f.origin, f.normal) - f.offset - i.footprint.extent(f.normal)
      guard rel < 0.25, rel > -0.1, i.elevation < y + a.size.y, i.elevation + i.asset.size.y > y else { continue }
      let m = along(f, i.position), e = i.footprint.extent(f.dir) + (i.asset.support == .wall ? 0.04 : 0)
      out = out.flatMap { r -> [ClosedRange<Double>] in
        if m + e <= r.lowerBound || m - e >= r.upperBound { return [r] }
        return (m - e > r.lowerBound ? [r.lowerBound...(m - e)] : []) + (m + e < r.upperBound ? [(m + e)...r.upperBound] : [])
      }
    }
    // Only the part of the wall that is in this room.
    return out.compactMap { r in
      let n = 24, step = (r.upperBound - r.lowerBound) / Double(n)
      let inside = (0...n).filter { k in space.contains(space.toRoom(f.origin + f.dir * min(r.upperBound - 0.01, max(r.lowerBound + 0.01, r.lowerBound + Double(k) * step)) + f.normal * (f.offset + 0.05))) }
      guard let a = inside.first, let b = inside.last, b > a else { return nil }
      return (r.lowerBound + Double(a) * step)...(r.lowerBound + Double(b) * step)
    }
  }
  private mutating func fix(_ a: Asset, _ f: Face, _ s: Double, _ y: Double) {
    add(a, f.origin + f.dir * s + f.normal * (f.offset + 0.002 + a.size.z / 2), y: y, rotation: Geo.angle(facing: f.normal))
  }
  /// Hangs `a` centred at `s`, or within `slack` of it.
  private mutating func hang(_ a: Asset, on f: Face, at s: Double, y: Double, over host: UUID?, slack: Double) -> Bool {
    guard y >= 0, y + a.size.y <= f.height + 0.001 else { return false }
    let h = a.size.x / 2 + 0.02
    let spot = gaps(f, a, y: y, over: host).filter { $0.upperBound - $0.lowerBound >= 2 * h }.map { min($0.upperBound - h, max($0.lowerBound + h, s)) }.min { abs($0 - s) < abs($1 - s) }
    guard let spot, abs(spot - s) <= slack else { return false }
    fix(a, f, spot, y)
    return true
  }
  private mutating func hang(_ a: Asset) -> String? {
    switch a.type ?? "" {
    case "tv_55", "tv_65": return screen(a)
    case "curtains": return curtains(a)
    case "range_hood":
      for r in find(type: "range") { if let f = behind(r), hang(a, on: f, at: along(f, r.position), y: max(a.mountHeight, 1.5), over: r.id, slack: 0.02) { return nil } }
      return "There is no free wall above a cooker."
    case "wall_cabinet":
      for c in find(.counter) where c.asset.type != "range" { if let f = behind(c), hang(a, on: f, at: along(f, c.position), y: a.mountHeight, over: c.id, slack: 0.16) { return nil } }
      return "There is no free wall above the worktop."
    case "medicine_cabinet", "wall_mirror":
      for v in find(.vanity) + find(.console, .lowStorage) where !dressed.contains(v.id) {
        let y = max(a.mountHeight, v.asset.size.y + 0.15)
        if let f = behind(v), hang(a, on: f, at: along(f, v.position), y: y, over: v.id, slack: 0.1) { dressed.insert(v.id); return nil }
      }
      return a.type == "medicine_cabinet" ? "There is no free wall above a basin." : bare(a, centre: 1.5)
    case "wall_sconce":
      for n in find(.nightstand) where !dressed.contains(n.id) { if let f = behind(n), hang(a, on: f, at: along(f, n.position), y: 1.35, over: n.id, slack: 0.15) { dressed.insert(n.id); return nil } }
      return bare(a, centre: 1.65)
    case "towel_rail":
      for v in find(.vanity) + find(.tub, .shower) {
        for f in faces { if hang(a, on: f, at: along(f, v.position + v.footprint.axes.right * (v.footprint.half.x + a.size.x / 2 + 0.1)), y: a.mountHeight, over: nil, slack: 0.9) { return nil } }
      }
      return bare(a, centre: a.mountHeight)
    case "wall_shelf":
      for d in find(.desk, .console) where !dressed.contains(d.id) { if let f = behind(d), hang(a, on: f, at: along(f, d.position), y: 1.5, over: d.id, slack: 0.1) { dressed.insert(d.id); return nil } }
      return bare(a, centre: 1.5)
    case "wall_clock": return bare(a, centre: 1.65)
    default: return art(a)
    }
  }
  /// Behind its stand, or facing whoever watches.
  private mutating func screen(_ a: Asset) -> String? {
    for s in find(.tvStand) where !all.contains(where: { $0.asset.role == .tv && simd_distance($0.position, s.position) < 0.5 }) {
      let top = s.elevation + s.asset.size.y, y = max(top + 0.08, 1.1 - a.size.y / 2)
      if let f = behind(s), hang(a, on: f, at: along(f, s.position), y: y, over: s.id, slack: 0.05) { return nil }
      // No wall behind it, or a window: stand it on the furniture.
      var t = a
      if case .parametric(let type, var o) = a.source { o["mount"] = "stand"; t.source = .parametric(type: type, options: o) }
      t.support = .surface; t.mountHeight = 0; t.backToWall = false
      t.size.z = min(a.maxSize.z, max(a.size.z, 0.07))
      add(t, s.position, y: top, rotation: s.rotation, parent: s.id)
      return nil
    }
    for v in find(.sofa) + find(.bed) {
      for f in faces where simd_dot(f.normal, v.footprint.axes.front) < -0.99 && simd_dot(f.origin - v.position, v.footprint.axes.front) > 0 {
        if hang(a, on: f, at: along(f, v.position), y: 1.1 - a.size.y / 2 + (v.asset.role == .bed ? 0.25 : 0), over: nil, slack: 0.5) { return nil }
      }
    }
    return "There is no free wall facing the seating."
  }
  private mutating func curtains(_ a: Asset) -> String? {
    for w in space.windows where !dressed.contains(w.id) {
      for f in faces {
        guard let (o, at) = geo.openings(f).first(where: { $0.opening.id == w.id }) else { continue }
        dressed.insert(w.id)
        var c = a
        if a.type == "curtains" { // Cut to the window.
          c.size.x = min(a.maxSize.x, max(a.minSize.x, o.width + 0.45))
          let top = min(f.height - 0.05, o.sill + o.height + 0.18)
          let low = find(.sofa, .bed, .desk, .lowStorage, .tvStand, .counter, .tub, .vanity).contains { i in
            let rel = simd_dot(i.position - f.origin, f.normal) - f.offset - i.footprint.extent(f.normal)
            return rel < a.size.z + 0.02 && abs(along(f, i.position) - at) < c.size.x / 2 + i.footprint.extent(f.dir)
          }
          // Short ones where furniture stands under the window, otherwise to the floor.
          c.size.y = min(a.maxSize.y, max(a.minSize.y, low ? top - o.sill + 0.12 : top - 0.02))
          let y = max(0, top - c.size.y), h = c.size.x / 2
          let s = gaps(f, c, y: y).filter { $0.contains(at) }.map { r -> Double in
            if r.upperBound - r.lowerBound < 2 * h { c.size.x = max(a.minSize.x, r.upperBound - r.lowerBound - 0.02); return (r.lowerBound + r.upperBound) / 2 }
            return min(r.upperBound - h, max(r.lowerBound + h, at))
          }.first
          if let s { fix(c, f, s, y); return nil }
        } else if hang(c, on: f, at: at, y: max(0, o.sill + o.height + 0.1 - c.size.y), over: nil, slack: 0.3) { return nil }
      }
    }
    return space.windows.isEmpty ? "The room has no window." : "Every window already has curtains."
  }
  /// Over the sofa or bed first, then over low furniture, then on the emptiest wall.
  private mutating func art(_ a: Asset) -> String? {
    for h in find(.sofa, .bed, .lowStorage, .console, .desk) where !dressed.contains(h.id) && a.size.x < h.asset.size.x * 0.95 {
      let top = h.elevation + h.asset.size.y, low = h.asset.role == .sofa || h.asset.role == .bed
      let y = low ? top + 0.18 : max(top + 0.25, 1.45 - a.size.y / 2)
      guard let f = behind(h), y + a.size.y < f.height - 0.08 else { continue }
      // A matching pair looks better than one small picture over a long sofa.
      if let k = queue.firstIndex(where: { $0.asset.type == a.type && $0.asset.size == a.size }), 2 * a.size.x + 0.1 < h.asset.size.x * 0.85, a.size.x < h.asset.size.x * 0.45 {
        let s = along(f, h.position), e = a.size.x / 2 + 0.05, before = items.count
        if hang(a, on: f, at: s - e, y: y, over: h.id, slack: 0.02) {
          if hang(queue[k].asset, on: f, at: s + e, y: y, over: h.id, slack: 0.02) { queue.remove(at: k); dressed.insert(h.id); return nil }
          items.removeSubrange(before...)
        }
      }
      if hang(a, on: f, at: along(f, h.position), y: y, over: h.id, slack: 0.12) { dressed.insert(h.id); return nil }
    }
    return bare(a, centre: 1.45)
  }
  /// The middle of the widest bare stretch of wall.
  private mutating func bare(_ a: Asset, centre: Double) -> String? {
    var best: (Double, Face, Double)?
    for f in faces {
      let y = min(f.height - a.size.y - 0.05, max(0, centre - a.size.y / 2))
      guard y >= 0 else { continue }
      for r in gaps(f, a, y: y) {
        let w = r.upperBound - r.lowerBound
        if w >= a.size.x + 0.2, w > best?.0 ?? 0 { best = (w, f, (r.lowerBound + r.upperBound) / 2) }
      }
    }
    guard let b = best else { return "There is no free wall for it." }
    fix(a, b.1, b.2, min(b.1.height - a.size.y - 0.05, max(0, centre - a.size.y / 2)))
    return nil
  }

  // MARK: On furniture

  private mutating func stand(_ a: Asset) -> String? {
    var hosts: [PlacedItem], x: [Double] = [0, 0.3, -0.3, 0.4, -0.4, 0.15, -0.15], z = [0.0]
    switch a.type ?? "" {
    case "table_lamp": hosts = find(.nightstand, .sideTable, .console, .lowStorage, .desk); x = [0, 0.36, -0.36, 0.4, -0.4]
    case "desk_lamp": hosts = find(.desk, .nightstand, .sideTable); x = [0.4, -0.4, 0.36, -0.36, 0]; z = [-0.2, 0]
    case "monitor": hosts = find(.desk); x = queue.contains { $0.asset.type == "desk_lamp" } && (hosts.first?.asset.size.x ?? 2) < 1.45 ? [-0.14, 0] : [0]; z = [-0.25] // Leaves room for the lamp on a small desk.
    case "laptop": hosts = find(.desk, .coffeeTable, .diningTable); x = [0, -0.2, 0.2]; z = [0.1]
    case "microwave": hosts = find(.counter).filter { Piece($0.asset, index: 0, shape: .bounding($0.asset)).unit == .plain } + find(.island); x = [0]; z = [0, -0.05]
    case "soundbar": hosts = find(.tvStand); x = [0]; z = [0.1, 0.25]
    case "vase": hosts = find(.diningTable, .coffeeTable, .console, .lowStorage, .sideTable, .island); z = [0, 0.1]
    case "book_stack": hosts = find(.coffeeTable, .sideTable, .nightstand, .desk, .lowStorage); x = [0.28, -0.28, 0, 0.35, -0.35]; z = [0, 0.15, -0.15]
    case "cushion": hosts = find(.sofa, .bed, .armchair); x = [0.35, -0.35, 0]; z = [-0.1, 0]
    default: hosts = find(.console, .lowStorage, .coffeeTable, .desk, .vanity, .nightstand, .sideTable, .tallStorage) + find(.counter).filter { $0.asset.type == "base_cabinet" }; x = [-0.36, 0.36, -0.2, 0.2, 0, 0.42, -0.42]; z = [0, -0.15, 0.15]
    }
    let load = Dictionary(grouping: all.compactMap(\.parent), by: { $0 }).mapValues(\.count)
    hosts = hosts.enumerated().sorted { (min(2, load[$0.element.id] ?? 0), $0.offset) < (min(2, load[$1.element.id] ?? 0), $1.offset) }.map(\.element)
    for h in hosts {
      let tops = shape(h.asset).surfaces.sorted { ($0.max.y, $0.max.x - $0.min.x) > ($1.max.y, $1.max.x - $1.min.x) }
      for (k, t) in tops.enumerated() {
        let w = t.max.x - t.min.x, d = t.max.z - t.min.z, y = h.elevation + t.max.y
        // Headroom to the shelf above or the ceiling; nothing on top of a tall bookcase.
        let above = k > 0 ? tops[k - 1].max.y : .infinity
        if w < a.size.x || d < a.size.z || h.elevation + t.max.y > 1.6 || (above > t.max.y + 0.01 && above - t.max.y < a.size.y + 0.02) { continue }
        for fz in z {
          for fx in x {
            let lx = min(t.max.x - a.size.x / 2, max(t.min.x + a.size.x / 2, (t.min.x + t.max.x) / 2 + fx * w)), lz = min(t.max.z - a.size.z / 2, max(t.min.z + a.size.z / 2, (t.min.z + t.max.z) / 2 + fz * d))
            let spot = PlacedItem(asset: a, position: h.position + Geo.rotate([lx, lz], h.rotation), elevation: y, rotation: h.rotation, parent: h.id), grown = Footprint(center: spot.position, half: spot.footprint.half + 0.02, rotation: h.rotation)
            let clash = all.contains { $0.id != h.id && $0.asset.support != .rug && $0.elevation < y + a.size.y - 0.005 && $0.elevation + $0.asset.size.y > y + 0.005 && !$0.asset.role.isMovableSeat && $0.asset.role != .curtains && $0.footprint.penetration(grown) > 0 }
            if !clash { items.append(spot); return nil }
          }
        }
      }
    }
    return hosts.isEmpty ? "There is nothing here to put it on." : "The tops it could stand on are full."
  }

  // MARK: Ceiling

  private mutating func light(_ a: Asset) -> String? {
    var a = a
    let top = space.height, corded = ["pendant", "chandelier"].contains(a.type ?? "")
    func length(_ bottom: Double) -> Double { corded ? min(a.maxSize.y, max(a.minSize.y, top - bottom)) : a.size.y }
    func clear(_ p: Vec2) -> Bool { space.contains(space.toRoom(p)) && !all.contains { $0.asset.support == .ceiling && simd_distance($0.position, p) < ($0.asset.size.x + a.size.x) / 2 + 0.1 } }
    let middle = space.toPlan(space.contains(space.bounds.center) ? space.bounds.center : Geo.centroid(space.inner))
    if a.type == "plant_hanging" {
      let b = space.bounds, m = a.size.x / 2 + 0.2
      let corners = [Vec2(b.x0 + m, b.y0 + m), Vec2(b.x1 - m, b.y0 + m), Vec2(b.x0 + m, b.y1 - m), Vec2(b.x1 - m, b.y1 - m)].filter { c in
        space.contains(c) && !space.doors.contains { $0.clear.grown(a.size.x / 2).contains(c) } && !all.contains { $0.asset.support != .rug && $0.elevation + $0.asset.size.y > top - a.size.y - 0.1 && Rect($0.footprint.corners.map(space.toRoom)).grown(a.size.x / 2).contains(c) }
      }
      guard let c = corners.min(by: { x, y in (space.windows.map { simd_distance($0.center, x) }.min() ?? 0) < (space.windows.map { simd_distance($0.center, y) }.min() ?? 0) }) else { return "There is no free corner to hang it in." }
      add(a, space.toPlan(c), y: top - a.size.y, rotation: space.angle); return nil
    }
    if corded {
      for t in find(.diningTable, .island) {
        // Several small lights share a long table.
        let same = queue.filter { $0.asset.type == a.type }.count, n = t.asset.size.x > 1.6 && a.size.x < 0.45 ? min(3, same + 1) : 1
        if all.contains(where: { $0.asset.support == .ceiling && t.footprint.contains($0.position) }) { continue }
        a.size.y = length(t.asset.size.y + 0.75)
        for k in 0..<n {
          var b = k == 0 ? a : a
          if k > 0, let q = queue.firstIndex(where: { $0.asset.type == a.type }) { b = queue.remove(at: q).asset; b.size.y = a.size.y }
          let x = (Double(k) - Double(n - 1) / 2) * t.asset.size.x / Double(n)
          add(b, t.position + Geo.rotate([x, 0], t.rotation), y: top - b.size.y, rotation: t.rotation)
        }
        return nil
      }
      a.size.y = length(2.13)
    }
    let b = space.bounds, long = b.w >= b.h, m = space.toRoom(middle)
    for shift in [0.0, 0.25, -0.25] {
      let p = space.toPlan(m + (long ? Vec2(b.w * shift, 0) : Vec2(0, b.h * shift)))
      if clear(p) { add(a, p, y: top - a.size.y, rotation: space.angle); return nil }
    }
    return "There is already a light there."
  }
}
