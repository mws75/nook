import CatalogKit
import DesignCore
import Foundation
import GeometryKit
import LayoutKit
import PlanKit
import simd

/// Counters, sinks, showers and appliances on the floor plan. They are ordinary items of the design, so 3D shows the same ones.
enum Fixtures {
  static let kitchen = ["sink_cabinet", "range", "refrigerator", "dishwasher", "tall_cabinet", "kitchen_island", "range_hood"]
  static let bathroom = ["bath_vanity", "pedestal_sink", "toilet", "shower", "bathtub"]
  static let laundry = ["washer", "dryer"]

  static func name(_ type: String) -> String {
    switch type {
    case "base_cabinet": "Counter"; case "wall_cabinet": "Upper cabinet"; case "sink_cabinet": "Sink"; case "range": "Stove"; case "refrigerator": "Fridge"; case "dishwasher": "Dishwasher"
    case "tall_cabinet": "Pantry"; case "kitchen_island": "Island"; case "range_hood": "Hood"; case "bath_vanity": "Vanity"; case "pedestal_sink": "Sink"; case "toilet": "Toilet"
    case "shower": "Shower"; case "bathtub": "Tub"; case "washer": "Washer"; case "dryer": "Dryer"; default: BuiltInCatalog.asset(type: type)?.name ?? type
    }
  }
  static func name(_ a: Asset) -> String { a.type.map(name) ?? a.name }
  static func new(_ type: String) -> PlacedItem? { BuiltInCatalog.asset(type: type).map { var i = PlacedItem(asset: $0, position: .zero); i.asset.id = UUID(); i.builtIn = true; return i } }

  // MARK: Walls to stand against

