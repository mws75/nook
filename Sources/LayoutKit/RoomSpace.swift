import DesignCore
import Foundation
import simd

/// Axis-aligned rectangle in the room's own frame.
struct Rect: Sendable {
  var x0, y0, x1, y1: Double
  var w: Double { x1 - x0 }
  var h: Double { y1 - y0 }
  var area: Double { max(0, w) * max(0, h) }
  var center: Vec2 { [(x0 + x1) / 2, (y0 + y1) / 2] }
  init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) { self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1 }
  init(_ p: [Vec2]) {
    x0 = p.map(\.x).min() ?? 0; y0 = p.map(\.y).min() ?? 0; x1 = p.map(\.x).max() ?? 0; y1 = p.map(\.y).max() ?? 0
  }
  @inline(__always) func overlap(_ o: Rect) -> Double { max(0, min(x1, o.x1) - max(x0, o.x0)) * max(0, min(y1, o.y1) - max(y0, o.y0)) }
  @inline(__always) func depth(_ o: Rect) -> Double { max(0, min(min(x1, o.x1) - max(x0, o.x0), min(y1, o.y1) - max(y0, o.y0))) }
  @inline(__always) func gap(_ o: Rect) -> Double {
    let gx = max(0, max(o.x0 - x1, x0 - o.x1)), gy = max(0, max(o.y0 - y1, y0 - o.y1))
    return (gx * gx + gy * gy).squareRoot()
  }
  func grown(_ m: Double) -> Rect { Rect(x0 - m, y0 - m, x1 + m, y1 + m) }
  func contains(_ p: Vec2) -> Bool { p.x >= x0 && p.x <= x1 && p.y >= y0 && p.y <= y1 }
}

/// Quarter turns in the room frame. 0 faces +y, 1 faces +x, 2 faces -y, 3 faces -x, matching `Geo.facing`.
enum Quarter {
  static let front: [Vec2] = [[0, 1], [1, 0], [0, -1], [-1, 0]]
  static let right: [Vec2] = [[1, 0], [0, -1], [-1, 0], [0, 1]]
  @inline(__always) static func turn(_ r: Rect, _ q: Int) -> Rect {
    switch q {
    case 0: r
    case 1: Rect(r.y0, -r.x1, r.y1, -r.x0)
    case 2: Rect(-r.x1, -r.y1, -r.x0, -r.y0)
    default: Rect(-r.y1, r.x0, -r.y0, r.x1)
    }
  }
  static func of(_ v: Vec2) -> Int { abs(v.y) >= abs(v.x) ? (v.y >= 0 ? 0 : 2) : (v.x >= 0 ? 1 : 3) }
}

/// A room turned so its walls run along the axes, with everything the solver must respect.
struct RoomSpace: Sendable {
  /// A straight wall that furniture can back on to. `quarter` is the way such furniture faces.
  struct Edge: Sendable { var quarter: Int, at: Double, lo: Double, hi: Double
    var length: Double { hi - lo } }
  struct Door: Sendable { var clear: Rect, entry: Vec2, quarter: Int, path: Rect, width: Double }
  struct Window: Sendable { var id: UUID, strip: Rect, sill: Double, quarter: Int, center: Vec2 }
  struct Obstacle: Sendable { var rect: Rect, from: Double }

  let room: Room, angle: Double, inner: [Vec2], bounds: Rect, area: Double, height: Double
  var edges: [Edge] = [], doors: [Door] = [], windows: [Window] = [], obstacles: [Obstacle] = []
  /// Parts of `bounds` that are not in the room. Nil when a wall is slanted.
  var cutouts: [Rect]?

  func toPlan(_ p: Vec2) -> Vec2 { Geo.rotate(p, angle) }
  func toRoom(_ p: Vec2) -> Vec2 { Geo.rotate(p, -angle) }

