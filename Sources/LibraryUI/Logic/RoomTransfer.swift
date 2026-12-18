import DesignCore
import Foundation
import GeometryKit
import simd

/// Saves a furnished room and fits it into another one. Things against a wall stay against a wall, sets such as a
/// table with its chairs move together, and whatever cannot fit is reported.
enum RoomTransfer {
  struct Unplaced: Identifiable { var id = UUID(); var name: String, reason: String }
  struct Result { var items: [PlacedItem], unplaced: [Unplaced] }

  static func capture(_ room: UUID, name: String, design: Design, plan: FloorPlan) -> StyledRoom? {
    guard let r = plan.room(room), let facts = RoomFacts(plan, room) else { return nil }
    // The same frame `fit` works in: level, with the origin in the middle of the room's bounds.
    let frame = Target(facts, plan, room)
    let roots = design.items.filter { i in Geo.contains(facts.polygon, i.position) && (i.parent.flatMap(design.item) == nil) }
    let items = roots.flatMap { [$0] + design.descendants(of: $0.id) }.map { var i = $0; i.position = frame.fromPlan(i.position); i.rotation = Geo.normalized(angle: i.rotation - frame.angle); return i }
    return StyledRoom(name: name, kind: r.kind, items: items, wall: RoomPaint.mainWall(room: room, plan: plan, design: design),
                      floor: design.floorFinish(room), size: frame.size)
  }

  /// `keep` are items already in the room that stay. Tries all four orientations and returns the best.
  static func fit(_ s: StyledRoom, into room: UUID, plan: FloorPlan, keep: [PlacedItem]) -> Result? {
    guard let facts = RoomFacts(plan, room) else { return nil }
    let target = Target(facts, plan, room)
    var best: (score: Double, result: Result)?
    for turn in 0..<4 {
      var f = Fitter(source: s, turn: turn, target: target, keep: keep)
      let (r, score) = f.run()
      if best == nil || score > (best?.score ?? 0) + 1e-6 { best = (score, r) }
    }
    return best?.result
  }

  /// Replaces or adds to what is in the room and applies its finishes.
  static func apply(_ s: StyledRoom, to room: UUID, plan: FloorPlan, replacing: Bool, design d: inout Design) -> [Unplaced] {
    let inside = Set(RoomFacts.items(in: room, d, plan).map(\.id))
    var next = d
    if replacing {
      // Fixtures from the floor plan stay, and so does a table that holds something locked.
      let locked = d.items.filter { inside.contains($0.id) && ($0.locked || $0.builtIn == true) }
      var stay = Set(locked.map(\.id))
      for var i in locked { while let p = i.parent, let up = d.item(p), stay.insert(p).inserted { i = up } }
      next.items.removeAll { inside.contains($0.id) && !stay.contains($0.id) }
    }
    let here = next.items.filter { inside.contains($0.id) }
    guard let r = fit(s, into: room, plan: plan, keep: here) else { return [] }
    next.items += r.items
    if let w = s.wall { RoomPaint.walls(w, room: room, plan: plan, in: &next) }
    if let f = s.floor { RoomPaint.floor(f, room: room, plan: plan, in: &next) }
    d = next
    return r.unplaced
  }
}

/// The room being filled, turned so its longest wall is level, with the origin at the centre of its bounds.
private struct Target {
  struct Edge { var a: Vec2, b: Vec2, inward: Vec2, half: Double, openings: [(range: ClosedRange<Double>, low: Double, high: Double)] }
  var polygon: [Vec2], edges: [Edge], doors: [Footprint], size: Vec2, height: Double, angle: Double, origin: Vec2