  /// One straight inside wall of a room, with `normal` pointing into it.
  struct Stretch {
    var room: UUID, walls: Set<UUID>, a: Vec2, dir: Vec2, length: Double
    /// The wall faces before and after it, where those meet it at a square inside corner.
    var previous: Int?, next: Int?
    var normal: Vec2 { Vec2(-dir.y, dir.x) }
    func along(_ p: Vec2) -> Double { simd_dot(p - a, dir) }
    func away(_ p: Vec2) -> Double { simd_dot(p - a, normal) }
  }
  private struct Side { var wall: WallSegment, a: Vec2, b: Vec2, dir: Vec2; var normal: Vec2 { Vec2(-dir.y, dir.x) } }
  /// Every wall face in a room: its outline, both sides of walls that end in open space, and walls standing free.
  static func stretches(_ plan: FloorPlan, _ room: Room) -> [Stretch] {
    struct Half: Hashable { var from: UUID, to: UUID }
    var side: [Half: Side] = [:], out: [UUID: [UUID]] = [:]
    for w in plan.walls {
      guard let g = plan.segment(w) else { continue }
      side[Half(from: w.start, to: w.end)] = Side(wall: g, a: g.a, b: g.b, dir: g.direction)
      side[Half(from: w.end, to: w.start)] = Side(wall: g, a: g.b, b: g.a, dir: -g.direction)
      out[w.start, default: []].append(w.end); out[w.end, default: []].append(w.start)
    }
    // At each corner take the first wall met when turning through the room. At a wall's free end that is its other side.
    func after(_ h: Half) -> Half? {
      guard let d = side[h]?.dir else { return nil }
      let back = atan2(-d.y, -d.x)
      func turn(_ c: UUID) -> Double {
        if c == h.from { return 2 * .pi }
        guard let e = side[Half(from: h.to, to: c)]?.dir else { return 10 }
        let t = (back - atan2(e.y, e.x)).truncatingRemainder(dividingBy: 2 * .pi)
        return t <= 1e-9 ? t + 2 * .pi : t
      }
      return out[h.to]?.min { turn($0) < turn($1) }.map { Half(from: h.to, to: $0) }
    }
    let ring = plan.polygon(room), c = room.corners
    var starts = c.indices.map { Half(from: c[$0], to: c[($0 + 1) % c.count]) }
    // Walls inside the room that do not touch its outline.
    for w in plan.walls {
      for h in [Half(from: w.start, to: w.end), Half(from: w.end, to: w.start)] {
        guard let e = side[h] else { continue }
        let p = (e.a + e.b) / 2 + e.normal * (e.wall.thickness / 2 + 0.01)
        if Geo.contains(ring, p), plan.room(at: p)?.id == room.id { starts.append(h) }
      }
    }
    var seen: Set<Half> = [], result: [Stretch] = []
    for s in starts where side[s] != nil && !seen.contains(s) {
      var loop: [Side] = [], h = s
      while seen.insert(h).inserted, let e = side[h] { loop.append(e); guard let n = after(h) else { break }; h = n }
      result += faces(loop, room.id, first: result.count)
    }
    return result
  }
  /// Joins the sides of a loop into straight faces, cut where they meet.
  private static func faces(_ loop: [Side], _ room: UUID, first: Int) -> [Stretch] {
    func straight(_ p: Side, _ q: Side) -> Bool { simd_dot(p.dir, q.dir) > 0.9987 && abs(p.wall.thickness - q.wall.thickness) < 1e-6 }
    func before(_ i: Int) -> Side { loop[(i + loop.count - 1) % loop.count] }
    let starts = loop.indices.filter { !straight(before($0), loop[$0]) }
    /// Where one face ends and the next begins.
    func meet(_ p: Side, _ q: Side) -> (Vec2, Vec2) {
      let x = p.b + p.normal * (p.wall.thickness / 2), y = q.a + q.normal * (q.wall.thickness / 2), k = Geo.cross(p.dir, q.dir)
      guard abs(k) > 0.05 else { return (x, y) }
      let m = x + p.dir * (Geo.cross(y - x, q.dir) / k)
      return (m, m)
    }
    var out: [Stretch] = []
    for (k, i) in starts.enumerated() {
      let n = (starts[(k + 1) % starts.count] - i + loop.count - 1) % loop.count + 1
      let part = (0..<n).map { loop[(i + $0) % loop.count] }
      let last = part[n - 1], follow = loop[(i + n) % loop.count], dir = part[0].dir
      let a = meet(before(i), part[0]).1, b = meet(last, follow).0
      var s = Stretch(room: room, walls: Set(part.map(\.wall.id)), a: a, dir: dir, length: max(0, simd_dot(b - a, dir)))
      // Inside corners turn towards the room. Anything else ends a run.
      if Geo.cross(before(i).dir, dir) > 0.99 { s.previous = first + (k + starts.count - 1) % starts.count }
      if Geo.cross(last.dir, follow.dir) > 0.99 { s.next = first + (k + 1) % starts.count }
      out.append(s)
    }
    return out
  }
  static func nearest(_ s: [Stretch], _ p: Vec2) -> (index: Int, t: Double, distance: Double)? {
    s.indices.map { i in let t = min(s[i].length, max(0, s[i].along(p))); return (i, t, simd_distance(s[i].a + s[i].dir * t, p)) }.min { $0.2 < $1.2 }
  }

  // MARK: Counter runs

  enum Run: String, CaseIterable { case counter, upper
    var type: String { self == .counter ? "base_cabinet" : "wall_cabinet" }
    var asset: Asset? { BuiltInCatalog.asset(type: type) }
  }
  static let widest = 1.22, narrowest = 0.3, usual = 0.61

  /// Cabinet widths filling a length. Empty when it is too short for one.
  static func widths(_ length: Double) -> [Double] {
    guard length >= narrowest - 1e-6 else { return [] }
    let n = max(Int((length / widest - 1e-6).rounded(.up)), Int((length / usual).rounded()), 1)
    return Array(repeating: length / Double(n), count: n)
  }

