import DesignCore
import Foundation
import simd

struct IssueChecker {
  let geo: PlanGeometry
  let items: [PlacedItem]
  let solids: [[Solid]]
  let roles: [Role]
  private let index: [UUID: Int]

  /// One collision box, in plan coordinates.
  struct Solid { var foot: Footprint, y0: Double, y1: Double }

  init(geo: PlanGeometry, items: [PlacedItem], shape: ShapeProvider) {
    self.geo = geo; self.items = items; roles = items.map(\.asset.role)
    solids = items.map { Self.solids($0, shape($0.asset)) }
    index = Dictionary(items.indices.map { (items[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
  }
  static func solids(_ i: PlacedItem, _ s: ItemShape) -> [Solid] {
    s.boxes.map { b in
      let c = Vec2(b.min.x + b.max.x, b.min.z + b.max.z) / 2
      return Solid(foot: Footprint(center: i.position + Geo.rotate(c, i.rotation), half: [(b.max.x - b.min.x) / 2, (b.max.z - b.min.z) / 2], rotation: i.rotation),
                   y0: i.elevation + b.min.y, y1: i.elevation + b.max.y)
    }
  }

  // MARK: Overlaps

  private func isAncestor(_ a: UUID, of i: PlacedItem) -> Bool {
    var p = i.parent, n = 0
    while let id = p, n < 8 { if id == a { return true }; p = index[id].map { items[$0] }?.parent; n += 1 }
    return false
  }
  func pairs(_ i: Int, with others: some Sequence<Int>) -> [Issue] {
    let a = items[i]
    guard roles[i] != .rug else { return [] }
    let fa = a.footprint
    return others.compactMap { j in
      let b = items[j]
      guard j != i, roles[j] != .rug else { return nil }
      let fb = b.footprint
      guard simd_distance(fa.center, fb.center) < fa.radius + fb.radius, fa.penetration(fb) > contactTolerance else { return nil }
      // Fabric gives way; cushions squash together.
      let soft: (Int) -> Bool = { roles[$0] == .curtains || items[$0].asset.type == "cushion" }
      if soft(i) || soft(j) || isAncestor(a.id, of: b) || isAncestor(b.id, of: a) { return nil }
      var deepest = 0.0
      for s in solids[i] {
        for t in solids[j] where min(s.y1, t.y1) - max(s.y0, t.y0) > contactTolerance { deepest = max(deepest, s.foot.penetration(t.foot)) }
      }
      // A chair may tuck under a table by up to 70% of its seat.
      if (roles[i].isMovableSeat && roles[j].isTable) || (roles[j].isMovableSeat && roles[i].isTable) {
        deepest = fa.penetration(fb) - 0.7 * (roles[i].isMovableSeat ? a : b).asset.size.z
      }
      return deepest > contactTolerance ? Issue(kind: .overlap, severity: .error, items: [a.id, b.id], amount: deepest) : nil
    }
  }

  // MARK: Walls, doors, clearances

  func single(_ i: Int) -> [Issue] {
    let it = items[i], role = roles[i], foot = it.footprint, top = it.elevation + it.asset.size.y
    var out: [Issue] = []
    if !geo.rooms.isEmpty, geo.room(at: it.position) == nil {
      let d = geo.rooms.map { distance(it.position, toPolygon: $0.poly).0 }.min() ?? 0
      out.append(Issue(kind: .outside, severity: .error, items: [it.id], amount: d))
    }
    if role != .curtains {
      let deepest = geo.walls.reduce(0.0) { m, w in
        guard it.elevation < w.seg.height, simd_distance(w.foot.center, foot.center) < w.foot.radius + foot.radius, w.foot.penetration(foot) > contactTolerance else { return m }
        return solids[i].reduce(m) { max($0, $1.foot.penetration(w.foot)) }
      }
      if deepest > contactTolerance { out.append(Issue(kind: .throughWall, severity: .error, items: [it.id], amount: deepest)) }
    }
    let ceiling = geo.ceiling(at: it.position)
    if top > ceiling + contactTolerance { out.append(Issue(kind: .tooTall, severity: .error, items: [it.id], amount: top - ceiling, wanted: ceiling - it.elevation)) }
    if role != .rug && role != .curtains {
      for z in geo.doors where it.elevation < z.opening.height - 0.02 && simd_distance(z.origin, foot.center) < foot.radius + 2 * z.opening.width {
        let p = solids[i].map { convexPenetration(z.poly, $0.foot.corners) }.max() ?? 0
        guard p > contactTolerance, !(role.isMovableSeat && !z.swing) else { continue }
        // Beside a doorway some of the opening may still be free.
        let c = clipToDoor(z, foot), free = c.map { max($0.0 + z.opening.width / 2, z.opening.width / 2 - $0.1) } ?? z.opening.width
        let hard = z.swing || free < 0.6
        if let k = out.firstIndex(where: { $0.kind == .doorBlocked }) { if out[k].amount < p || hard { out[k].severity = max(out[k].severity, hard ? .error : .warning); out[k].amount = max(out[k].amount, p) } }
        else { out.append(Issue(kind: .doorBlocked, severity: hard ? .error : .warning, items: [it.id], amount: p)) }
      }
    }
    if let c = clearance(i) { out.append(c) }
    return out
  }
  private func clipToDoor(_ z: PlanGeometry.DoorZone, _ f: Footprint) -> (Double, Double)? {
    let a = z.poly[0], n = Vec2(-z.along.y, z.along.x), s = simd_dot((z.poly.reduce(.zero, +) / Double(z.poly.count)) - a, n) > 0 ? n : -n
    let p = clip(clip(f.corners, s, simd_dot(a, s) + 0.6), -s, -simd_dot(a, s)).map { simd_dot($0 - z.origin, z.along) }
    guard let lo = p.min(), let hi = p.max() else { return nil }
    return (lo, hi)
  }

  /// A plain cabinet in the corner of an L of counters. The next counter always stands in front of it.
  private func inCorner(_ i: Int) -> Bool {
    guard items[i].asset.type == "base_cabinet" else { return false }
    let f = items[i].footprint, strip = Footprint(center: f.center + f.axes.front * (f.half.y + 0.02), half: [f.half.x, 0.02], rotation: f.rotation)
    return items.indices.contains { j in
      guard j != i, roles[j] == .counter || roles[j] == .tallKitchen || roles[j] == .fridge else { return false }
      let o = items[j].footprint
      return abs(simd_dot(o.axes.front, f.axes.front)) < 0.1 && strip.penetration(o) > 0.005
    }
  }
  /// Distance straight out from the item's front to the first thing in the way, ignoring what belongs there.
  private func clearance(_ i: Int) -> Issue? {
    let it = items[i], wanted = it.asset.frontClearance, role = roles[i]
    guard it.asset.support == .floor, wanted > 0.2, !inCorner(i), !role.isMovableSeat, role != .coffeeTable, role != .ottoman else { return nil }
    let f = it.footprint
    var best = wanted, who: Int?
    func probe(_ poly: [Vec2], _ j: Int?) {
      let local = poly.map { Geo.rotate($0 - f.center, -f.rotation) }, w = f.half.x * 0.7
      let p = clip(clip(clip(local, [1, 0], w), [-1, 0], w), [0, -1], -f.half.y + 0.02)
      if let d = p.map(\.y).min().map({ max(0, $0 - f.half.y) }), d < best { best = d; who = j }
    }
    for w in geo.walls where w.foot.distance(to: f.center) < f.radius + wanted { probe(w.foot.corners, nil) }
    for j in items.indices where j != i && items[j].asset.support == .floor && !roles[j].isMovableSeat {
      let lounge = role == .sofa || role == .armchair
      if lounge && [.coffeeTable, .ottoman, .sideTable, .armchair, .sofa].contains(roles[j]) { continue }
      if role == .bed && [.bench, .ottoman, .nightstand].contains(roles[j]) { continue }
      let o = items[j].footprint
      if simd_distance(o.center, f.center) < o.radius + f.radius + wanted { probe(o.corners, j) }
    }
    guard best < wanted - 0.02 else { return nil }
    return Issue(kind: .tightClearance, severity: best < min(0.6, wanted * 0.75) ? .warning : .hint, items: [it.id] + (who.map { [items[$0].id] } ?? []), amount: best, wanted: wanted)
  }

  // MARK: Walkways

  static let walkway = 0.76
  /// Finds the narrowest point on the widest route from the main door to every other door and large item.
  func walkways() -> [Issue] { geo.rooms.flatMap(walkways) }
  func walkways(_ room: PlanGeometry.RoomShape) -> [Issue] {
    let lo = room.poly.reduce(room.poly[0], simd_min), hi = room.poly.reduce(room.poly[0], simd_max), step = max(0.1, max(hi.x - lo.x, hi.y - lo.y) / 150)
    let here = items.indices.filter { items[$0].elevation < 1.8 && items[$0].asset.support == .floor && Geo.contains(room.poly, items[$0].position) }
    guard !here.isEmpty else { return [] }
    let W = Int((hi.x - lo.x) / step) + 1, H = Int((hi.y - lo.y) / step) + 1
    var obstacles: [(foot: Footprint, item: Int?)] = geo.walls.filter { w in w.foot.distance(to: (lo + hi) / 2) < simd_distance(lo, hi) / 2 + 0.2 }.map { ($0.foot, nil) }
    for i in here where !roles[i].isMovableSeat { obstacles += solids[i].filter { $0.y0 < 1.8 }.map { ($0.foot, i) } }
    let gates = geo.doors.filter { Geo.contains(room.poly, $0.origin + (($0.poly.reduce(.zero, +) / Double($0.poly.count)) - $0.origin) * 0.5) }
    func at(_ c: Int) -> Vec2 { lo + Vec2(Double(c % W) + 0.5, Double(c / W) + 0.5) * step }
    func cell(_ p: Vec2) -> Int? { let q = (p - lo) / step; return q.x >= 0 && q.y >= 0 && Int(q.x) < W && Int(q.y) < H ? Int(q.y) * W + Int(q.x) : nil }
    // Clearance per cell. Openings in walls are not obstacles for someone walking through them.
    var clear = [Double](repeating: 0, count: W * H)
    for c in clear.indices {
      let p = at(c)
      guard Geo.contains(room.poly, p) else { continue }
      var d = 1.0
      for o in obstacles {
        guard simd_distance_squared(p, o.foot.center) < pow(o.foot.radius + d, 2) else { continue }
        if o.item == nil, gates.contains(where: { simd_distance(p, $0.origin) < 0.45 }) { continue }
        d = min(d, o.foot.distance(to: p))
      }
      clear[c] = max(0, d)
    }
    guard let start = gates.first.flatMap({ g in clear.indices.filter { simd_distance(at($0), g.origin) < 0.5 }.max { clear[$0] < clear[$1] } }) ?? clear.indices.max(by: { clear[$0] < clear[$1] }) else { return [] }
    // Widest-path search: buckets by clearance, widest first.
    var width = [Double](repeating: -1, count: W * H), neck = [Int](repeating: -1, count: W * H), buckets = [[Int]](repeating: [], count: 101)
    width[start] = clear[start]; neck[start] = start; buckets[Int(clear[start] * 100)].append(start)
    var b = 100
    while b >= 0 {
      guard let c = buckets[b].popLast() else { b -= 1; continue }
      if Int(width[c] * 100) != b { continue }
      let x = c % W, y = c / W
      for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] where x + dx >= 0 && x + dx < W && y + dy >= 0 && y + dy < H {
        let n = (y + dy) * W + x + dx, v = min(width[c], clear[n])
        if v > width[n] + 1e-9 && clear[n] > 0 { width[n] = v; neck[n] = clear[n] <= width[c] ? n : neck[c]; buckets[Int(v * 100)].append(n) }
      }
    }
    var found: [String: Issue] = [:]
    func judge(_ cells: [Int]) {
      guard let best = cells.max(by: { width[$0] < width[$1] }), width[best] * 2 < Self.walkway else { return }
      let p = neck[best] >= 0 ? at(neck[best]) : at(best)
      let near = obstacles.map { ($0, $0.foot.distance(to: p)) }.sorted { $0.1 < $1.1 }
      guard let a = near.first else { return }
      // The grid is coarse, so measure the real gap between what stands on either side.
      let other = near.dropFirst().first { o in
        let u = nearest(a.0.foot, p) - p, v = nearest(o.0.foot, p) - p
        // Something standing against a wall is not a gap to walk through.
        return (o.0.item != a.0.item || o.0.item == nil) && o.0.foot.gap(to: a.0.foot) > 0.02 && simd_dot(u, v) < 0.3 * simd_length(u) * simd_length(v)
      }
      let gap = other.map { $0.0.foot.gap(to: a.0.foot) } ?? a.1 * 2
      let who = [a.0.item, other?.0.item].compactMap { $0 }
      guard gap < Self.walkway - 0.01, !who.isEmpty else { return }
      let ids = who.map { items[$0].id }, key = ids.map(\.uuidString).sorted().joined()
      if found[key].map({ $0.amount > gap }) ?? true { found[key] = Issue(kind: .tightWalkway, severity: gap < 0.6 ? .warning : .hint, items: ids, amount: gap, wanted: Self.walkway) }
    }
    for g in gates.dropFirst() { judge(clear.indices.filter { simd_distance(at($0), g.origin) < 0.45 }) }
    for i in here where items[i].asset.frontClearance >= 0.6 && !inCorner(i) && !roles[i].isMovableSeat && roles[i] != .diningTable {
      let f = items[i].footprint, zone = Footprint(center: f.center + f.axes.front * (f.half.y + 0.3), half: [f.half.x, 0.3], rotation: f.rotation)
      let cells = clear.indices.filter { zone.contains(at($0)) }
      // Beds are entered from the side.
      let side = roles[i] == .bed ? clear.indices.filter { let d = f.distance(to: at($0)); return d > 0 && d < 0.5 } : []
      judge(cells + side)
    }
    return found.sorted { $0.key < $1.key }.map(\.value)
  }
  private func nearest(_ f: Footprint, _ p: Vec2) -> Vec2 {
    f.center + Geo.rotate(simd_clamp(Geo.rotate(p - f.center, -f.rotation), -f.half, f.half), f.rotation)
  }
}