  init(_ f: RoomFacts, _ plan: FloorPlan, _ room: UUID) {
    let longest = f.edges.max { $0.length < $1.length }
    var t = longest.map { atan2(-($0.b - $0.a).y, ($0.b - $0.a).x) } ?? 0
    t -= (t / (.pi / 2)).rounded() * (.pi / 2)
    if abs(t) < 0.02 { t = 0 }
    angle = t
    let turned = f.polygon.map { Geo.rotate($0, -t) }
    let lo = turned.reduce(turned[0], simd_min), hi = turned.reduce(turned[0], simd_max), c = (lo + hi) / 2
    origin = c; size = hi - lo; height = f.height
    polygon = turned.map { $0 - c }
    var blocked: [Footprint] = []
    edges = f.edges.map { e in
      let a = Geo.rotate(e.a, -t) - c, b = Geo.rotate(e.b, -t) - c, n = Geo.rotate(e.inward, -t), length = simd_distance(a, b), d = (b - a) / max(length, 1e-9)
      let forward = plan.wall(e.wall).flatMap { plan.corner($0.start) }.map { simd_distance($0, e.a) < 1e-6 } ?? true
      let open = plan.openings(on: e.wall).map { o -> (range: ClosedRange<Double>, low: Double, high: Double) in
        let at = forward ? o.offset : length - o.offset
        if o.kind != .window {
          let depth = o.swing == e.side ? o.reach ?? 0.6 : 0.6
          blocked.append(Footprint(center: a + d * at + n * (e.thickness / 2 + depth / 2), half: [o.width / 2, depth / 2], rotation: Geo.angle(facing: n)))
        }
        return (at - o.width / 2...at + o.width / 2, o.sill, o.sill + o.height)
      }
      return Edge(a: a, b: b, inward: n, half: e.thickness / 2, openings: open)
    }
    doors = blocked
  }
  /// Wholly inside the walls, allowing 1.5 cm for measurement.
  func holds(_ f: Footprint) -> Bool {
    let c = f.corners
    guard c.allSatisfy({ Geo.contains(polygon, $0) }), !polygon.contains(where: f.contains) else { return false }
    return edges.allSatisfy { e in
      let d = simd_normalize(e.b - e.a), l = simd_distance(e.a, e.b)
      return c.allSatisfy { p in
        let t = simd_dot(p - e.a, d), away = simd_dot(p - e.a, e.inward)
        return t < 0 || t > l || away < -1e-6 || away >= e.half - 0.015
      }
    }
  }
  func toPlan(_ p: Vec2) -> Vec2 { Geo.rotate(p + origin, angle) }
  func fromPlan(_ p: Vec2) -> Vec2 { Geo.rotate(p, -angle) - origin }
}

/// Collision boxes of an item where it stands.
private struct Body {
  var boxes: [(foot: Footprint, low: Double, high: Double)]
  init(_ i: PlacedItem, _ shape: ItemShape) {
    boxes = shape.boxes.map { b in
      let c = (b.min + b.max) / 2, h = (b.max - b.min) / 2
      return (Footprint(center: i.position + Geo.rotate([c.x, c.z], i.rotation), half: [h.x, h.z], rotation: i.rotation), i.elevation + b.min.y, i.elevation + b.max.y)
    }
  }
  func hits(_ o: Body) -> Bool {
    boxes.contains { a in o.boxes.contains { b in min(a.high, b.high) - max(a.low, b.low) > 0.01 && a.foot.penetration(b.foot) > 0.02 } }
  }
}

private struct Fitter {
  /// Items that move as one. Positions are in the source room's frame, turned.
  struct Group {
    var items: [PlacedItem]
    var lead: PlacedItem { items[0] }
    var support: Support { lead.asset.support }
    var area: Double { items.reduce(0) { $0 + $1.asset.size.x * $1.asset.size.z } }
    var onWall: Bool { support == .wall }
    var bounds: (min: Vec2, max: Vec2) {
      let c = items.flatMap(\.footprint.corners)
      return c.reduce((c[0], c[0])) { (simd_min($0.0, $1), simd_max($0.1, $1)) }
    }
    /// Order of placing: big things on walls, then the rest, then what hangs, then rugs.
    var rank: Int { switch support { case .floor, .surface: lead.asset.backToWall ? 0 : 1; case .wall: 2; case .ceiling: 3; case .rug: 4 } }
  }
  struct Pose { var offset: Vec2, turn: Double, pivot: Vec2
    func apply(_ i: PlacedItem) -> PlacedItem {
      var n = i; n.position = pivot + Geo.rotate(i.position - pivot, turn) + offset; n.rotation = Geo.normalized(angle: i.rotation + turn); return n
    }
  }
  let target: Target, sourceSize: Vec2
  var groups: [Group], children: [UUID: [PlacedItem]] = [:], shapes: [Asset: ItemShape] = [:]
  var placed: [(source: Group, pose: Pose)] = []
  var bodies: [(support: Support, body: Body)] = []
  var displacement = 0.0