  /// Parts of a wall, within `lo...hi`, where this kind of cabinet can stand.
  static func free(_ s: Stretch, _ lo: Double, _ hi: Double, _ run: Run, plan: FloorPlan, items: [PlacedItem]) -> [ClosedRange<Double>] {
    guard let asset = run.asset, hi > lo else { return [] }
    let bottom = run == .counter ? 0 : asset.mountHeight, top = bottom + asset.size.y, depth = asset.size.z
    var taken: [(Double, Double)] = []
    for o in plan.openings where s.walls.contains(o.wall) {
      guard let g = plan.wall(o.wall).flatMap(plan.segment) else { continue }
      // A counter runs under a window; nothing stands in a doorway.
      if o.kind == .window, o.sill >= top - 0.12 || o.sill + o.height <= bottom { continue }
      if o.kind != .window, o.height <= bottom { continue }
      let t = s.along(g.point(at: o.offset)), pad = o.kind == .window ? 0 : 0.05
      taken.append((t - o.width / 2 - pad, t + o.width / 2 + pad))
    }
    // Cabinets cannot hang where the wall is too low.
    for w in plan.segments where s.walls.contains(w.id) && w.height < top - 0.01 && run == .upper { let a = s.along(w.a), b = s.along(w.b); taken.append((min(a, b), max(a, b))) }
    func block(_ corners: [Vec2]) {
      let t = corners.map(s.along), d = corners.map(s.away)
      if let t0 = t.min(), let t1 = t.max(), let d0 = d.min(), let d1 = d.max(), d0 < depth - 0.02, d1 > 0.02, t1 > lo + 0.005, t0 < hi - 0.005 { taken.append((t0, t1)) }
    }
    for i in items where i.parent == nil && (i.asset.support == .floor || i.asset.support == .wall) && i.elevation < top - 0.01 && i.elevation + i.asset.size.y > bottom + 0.01 { block(i.footprint.corners) }
    for w in plan.segments where !s.walls.contains(w.id) { block(w.footprint.corners) }
    var out: [ClosedRange<Double>] = [], at = lo
    for (a, b) in taken.sorted(by: { $0.0 < $1.0 }) { if a > at { out.append(at...min(a, hi)) }; at = max(at, b); if at >= hi { break } }
    if at < hi { out.append(at...hi) }
    return out.filter { $0.upperBound - $0.lowerBound >= narrowest - 1e-6 }
  }

  /// Places along a wall worth stopping at: its ends, and the edges of what is there.
  static func stops(_ s: Stretch, _ run: Run, plan: FloorPlan, items: [PlacedItem]) -> [Double] {
    [0, s.length] + free(s, 0, s.length, run, plan: plan, items: items).flatMap { [$0.lowerBound, $0.upperBound] }
  }

  /// The wall faces a run covers. `route` lists them from where it began; `forward` tells which way round it went. The first wall keeps the corner.
  static func path(_ s: [Stretch], route: [Int], forward: Bool, from: Double, to: Double, depth: Double) -> [(index: Int, lo: Double, hi: Double)] {
    guard let first = route.first else { return [] }
    if route.count == 1 { return [(first, min(from, to), max(from, to))] }
    var parts = route.enumerated().map { k, i in
      let l = s[i].length
      let near = k == 0 ? from : forward ? depth : l - depth, far = k == route.count - 1 ? to : forward ? l : 0
      return (index: i, lo: forward ? near : far, hi: forward ? far : near)
    }
    // Begun in the corner, on the wall that is not followed: the next wall gets the corner instead.
    if parts[0].hi - parts[0].lo < depth {
      if forward { parts[1].lo = 0 } else { parts[1].hi = s[parts[1].index].length }
      parts.removeFirst()
    }
    return parts.filter { $0.hi > $0.lo }
  }

