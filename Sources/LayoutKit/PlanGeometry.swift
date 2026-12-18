import DesignCore
import Foundation
import simd

/// Deepest allowed contact. Real measurements are never exact, so touching is not overlapping.
let contactTolerance = 0.005

// MARK: Convex polygons

func convexPenetration(_ a: [Vec2], _ b: [Vec2]) -> Double {
  var best = Double.infinity
  for poly in [a, b] {
    for i in poly.indices {
      let e = poly[(i + 1) % poly.count] - poly[i], l = simd_length(e)
      if l < 1e-9 { continue }
      let n = Vec2(e.y, -e.x) / l
      var a0 = Double.infinity, a1 = -a0, b0 = Double.infinity, b1 = -b0
      for p in a { let v = simd_dot(p, n); a0 = min(a0, v); a1 = max(a1, v) }
      for p in b { let v = simd_dot(p, n); b0 = min(b0, v); b1 = max(b1, v) }
      let d = min(a1, b1) - max(a0, b0)
      if d <= 0 { return 0 }
      best = min(best, d)
    }
  }
  return best.isFinite ? best : 0
}
/// Keeps the part where dot(n, p) <= c.
func clip(_ p: [Vec2], _ n: Vec2, _ c: Double) -> [Vec2] {
  var out: [Vec2] = []
  for i in p.indices {
    let a = p[i], b = p[(i + 1) % p.count], da = simd_dot(n, a) - c, db = simd_dot(n, b) - c
    if da <= 0 { out.append(a) }
    if (da < 0 && db > 0) || (da > 0 && db < 0) { out.append(a + (b - a) * (da / (da - db))) }
  }
  return out
}
extension Footprint {
  func extent(_ n: Vec2) -> Double { let x = axes; return abs(simd_dot(x.right, n)) * half.x + abs(simd_dot(x.front, n)) * half.y }
  var radius: Double { simd_length(half) }
  func distance(to p: Vec2) -> Double {
    let l = simd_abs(Geo.rotate(p - center, -rotation)) - half
    return simd_length(simd_max(l, .zero)) + min(0, max(l.x, l.y))
  }
  func gap(to o: Footprint) -> Double {
    if penetration(o) > 0 { return 0 }
    let a = corners, b = o.corners
    var best = Double.infinity
    for i in 0..<4 {
      for p in b { best = min(best, simd_distance(p, Geo.closest(on: a[i], a[(i + 1) % 4], to: p).point)) }
      for p in a { best = min(best, simd_distance(p, Geo.closest(on: b[i], b[(i + 1) % 4], to: p).point)) }
    }
    return best
  }
}
func distance(_ p: Vec2, toPolygon poly: [Vec2]) -> (Double, Vec2) {
  var best = (Double.infinity, p)
  for i in poly.indices {
    let q = Geo.closest(on: poly[i], poly[(i + 1) % poly.count], to: p).point, d = simd_distance(p, q)
    if d < best.0 { best = (d, q) }
  }
  return best
}

// MARK: The plan, prepared for queries

struct PlanGeometry {
  struct WallBox { var seg: WallSegment, foot: Footprint }
  struct DoorZone { var opening: Opening, poly: [Vec2], swing: Bool, along: Vec2, origin: Vec2 }
  struct RoomShape { var room: Room, poly: [Vec2], height: Double }
  /// A flat wall face, joined across collinear walls.
  struct Face { var origin: Vec2, dir: Vec2, normal: Vec2, length: Double, offset: Double, height: Double, walls: [(id: UUID, at: Double, flipped: Bool, length: Double)] }

  let plan: FloorPlan
  var walls: [WallBox] = []
  var doors: [DoorZone] = []
  var rooms: [RoomShape] = []
  private var ends: [UUID: (UUID, UUID)] = [:]