  init(source s: StyledRoom, turn: Int, target: Target, keep: [PlacedItem]) {
    self.target = target
    let a = Double(turn) * .pi / 2
    sourceSize = turn % 2 == 0 ? s.size : [s.size.y, s.size.x]
    let ids = Set(s.items.map(\.id))
    let all = s.items.map { i -> PlacedItem in
      var n = i; n.position = Geo.rotate(i.position, a); n.rotation = Geo.normalized(angle: i.rotation + a); n.locked = false; return n
    }
    var roots: [PlacedItem] = []
    for i in all { if let p = i.parent, ids.contains(p) { children[p, default: []].append(i) } else { roots.append(i) } }
    groups = Self.group(roots)
    for i in keep + s.items where shapes[i.asset] == nil { shapes[i.asset] = FurnitureBuilder.shape(i.asset) }
    for var i in keep {
      i.position = target.fromPlan(i.position); i.rotation -= target.angle
      bodies.append((i.asset.support, body(i)))
    }
  }
  func body(_ i: PlacedItem) -> Body { Body(i, shapes[i.asset] ?? .bounding(i.asset)) }

  static func group(_ items: [PlacedItem]) -> [Group] {
    var owner = Array(items.indices)
    func root(_ i: Int) -> Int { owner[i] == i ? i : root(owner[i]) }
    for i in items.indices { for j in items.indices where i < j && together(items[i], items[j]) { owner[root(j)] = root(i) } }
    var sets: [Int: [PlacedItem]] = [:]
    for i in items.indices { sets[root(i), default: []].append(items[i]) }
    return sets.values.map { Group(items: $0.sorted { a, b in lead(a) == lead(b) ? a.id.uuidString < b.id.uuidString : lead(a) > lead(b) }) }
      .sorted { ($0.rank, -$0.area, $0.lead.id.uuidString) < ($1.rank, -$1.area, $1.lead.id.uuidString) }
  }
  private static func lead(_ i: PlacedItem) -> Double { i.asset.size.x * i.asset.size.z * (i.asset.category == .seating ? 1 : 3) }
  /// Chairs with their table or desk, nightstands with their bed, and things that already overlap.
  private static func together(_ a: PlacedItem, _ b: PlacedItem) -> Bool {
    guard a.asset.support == .floor, b.asset.support == .floor else { return false }
    let gap = distance(a.footprint, b.footprint)
    if gap < 0.001, a.footprint.penetration(b.footprint) > 0.03 { return true }
    for (x, y) in [(a, b), (b, a)] {
      let t = y.asset.type ?? "", small = x.asset.size.x < 0.8
      let work = y.asset.category == .tables && !t.contains("coffee") && !t.contains("side") || t.contains("desk") || t.contains("island")
      if small, x.asset.category == .seating, work, gap < 0.45 { return true }
      if small, y.asset.category == .beds, x.asset.category != .seating, gap < 0.25 { return true }
    }
    return false
  }
  private static func distance(_ a: Footprint, _ b: Footprint) -> Double {
    if a.penetration(b) > 0 { return 0 }
    func near(_ p: Footprint, _ q: Footprint) -> Double {
      let c = q.corners
      return p.corners.map { v in (0..<4).map { simd_distance(v, Geo.closest(on: c[$0], c[($0 + 1) % 4], to: v).point) }.min() ?? 0 }.min() ?? 0
    }
    return min(near(a, b), near(b, a))
  }