  /// Cabinets filling the free parts of a path.
  static func fill(_ run: Run, _ s: [Stretch], _ path: [(index: Int, lo: Double, hi: Double)], plan: FloorPlan, items: [PlacedItem]) -> [PlacedItem] {
    guard let first = path.first, let base = run.asset else { return [] }
    var asset = base
    // Match the cabinets already in the room.
    if let ring = plan.room(s[first.index].room).map(plan.polygon) {
      let like = items.filter { Geo.contains(ring, $0.position) && ["base_cabinet", "sink_cabinet", "wall_cabinet", "tall_cabinet"].contains($0.asset.type) }
      if let m = like.first(where: { $0.asset.type == run.type }) ?? like.first { asset = dressed(asset, like: m.asset) }
    }
    var out: [PlacedItem] = []
    for p in path {
      let w = s[p.index]
      for r in free(w, p.lo, p.hi, run, plan: plan, items: items + out) {
        var at = r.lowerBound
        for x in widths(r.upperBound - r.lowerBound) {
          out.append(cabinet(asset, width: x, back: w.a + w.dir * (at + x / 2), facing: w.normal)); at += x
        }
      }
    }
    return out
  }
  private static func cabinet(_ a: Asset, width: Double, back: Vec2, facing n: Vec2, id: UUID = UUID()) -> PlacedItem {
    var a = a; a.id = UUID(); a.size.x = width
    let off = a.support == .wall ? 0.002 : 0
    var i = PlacedItem(id: id, asset: a, position: back + n * (a.size.z / 2 + off), rotation: Geo.normalized(angle: Geo.angle(facing: n)))
    i.builtIn = true
    return i
  }
  /// The same doors and colors as another cabinet, where both have them.
  private static func dressed(_ a: Asset, like b: Asset) -> Asset {
    var a = a
    for c in ["body", "top"] where a.finishes[c] != nil { if let f = b.finishes[c] { a.finishes[c] = f } }
    if a.type != "sink_cabinet", let f = b.finishes["hardware"], b.type != "sink_cabinet" { a.finishes["hardware"] = f }
    if case .parametric(let t, var o) = a.source, case .parametric(_, let like) = b.source { for k in ["front", "handles"] { if let v = like[k] { o[k] = v } }; a.source = .parametric(type: t, options: o) }
    return a
  }

  // MARK: Fitting into a run

  private static let fitsCounter: Set<String> = ["sink_cabinet", "range", "dishwasher", "refrigerator", "tall_cabinet", "washer", "dryer"]

  struct Fitted { var item: PlacedItem, others: [PlacedItem] }