  init(_ plan: FloorPlan) {
    self.plan = plan
    let segs = plan.segments
    var at: [UUID: [(dir: Vec2, half: Double, wall: UUID)]] = [:]
    for w in plan.walls { ends[w.id] = (w.start, w.end) }
    for s in segs {
      guard let e = ends[s.id] else { continue }
      at[e.0, default: []].append((s.direction, s.thickness / 2, s.id)); at[e.1, default: []].append((-s.direction, s.thickness / 2, s.id))
    }
    // Lengthen each wall box to its outer mitre so corners have no notch.
    func reach(_ corner: UUID, _ out: Vec2, _ id: UUID) -> Double {
      (at[corner] ?? []).filter { $0.wall != id }.map { n in
        let turn = acos(min(1, max(-1, simd_dot(-out, n.dir))))
        return n.half * min(1, tan(min(turn, .pi / 2) / 2))
      }.max() ?? 0
    }
    for s in segs {
      guard let e = ends[s.id] else { continue }
      let d = s.direction, r0 = reach(e.0, d, s.id), r1 = reach(e.1, -d, s.id)
      let a = s.a - d * r0, b = s.b + d * r1
      walls.append(WallBox(seg: s, foot: Footprint(center: (a + b) / 2, half: [simd_distance(a, b) / 2, s.thickness / 2], rotation: s.footprint.rotation)))
    }
    let byID = Dictionary(segs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for o in plan.openings where o.kind != .window {
      guard let s = byID[o.wall] else { continue }
      let d = s.direction, h = o.width / 2
      for side in WallSide.allCases {
        let n = s.normal(side), base = s.point(at: o.offset) + n * (s.thickness / 2)
        if o.kind == .door && o.swing == side {
          let hinge = base + d * (o.hingeAtStart ? -h : h), along = o.hingeAtStart ? d : -d
          let arc = (0...8).map { i -> Vec2 in let t = Double(i) / 8 * .pi / 2; return hinge + (along * cos(t) + n * sin(t)) * o.width }
          doors.append(DoorZone(opening: o, poly: [hinge] + arc, swing: true, along: d, origin: base))
        } else if o.kind == .frenchDoor && o.swing == side {
          doors.append(DoorZone(opening: o, poly: [base - d * h, base + d * h, base + d * h + n * h, base - d * h + n * h], swing: true, along: d, origin: base))
        } else {
          let depth = 0.6
          doors.append(DoorZone(opening: o, poly: [base - d * h, base + d * h, base + d * h + n * depth, base - d * h + n * depth], swing: false, along: d, origin: base))
        }
      }
    }
    for r in plan.rooms {
      let p = plan.polygon(r)
      guard p.count > 2 else { continue }
      let set = Set(r.corners)
      let h = plan.walls.filter { set.contains($0.start) && set.contains($0.end) }.map(\.height).max() ?? plan.walls.map(\.height).max() ?? 2.6
      rooms.append(RoomShape(room: r, poly: p, height: h))
    }
  }

  func room(at p: Vec2) -> RoomShape? { rooms.first { Geo.contains($0.poly, p) } }
  func ceiling(at p: Vec2) -> Double { room(at: p)?.height ?? plan.walls.map(\.height).max() ?? 2.6 }

  /// Joins collinear neighbours, so a partition behind a wall does not split the face people see.
  func face(_ id: UUID, _ side: WallSide) -> Face? {
    guard let s = plan.wall(id).flatMap(plan.segment) else { return nil }
    let d = s.direction, n = s.normal(side)
    var run = [(id: id, a: s.a, b: s.b)], used: Set<UUID> = [id]
    for forward in [true, false] {
      while let last = forward ? run.last : run.first, let w = walls.first(where: { w in
        guard !used.contains(w.seg.id), abs(Geo.cross(w.seg.direction, d)) < 1e-3, abs(w.seg.thickness - s.thickness) < 1e-3 else { return false }
        let tip = forward ? last.b : last.a
        return simd_distance(w.seg.a, tip) < 1e-4 || simd_distance(w.seg.b, tip) < 1e-4
      }) {
        used.insert(w.seg.id)
        let same = simd_dot(w.seg.direction, d) > 0
        let e = (id: w.seg.id, a: same ? w.seg.a : w.seg.b, b: same ? w.seg.b : w.seg.a)
        if forward { run.append(e) } else { run.insert(e, at: 0) }
      }
    }
    let o = run[0].a
    return Face(origin: o, dir: d, normal: n, length: simd_distance(o, run[run.count - 1].b), offset: s.thickness / 2, height: s.height,
                walls: run.compactMap { r in walls.first { $0.seg.id == r.id }.map { (r.id, simd_dot(r.a - o, d), simd_dot($0.seg.direction, d) < 0, $0.seg.length) } })
  }
  /// Openings on a face as (opening, centre along the face).
  func openings(_ f: Face) -> [(opening: Opening, at: Double)] {
    f.walls.flatMap { w in plan.openings(on: w.id).map { ($0, w.at + (w.flipped ? w.length - $0.offset : $0.offset)) } }
  }
  /// Stretches of the face where something `depth` deep can hang between heights y0 and y1.
  func free(_ f: Face, depth: Double, y0: Double, y1: Double, ignoringWindows: Bool = false) -> [ClosedRange<Double>] {
    var blocked: [(Double, Double)] = []
    let ids = Set(f.walls.map(\.id))
    for w in walls where !ids.contains(w.seg.id) {
      var p = w.foot.corners.map { Vec2(simd_dot($0 - f.origin, f.dir), simd_dot($0 - f.origin, f.normal)) }
      p = clip(clip(p, [0, 1], f.offset + max(depth, 0.02)), [0, -1], -(f.offset + 0.003))
      if let lo = p.map(\.x).min(), let hi = p.map(\.x).max() { blocked.append((lo, hi)) }
    }
    for (o, at) in openings(f) where !(ignoringWindows && o.kind == .window) && y0 < o.sill + o.height && y1 > o.sill {
      blocked.append((at - o.width / 2, at + o.width / 2))
    }
    blocked.sort { $0.0 < $1.0 }
    var out: [ClosedRange<Double>] = [], x = 0.0
    for (a, b) in blocked { if a > x + 0.01 { out.append(x...min(a, f.length)) }; x = max(x, b); if x >= f.length { break } }
    if x < f.length - 0.01 { out.append(x...f.length) }
    return out.filter { $0.upperBound > $0.lowerBound }
  }
  /// Wall face nearest to a point, on the side the point is.
  func nearestFace(to p: Vec2, minHeight: Double = 0) -> (id: UUID, side: WallSide)? {
    let poly = room(at: p)?.poly
    return walls.filter { $0.seg.height >= minHeight }.compactMap { w -> (Double, UUID, WallSide)? in
      let side = w.seg.side(of: p), c = Geo.closest(on: w.seg.a, w.seg.b, to: p)
      if let poly, !Geo.contains(poly, c.point + w.seg.normal(side) * (w.seg.thickness / 2 + 0.03)), c.t > 0.02, c.t < 0.98 { return nil }
      return (simd_distance(c.point, p) - w.seg.thickness / 2, w.seg.id, side)
    }.min { $0.0 < $1.0 }.map { ($0.1, $0.2) }
  }
}