  init?(_ plan: FloorPlan, _ id: UUID) {
    guard let room = plan.room(id) else { return nil }
    let geo = PlanGeometry(plan), raw = plan.polygon(room)
    guard raw.count > 2, abs(Geo.signedArea(raw)) > 0.5 else { return nil }
    self.room = room
    // The direction most wall length agrees on.
    var best = (0.0, -1.0)
    for i in raw.indices {
      let e = raw[(i + 1) % raw.count] - raw[i], a = atan2(-e.y, e.x)
      let score = raw.indices.reduce(0.0) { s, j in
        let f = raw[(j + 1) % raw.count] - raw[j], l = simd_length(f)
        guard l > 1e-9, simd_length(e) > 1e-9 else { return s }
        let c = abs(simd_dot(simd_normalize(e), f / l)); return s + (c < 0.01 || c > 0.9999 ? l : 0)
      }
      if score > best.1 + 1e-6 { best = (a, score) }
    }
    var turn = best.0.truncatingRemainder(dividingBy: .pi / 2)
    if turn > .pi / 4 { turn -= .pi / 2 }; if turn < -.pi / 4 { turn += .pi / 2 }
    if abs(turn) < 1e-9 { turn = 0 }
    angle = turn
    let p = raw.map { Geo.rotate($0, -turn) }, ccw: Double = Geo.signedArea(p) > 0 ? 1 : -1
    // Wall faces instead of centrelines.
    let ids = room.corners.filter { plan.corner($0) != nil }
    var lines: [(p: Vec2, d: Vec2)] = []
    var bounding: Set<UUID> = []
    for i in p.indices {
      let a = p[i], b = p[(i + 1) % p.count], d = simd_normalize(b - a), n = Vec2(-d.y, d.x) * ccw
      let w = plan.walls.first { ($0.start == ids[i] && $0.end == ids[(i + 1) % ids.count]) || ($0.end == ids[i] && $0.start == ids[(i + 1) % ids.count]) }
      if let w { bounding.insert(w.id) }
      lines.append((a + n * ((w?.thickness ?? 0.12) / 2), d))
    }
    var q: [Vec2] = []
    for i in lines.indices {
      let a = lines[(i + lines.count - 1) % lines.count], b = lines[i], x = Geo.cross(a.d, b.d)
      if abs(x) < 1e-3 { q += [a.p + a.d * simd_dot(b.p - a.p, a.d), b.p]; continue }
      q.append(a.p + a.d * (Geo.cross(b.p - a.p, b.d) / x))
    }
    inner = q; bounds = Rect(q); area = abs(Geo.signedArea(q)); height = geo.rooms.first { $0.room.id == id }?.height ?? 2.6

    var straight = true
    for i in q.indices {
      let a = q[i], b = q[(i + 1) % q.count], l = simd_distance(a, b)
      if l < 1e-4 { continue }
      let d = (b - a) / l, n = Vec2(-d.y, d.x) * ccw
      guard max(abs(d.x), abs(d.y)) > 0.99995 else { straight = false; continue }
      let k = Quarter.of(n), along = k % 2 == 0
      let e = Edge(quarter: k, at: along ? a.y : a.x, lo: along ? min(a.x, b.x) : min(a.y, b.y), hi: along ? max(a.x, b.x) : max(a.y, b.y))
      // One edge per visible face, even where a partition joins behind it.
      if let j = edges.firstIndex(where: { $0.quarter == k && abs($0.at - e.at) < 1e-3 && ($0.hi > e.lo - 1e-3 && $0.lo < e.hi + 1e-3) }) { edges[j].lo = min(edges[j].lo, e.lo); edges[j].hi = max(edges[j].hi, e.hi) }
      else { edges.append(e) }
    }
    if straight {
      let xs = Set(q.map { ($0.x * 1e4).rounded() / 1e4 }).sorted(), ys = Set(q.map { ($0.y * 1e4).rounded() / 1e4 }).sorted()
      var cut: [Rect] = []
      for j in 0..<(ys.count - 1) {
        var run: Rect?
        for i in 0..<(xs.count - 1) {
          let r = Rect(xs[i], ys[j], xs[i + 1], ys[j + 1])
          if Geo.contains(q, r.center) { if let c = run { cut.append(c) }; run = nil } else if run != nil { run!.x1 = r.x1 } else { run = r }
        }
        if let c = run { cut.append(c) }
      }
      cutouts = cut
    }
    let segs = Dictionary(plan.segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for o in plan.openings {
      guard let s = segs[o.wall] else { continue }
      for side in WallSide.allCases {
        let n = s.normal(side), mid = s.point(at: o.offset) + n * (s.thickness / 2)
        guard Geo.contains(raw, mid + n * 0.04) else { continue }
        let d = s.direction, h = o.width / 2, k = Quarter.of(toRoom(n))
        func box(_ reach: Double, _ pad: Double = 0) -> Rect { Rect([mid - d * (h + pad), mid + d * (h + pad), mid - d * (h + pad) + n * reach, mid + d * (h + pad) + n * reach].map(toRoom)) }
        if o.kind == .window { windows.append(Window(id: o.id, strip: box(0.35), sill: o.sill, quarter: k, center: toRoom(mid))) }
        else {
          let leaf = o.swing == side ? o.reach : nil
          doors.append(Door(clear: box(leaf.map { $0 + 0.05 } ?? 0.65, leaf == nil ? 0 : 0.02), entry: toRoom(mid + n * 0.4), quarter: k, path: box(12), width: o.width))
        }
      }
    }
    doors.sort { ($0.width, -$0.entry.x, -$0.entry.y) > ($1.width, -$1.entry.x, -$1.entry.y) }
    // Free-standing walls and stubs inside the room.
    for w in geo.walls where !bounding.contains(w.seg.id) {
      let r = Rect(w.foot.corners.map { Geo.rotate($0, -turn) })
      if outside(r).area < r.area - 0.002 { obstacles.append(Obstacle(rect: r, from: 0)) }
    }
  }

  /// Area and depth of the part of `r` beyond the walls.
  func outside(_ r: Rect) -> (area: Double, depth: Double) {
    let b = bounds
    var area = r.area - r.overlap(b), depth = max(0, max(max(b.x0 - r.x0, r.x1 - b.x1), max(b.y0 - r.y0, r.y1 - b.y1)))
    if let cutouts {
      for c in cutouts { let a = r.overlap(c); if a > 0 { area += a; depth = max(depth, r.depth(c)) } }
      return (area, depth)
    }
    // Nearly always the box is wholly in or wholly out, which needs no clipping.
    if !crosses(r) { return contains(r.center) ? (0, 0) : (r.area, max(depth, min(r.w, r.h))) }
    var p = inner
    for (n, c) in [(Vec2(1, 0), r.x1), (Vec2(-1, 0), -r.x0), (Vec2(0, 1), r.y1), (Vec2(0, -1), -r.y0)] { p = clip(p, n, c); if p.isEmpty { break } }
    area = max(0, r.area - abs(Geo.signedArea(p)))
    if area < 1e-7 { return (0, 0) }
    // A corner poking through a slanted wall covers little area, so measure how far out it is.
    for c in [Vec2(r.x0, r.y0), Vec2(r.x1, r.y0), Vec2(r.x1, r.y1), Vec2(r.x0, r.y1)] where !contains(c) { depth = max(depth, distance(c, toPolygon: inner).0) }
    return (area, max(depth, area / max(r.w, r.h)))
  }
  /// True when a wall line passes through the box.
  private func crosses(_ r: Rect) -> Bool {
    inner.withUnsafeBufferPointer { q in
      var a = q[q.count - 1]
      for b in q {
        defer { a = b }
        let d = b - a
        var t0 = 0.0, t1 = 1.0, hit = true
        func slab(_ from: Double, _ step: Double, _ lo: Double, _ hi: Double) {
          if abs(step) < 1e-12 { if from <= lo || from >= hi { hit = false }; return }
          let u = (lo - from) / step, v = (hi - from) / step
          t0 = max(t0, min(u, v)); t1 = min(t1, max(u, v))
        }
        slab(a.x, d.x, r.x0 + 1e-6, r.x1 - 1e-6); slab(a.y, d.y, r.y0 + 1e-6, r.y1 - 1e-6)
        if hit && t0 < t1 { return true }
      }
      return false
    }
  }
  func contains(_ p: Vec2) -> Bool { Geo.contains(inner, p) }
}