  /// Puts something into a row of counter, or a hood into upper cabinets: the cabinets there are cut back or split around it. Nil when there is no row under `target`.
  static func fit(_ item: PlacedItem, at target: Vec2, into others: [PlacedItem], plan: FloorPlan, reach: Double) -> Fitted? {
    guard let type = item.asset.type, fitsCounter.contains(type) || type == "range_hood" else { return nil }
    let hostType = type == "range_hood" ? "wall_cabinet" : "base_cabinet"
    guard let host = others.first(where: { i in
      guard i.asset.type == hostType else { return false }
      var f = i.footprint; f.half.y += 0.08
      return f.contains(target)
    }) else { return nil }
    let u = host.footprint.axes.right, n = host.footprint.axes.front
    func back(_ i: PlacedItem) -> Double { simd_dot(i.position, n) - i.asset.size.z / 2 }
    func span(_ i: PlacedItem) -> (lo: Double, hi: Double) { let c = simd_dot(i.position, u); return (c - i.asset.size.x / 2, c + i.asset.size.x / 2) }
    let line = others.filter { $0.asset.type == hostType && simd_dot($0.footprint.axes.front, n) > 0.9999 && abs(back($0) - back(host)) < 0.02 }.sorted { span($0).lo < span($1).lo }
    guard let k = line.firstIndex(where: { $0.id == host.id }) else { return nil }
    var first = k, last = k
    while first > 0, span(line[first]).lo - span(line[first - 1]).hi < 0.015 { first -= 1 }
    while last + 1 < line.count, span(line[last + 1]).lo - span(line[last]).hi < 0.015 { last += 1 }
    let row = Array(line[first...last]), lo = span(row[0]).lo, hi = span(row[row.count - 1]).hi, w = item.asset.size.x
    guard hi - lo >= w - 1e-6 else { return nil }

    // Where the left edge goes: under a window's middle, at a joint, or where it was dropped.
    var at = simd_dot(target, u) - w / 2
    let wall = plan.openings.filter { $0.kind == .window }.compactMap { o -> Double? in
      guard let g = plan.wall(o.wall).flatMap(plan.segment), abs(Geo.cross(g.direction, u)) < 0.01, abs(simd_dot(g.a, n) + g.thickness / 2 - back(host)) < 0.1 else { return nil }
      return simd_dot(g.point(at: o.offset), u) - w / 2
    }
    let joints = row.flatMap { [span($0).lo, span($0).hi] }.flatMap { [$0, $0 - w] }
    for c in [wall, joints] { if let b = c.min(by: { abs($0 - at) < abs($1 - at) }), abs(b - at) < reach { at = b; break } }
    at = min(hi - w, max(lo, at))
    // Never leave a sliver too narrow for a cabinet at either end.
    func good(_ x: Double) -> Bool { x >= lo - 1e-6 && x <= hi - w + 1e-6 && (x - lo < 1e-6 || x - lo >= narrowest - 1e-6) && (hi - w - x < 1e-6 || hi - w - x >= narrowest - 1e-6) }
    if !good(at) { at = [lo, hi - w, lo + narrowest, hi - w - narrowest].filter(good).min { abs($0 - at) < abs($1 - at) } ?? lo }

    // The cabinets it touches go, with a neighbor where the piece left over would be too narrow.
    var a = row.firstIndex { span($0).hi > at + 0.001 } ?? 0, b = row.lastIndex { span($0).lo < at + w - 0.001 } ?? row.count - 1
    while a > 0, at - span(row[a]).lo > 0.001, at - span(row[a]).lo < narrowest - 1e-6 { a -= 1 }
    while b + 1 < row.count, span(row[b]).hi - at - w > 0.001, span(row[b]).hi - at - w < narrowest - 1e-6 { b += 1 }
    var ids = row[a...b].map(\.id)
    func make(_ from: Double, _ to: Double, _ like: PlacedItem) -> [PlacedItem] {
      var x = from
      // Between two things that cannot give way, a narrow filler is better than a hole.
      let fill = to - from > 0.02 && to - from < narrowest ? [to - from] : widths(to - from)
      return fill.map { v in
        defer { x += v }
        var c = like; c.asset.id = UUID(); c.asset.size.x = v; c.asset.minSize.x = min(c.asset.minSize.x, v); c.id = ids.isEmpty ? UUID() : ids.removeFirst()
        c.position = u * (x + v / 2) + n * simd_dot(like.position, n)
        return c
      }
    }
    let fresh = make(span(row[a]).lo, at, row[a]) + make(at + w, span(row[b]).hi, row[b])
    let gone = Set(row[a...b].map(\.id))
    var rest = others.filter { !gone.contains($0.id) } + fresh
    // Things that stood on a cabinet that changed find the nearest counter left.
    for i in rest.indices where rest[i].parent.map(gone.contains) == true {
      let p = rest[i].position
      if let on = fresh.first(where: { $0.footprint.contains(p) }) { rest[i].parent = on.id; continue }
      let counters = (fresh.isEmpty ? rest : fresh).filter { $0.asset.type == hostType }
      if let on = counters.min(by: { simd_distance($0.position, p) < simd_distance($1.position, p) }) { rest[i].position = on.position; rest[i].parent = on.id } else { rest[i].parent = nil; rest[i].elevation = 0 }
    }
    var placed = item
    placed.asset = fitted(item.asset, host: host.asset)
    placed.rotation = host.rotation
    placed.position = u * (at + w / 2) + n * (back(host) + placed.asset.size.z / 2)
    if type == "range_hood" { placed.elevation = item.asset.mountHeight }
    return Fitted(item: placed, others: rest)
  }
  private static func fitted(_ a: Asset, host: Asset) -> Asset {
    switch a.type {
    case "sink_cabinet", "tall_cabinet": return dressed(a, like: host)
    case "dishwasher":
      // At counter height it is drawn with the counter running over it.
      var b = a; b.size.y = host.size.y; b.maxSize.y = max(b.maxSize.y, host.size.y); b.finishes["top"] = host.finishes["top"]
      return b
    default: return a
    }
  }
  /// A dishwasher taken out of a run loses the counter over it.
  static func loose(_ a: Asset) -> Asset {
    guard a.type == "dishwasher", a.finishes["top"] != nil, let plain = BuiltInCatalog.asset(type: "dishwasher") else { return a }
    var b = a; b.size.y = plain.size.y; b.finishes["top"] = nil
    return b
  }

  // MARK: Walls that move