  mutating func run() -> (RoomTransfer.Result, Double) {
    var unplaced: [RoomTransfer.Unplaced] = [], queue = groups, score = 0.0
    while !queue.isEmpty {
      let g = queue.removeFirst()
      if let pose = place(g) {
        placed.append((g, pose))
        bodies += g.items.map { ($0.asset.support, body(pose.apply($0))) }
        score += g.area + Double(g.items.count) * 2
      } else if g.items.count > 1 {
        queue.insert(contentsOf: g.items.map { Group(items: [$0]) }, at: 0)
      } else {
        unplaced.append(.init(name: g.lead.asset.name, reason: reason(g.lead)))
        for c in family(g.lead.id) { unplaced.append(.init(name: c.asset.name, reason: "It sat on the \(g.lead.asset.name.lowercased())")) }
      }
    }
    var out: [PlacedItem] = []
    for (g, pose) in placed {
      for i in g.items {
        let all = [i] + family(i.id), ids = Dictionary(uniqueKeysWithValues: all.map { ($0.id, UUID()) })
        for c in all {
          var n = pose.apply(c)
          n.id = ids[c.id] ?? UUID(); n.parent = c.parent.flatMap { ids[$0] }
          n.position = target.toPlan(n.position); n.rotation = Geo.normalized(angle: n.rotation + target.angle)
          out.append(n)
        }
      }
    }
    return (.init(items: out, unplaced: unplaced), score - displacement * 0.15)
  }
  private func family(_ id: UUID) -> [PlacedItem] { (children[id] ?? []).flatMap { [$0] + family($0.id) } }
  private func reason(_ i: PlacedItem) -> String {
    let s = i.asset.size, room = target.size
    if i.elevation + s.y > target.height + 0.01 { return "Too tall for this room" }
    if min(s.x, s.z) > min(room.x, room.y) || max(s.x, s.z) > max(room.x, room.y) { return "Too big for this room" }
    return i.asset.support == .wall ? "No free wall space" : "No free space left"
  }