  /// Takes fixtures along with the wall they stand against.
  static func follow(_ designs: inout [Design], from old: FloorPlan, to new: FloorPlan) {
    let now = Dictionary(new.segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let moved: [(WallSegment, WallSide, Vec2)] = old.segments.flatMap { s -> [(WallSegment, WallSide, Vec2)] in
      guard let t = now[s.id], abs(Geo.cross(s.direction, t.direction)) < 1e-6 else { return [] }
      return WallSide.allCases.compactMap { side in
        let n = s.normal(side), d = simd_dot(t.a - s.a, n) + (t.thickness - s.thickness) / 2
        return abs(d) > 1e-9 ? (s, side, n * d) : nil
      }
    }
    guard !moved.isEmpty else { return }
    for k in designs.indices {
      for i in designs[k].items where i.asset.isFixture && i.parent == nil {
        let f = Geo.facing(i.rotation), back = i.position - f * (i.asset.size.z / 2)
        guard let m = moved.first(where: { s, side, _ in
          let n = s.normal(side), t = simd_dot(back - s.a, s.direction)
          return simd_dot(n, f) > 0.999 && abs(simd_dot(back - s.a, n) - s.thickness / 2) < 0.03 && t > -0.01 && t < s.length + 0.01
        }) else { continue }
        let ids = Set(designs[k].descendants(of: i.id).map(\.id)).union([i.id])
        for j in designs[k].items.indices where ids.contains(designs[k].items[j].id) { designs[k].items[j].position += m.2 }
      }
    }
  }
}

/// A fixture on the pointer.
struct FixtureCarry {
  var item: PlacedItem
  /// Everything else, as it was when picked up.
  var others: [PlacedItem]
  /// Things standing on it.
  var riders: [PlacedItem]
  var grab: Vec2
  var moving: Bool, edit: String
  var turned = false
  var shown = false
  var result: (item: PlacedItem, others: [PlacedItem], guides: [SnapGuide], distances: [DistanceLabel], bad: Bool)?
  /// The whole design with the fixture where it is now.
  var preview: [PlacedItem] {
    guard shown, let r = result else { return others }
    let turn = r.item.rotation - item.rotation
    return r.others + [r.item] + riders.map { c in
      var c = c
      c.position = r.item.position + Geo.rotate(c.position - item.position, turn); c.rotation = Geo.normalized(angle: c.rotation + turn); c.elevation += r.item.elevation - item.elevation
      return c
    }
  }
}
/// Counter being dragged out along the walls.
struct Stroke {
  var run: Fixtures.Run, walls: [Fixtures.Stretch], from: (index: Int, t: Double)
  /// Walls followed so far, starting with the first, and which way round.
  var route: [Int], forward = true
  var cabinets: [PlacedItem] = []
  /// Inside wall points and length of each straight part.
  var parts: [(a: Vec2, b: Vec2)] = []

  /// Goes round a corner, or back, only while that brings it closer to the pointer. It never jumps to another wall.
  mutating func follow(_ p: Vec2) {
    func distance(_ i: Int) -> Double { Fixtures.nearest([walls[i]], p)?.distance ?? .infinity }
    for _ in walls.indices {
      let i = route[route.count - 1], d = distance(i) - 1e-6
      if route.count > 1, distance(route[route.count - 2]) < d { route.removeLast(); continue }
      let on = route.count == 1 ? [(walls[i].next, true), (walls[i].previous, false)] : [(forward ? walls[i].next : walls[i].previous, forward)]
      let open = on.compactMap { j, f in j.map { (index: $0, forward: f, distance: distance($0)) } }.filter { !route.contains($0.index) && $0.distance < d }
      guard let best = open.min(by: { $0.distance < $1.distance }) else { return }
      forward = best.forward; route.append(best.index)
    }
  }
}

extension PlanEditor {
  var items: [PlacedItem] { session.project.design.items }
  func fixture(_ id: UUID) -> PlacedItem? { session.project.design.item(id).flatMap { $0.asset.isFixture ? $0 : nil } }

  /// Topmost fixture under a point. Upper cabinets hang over counters, so they win.
  func fixture(at p: Vec2) -> PlacedItem? {
    items.filter { $0.asset.isFixture && $0.footprint.contains(p) }.max { ($0.elevation, -$0.asset.size.x) < ($1.elevation, -$1.asset.size.x) }
  }