  /// Where the group would like to be, then the nearest place that works.
  private mutating func place(_ g: Group) -> Pose? {
    guard g.items.allSatisfy({ $0.elevation + $0.asset.size.y <= target.height + 0.01 }) else { return nil }
    let b = g.bounds, c = (b.min + b.max) / 2, half = (b.max - b.min) / 2
    var goal = Vec2.zero, anchored = (x: false, y: false)
    (goal.x, anchored.x) = Self.map(c.x, half.x, sourceSize.x, target.size.x)
    (goal.y, anchored.y) = Self.map(c.y, half.y, sourceSize.y, target.size.y)
    // Keep the spacing to a close neighbour that has already been placed, on axes not held by a wall.
    if let n = neighbour(g) {
      let p = n.pose.pivot + Geo.rotate(c - n.pose.pivot, n.pose.turn) + n.pose.offset
      if !anchored.x { goal.x = p.x }
      if !anchored.y { goal.y = p.y }
    }
    let start = Pose(offset: goal - c, turn: 0, pivot: c)
    let tries = g.onWall ? wallPoses(g, c, goal) : (g.lead.asset.backToWall && touchesWall(g) ? slides(g, start) + wallPoses(g, c, goal) : [start] + nearby(start) + sweep(g, c, goal))
    for p in (g.onWall ? tries : [start] + tries) where works(g, p) {
      displacement += simd_length(p.offset - start.offset) + abs(sin(p.turn / 2))
      return p
    }
    return nil
  }
  /// Gaps under 60 cm are kept; anything further from the walls scales with the room.
  private static func map(_ c: Double, _ half: Double, _ from: Double, _ to: Double) -> (Double, Bool) {
    let low = c - half + from / 2, high = from / 2 - c - half
    if low < 0.6, low < high - 0.05 { return (-to / 2 + low + half, true) }
    if high < 0.6, high < low - 0.05 { return (to / 2 - high - half, true) }
    return (c * to / max(from, 0.01), false)
  }
  private func neighbour(_ g: Group) -> (source: Group, pose: Pose)? {
    func gap(_ o: Group) -> Double { g.items.flatMap { i in o.items.map { Self.distance(i.footprint, $0.footprint) + simd_distance(i.position, $0.position) * 0.1 } }.min() ?? .infinity }
    let near = placed.filter { $0.source.support == .floor }.map { ($0, gap($0.source)) }.min { $0.1 < $1.1 }
    return near.flatMap { $0.1 < 1.3 ? $0.0 : nil }
  }
  private func touchesWall(_ g: Group) -> Bool {
    let back = g.lead.position - Geo.facing(g.lead.rotation) * (g.lead.asset.size.z / 2), lim = sourceSize / 2 - Vec2(0.35, 0.35)
    return abs(back.x) > lim.x || abs(back.y) > lim.y
  }
  private func slides(_ g: Group, _ p: Pose) -> [Pose] {
    let along = Geo.rotate([1, 0], g.lead.rotation)
    return (1...Int(max(target.size.x, target.size.y) / 0.1)).flatMap { k in [1.0, -1.0].map { s in var n = p; n.offset += along * (Double(k) * 0.1 * s); return n } }
      .prefix(24).map { $0 }
  }
  private func nearby(_ p: Pose) -> [Pose] {
    var found: [(Double, Pose)] = []
    for i in -8...8 { for j in -8...8 where (i, j) != (0, 0) {
      let o = Vec2(Double(i), Double(j)) * 0.1
      var n = p; n.offset += o; found.append((simd_length(o), n))
    } }
    return found.sorted { ($0.0, $0.1.offset.x, $0.1.offset.y) < ($1.0, $1.1.offset.x, $1.1.offset.y) }.map(\.1)
  }
  /// Backs against every wall, nearest to the goal first. Walls needing no turn come first.
  private func wallPoses(_ g: Group, _ c: Vec2, _ goal: Vec2) -> [Pose] {
    var found: [(Double, Pose)] = []
    for e in target.edges {
      let length = simd_distance(e.a, e.b), d = (e.b - e.a) / max(length, 1e-9)
      var turn = Geo.angle(facing: e.inward) - g.lead.rotation
      turn = atan2(sin(turn), cos(turn))
      let gap = g.onWall ? 0.002 : 0.01, inset = e.half + gap + g.lead.asset.size.z / 2, half = g.lead.asset.size.x / 2
      guard length - 2 * half > 0 else { continue }
      let wanted = simd_dot(goal + (Geo.rotate(g.lead.position - c, turn)) - e.a, d)
      let spots = [min(max(wanted, half + e.half), length - half - e.half)] + stride(from: half + e.half, through: length - half - e.half, by: 0.1)
      for s in spots {
        let at = e.a + d * s + e.inward * inset
        let pose = Pose(offset: at - (c + Geo.rotate(g.lead.position - c, turn)), turn: turn, pivot: c)
        found.append((simd_distance(c + pose.offset, goal) + abs(turn) * 2, pose))
      }
    }
    return found.sorted { $0.0 < $1.0 }.map(\.1)
  }
  private func sweep(_ g: Group, _ c: Vec2, _ goal: Vec2) -> [Pose] {
    var found: [(Double, Pose)] = []
    for turn in [0, Double.pi / 2] {
      for x in stride(from: -target.size.x / 2, through: target.size.x / 2, by: 0.15) {
        for y in stride(from: -target.size.y / 2, through: target.size.y / 2, by: 0.15) {
          let p = Vec2(x, y)
          found.append((simd_distance(p, goal) + turn, Pose(offset: p - c, turn: turn, pivot: c)))
        }
      }
    }
    return found.sorted { $0.0 < $1.0 }.map(\.1)
  }
  private func works(_ g: Group, _ p: Pose) -> Bool {
    for i in g.items.map(p.apply) {
      guard target.holds(i.footprint) else { return false }
      if i.asset.support == .wall, !clearOfOpenings(i) { return false }
      if i.asset.support == .floor, target.doors.contains(where: { $0.penetration(i.footprint) > 0.02 }) { return false }
      if i.asset.support == .rug { if bodies.contains(where: { $0.support == .rug && body(i).hits($0.body) }) { return false }; continue }
      let b = body(i)
      if bodies.contains(where: { $0.support != .rug && b.hits($0.body) }) { return false }
    }
    return true
  }
  private func clearOfOpenings(_ i: PlacedItem) -> Bool {
    let half = i.asset.size.x / 2, low = i.elevation, high = low + i.asset.size.y
    return target.edges.allSatisfy { e in
      let d = simd_normalize(e.b - e.a), t = simd_dot(i.position - e.a, d), away = simd_dot(i.position - e.a, e.inward)
      guard t > 0, t < simd_distance(e.a, e.b), away > -0.05, away < e.half + i.asset.size.z, simd_dot(Geo.facing(i.rotation), e.inward) > 0.9 else { return true }
      return e.openings.allSatisfy { $0.range.upperBound <= t - half || $0.range.lowerBound >= t + half || $0.high <= low || $0.low >= high }
    }
  }
}