  /// What the Fixtures tool picks up. Cabinets of the kind being drawn are for drawing over; Select moves those.
  func grabbable(at p: Vec2) -> PlacedItem? {
    let layer: Support = run == .upper ? .wall : .floor
    return items.filter { $0.asset.isFixture && $0.asset.support == layer && $0.asset.type != run.type && $0.footprint.contains(p) }.min { $0.asset.size.x < $1.asset.size.x }
  }

  // MARK: On the pointer

  func startFixture(_ type: String) {
    guard let i = Fixtures.new(type) else { return }
    if tool != .fixtures { tool = .fixtures }
    selection = nil; stroke = nil
    carriedFixture = FixtureCarry(item: i, others: items, riders: [], grab: .zero, moving: false, edit: "Add \(Fixtures.name(type).lowercased())")
    focusCanvas()
  }
  func liftFixture(_ id: UUID, at p: Vec2, copy: Bool = false) {
    guard var i = fixture(id) else { return }
    let riders = copy ? [] : session.project.design.descendants(of: id), gone = Set(riders.map(\.id)).union([id])
    if copy { i.id = UUID(); i.asset.id = UUID(); i.parent = nil }
    i.builtIn = true
    let what = Fixtures.name(i.asset).lowercased()
    carriedFixture = FixtureCarry(item: i, others: copy ? items : items.filter { !gone.contains($0.id) }, riders: riders, grab: copy ? .zero : p - i.position, moving: !copy, edit: copy ? "Duplicate \(what)" : "Move \(what)")
    focusCanvas()
  }
  func moveFixture(_ p: Vec2, _ k: PointerKeys) {
    guard var c = carriedFixture else { return }
    c.shown = true
    let target = p - c.grab, on = snaps(k)
    if on, !c.turned, let f = Fixtures.fit(c.item, at: p, into: c.others, plan: plan, reach: 10 / scale) {
      c.result = (f.item, f.others, [], [], false)
    } else {
      var i = c.result?.item ?? c.item
      i.asset = Fixtures.loose(c.item.asset)
      // From above, the pointer says plainly which room is meant.
      i.position = target
      let r = DragResolver.resolve(DragQuery(item: i, target: target, elevation: i.asset.support == .wall ? i.asset.mountHeight : nil, metresPerPoint: 1 / scale, snapping: on, autoRotate: !c.turned, active: c.result?.guides ?? []),
                                   plan: plan, items: c.others, shape: FurnitureBuilder.shape)
      c.result = (r.item, c.others, r.guides, r.distances, r.issues.contains { $0.severity == .error })
    }
    carriedFixture = c
  }
  func dropFixture() {
    guard let c = carriedFixture, c.shown, let r = c.result else { return }
    carriedFixture = nil
    if c.moving, r.item.position == c.item.position, r.item.rotation == c.item.rotation { return }
    session.editDesign(c.edit) { $0.items = c.preview }
    selection = .fixture(r.item.id)
    if r.bad { workspace.toast = "That overlaps something. Move it, or leave it if you mean to." }
  }
  func turnFixture(_ id: UUID? = nil) {
    if var c = carriedFixture {
      let was = c.result?.item.rotation ?? c.item.rotation
      c.turned = true; c.result = (c.result ?? (c.item, c.others, [], [], false))
      c.result?.item.rotation = Geo.normalized(angle: was - .pi / 2)
      carriedFixture = c
      if let p = pointer, c.shown { moveFixture(p, .init()) }
    } else if let id, fixture(id) != nil {
      editFixture(id, "Turn") { $0.rotation = Geo.normalized(angle: $0.rotation - .pi / 2) }
    }
  }
  /// Changes one fixture, taking along what stands on it.
  func editFixture(_ id: UUID, _ name: String, coalesce: String? = nil, _ body: (inout PlacedItem) -> Void) {
    session.editDesign(name, coalesce: coalesce) { d in
      let on = Set(d.descendants(of: id).map(\.id))
      guard let k = d.items.firstIndex(where: { $0.id == id }) else { return }
      let old = d.items[k]
      body(&d.items[k]); d.items[k].builtIn = true
      let new = d.items[k], turn = new.rotation - old.rotation
      for j in d.items.indices where on.contains(d.items[j].id) {
        d.items[j].position = new.position + Geo.rotate(d.items[j].position - old.position, turn); d.items[j].rotation = Geo.normalized(angle: d.items[j].rotation + turn)
      }
    }
  }
  /// New width or depth. The back stays where it is.
  func resizeFixture(_ id: UUID, width: Double? = nil, depth: Double? = nil) {
    editFixture(id, "Resize") { i in
      if let width { i.asset.size.x = width }
      if let depth { i.position += Geo.facing(i.rotation) * ((depth - i.asset.size.z) / 2); i.asset.size.z = depth }
    }
  }
  func deleteFixture(_ id: UUID) {
    guard let i = fixture(id) else { return }
    session.editDesign("Delete \(Fixtures.name(i.asset).lowercased())") { d in
      let gone = Set(d.descendants(of: id).map(\.id)).union([id]); d.items.removeAll { gone.contains($0.id) }
    }
    selection = nil
  }

  // MARK: Dragging out a counter

  private func place(_ run: Fixtures.Run, _ walls: [Fixtures.Stretch], _ p: Vec2, _ k: PointerKeys) -> (index: Int, t: Double, distance: Double)? {
    let wide = walls.indices.filter { walls[$0].length >= Fixtures.narrowest }
    guard let near = Fixtures.nearest(wide.map { walls[$0] }, p) else { return nil }
    return snapped((wide[near.index], near.t, near.distance), run, walls, k)
  }
  private func snapped(_ n: (index: Int, t: Double, distance: Double), _ run: Fixtures.Run, _ walls: [Fixtures.Stretch], _ k: PointerKeys) -> (index: Int, t: Double, distance: Double) {
    var n = n
    guard snaps(k) else { return n }
    if let s = Fixtures.stops(walls[n.index], run, plan: plan, items: items).min(by: { abs($0 - n.t) < abs($1 - n.t) }), abs(s - n.t) < 12 / scale { n.t = s } else { n.t = min(walls[n.index].length, max(0, (n.t / gridStep).rounded() * gridStep)) }
    return n
  }
  /// Where a run would start, or nil away from walls.
  func strokeStart(_ p: Vec2, _ k: PointerKeys) -> Stroke? {
    guard let r = plan.room(at: p) ?? plan.rooms.first(where: { r in Fixtures.nearest(Fixtures.stretches(plan, r), p).map { $0.distance < 0.15 } ?? false }) else { return nil }
    let walls = Fixtures.stretches(plan, r)
    guard let n = place(run, walls, p, k), n.distance < max(0.9, 20 / scale) else { return nil }
    return Stroke(run: run, walls: walls, from: (n.index, n.t), route: [n.index])
  }
  func moveStroke(_ p: Vec2, _ k: PointerKeys) {
    guard var s = stroke, let depth = s.run.asset?.size.z else { return }
    s.follow(p)
    let i = s.route[s.route.count - 1], t = min(s.walls[i].length, max(0, s.walls[i].along(p)))
    let to = snapped((i, t, 0), s.run, s.walls, k)
    let path = Fixtures.path(s.walls, route: s.route, forward: s.forward, from: s.from.t, to: to.t, depth: depth)
    s.cabinets = Fixtures.fill(s.run, s.walls, path, plan: plan, items: items)
    s.parts = path.map { (s.walls[$0.index].a + s.walls[$0.index].dir * $0.lo, s.walls[$0.index].a + s.walls[$0.index].dir * $0.hi) }
    stroke = s
  }
  func finishStroke() {
    guard let s = stroke else { return }
    stroke = nil
    // A plain click picks the cabinet there.
    if s.parts.isEmpty, let p = pointer, let i = items.first(where: { $0.asset.type == s.run.type && $0.footprint.contains(p) }) { selection = .fixture(i.id); return }
    guard !s.cabinets.isEmpty else {
      if s.parts.contains(where: { simd_distance($0.a, $0.b) > 0.15 }) { workspace.toast = "There is no space for a cabinet there. They need \(text(Fixtures.narrowest)) or more." }
      return
    }
    session.editDesign(s.run == .counter ? "Add counter" : "Add upper cabinets") { $0.items += s.cabinets }
  }
}
