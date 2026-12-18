import DesignCore
import Foundation
import simd

/// Keeps walls a proper planar graph: walls only ever meet at shared corners.
enum WallGraph {
  /// Closer than this is the same place.
  static let tolerance = 0.005

  static func clean(_ plan: inout FloorPlan) {
    let finite = Set(plan.corners.filter { $0.position.x.isFinite && $0.position.y.isFinite }.map(\.id))
    plan.walls.removeAll { !finite.contains($0.start) || !finite.contains($0.end) }
    // Splitting can nudge a wall by up to the tolerance, so repeat until settled.
    for _ in 0..<4 {
      mergeCorners(&plan, within: tolerance)
      let added = addCrossings(&plan)
      let split = splitAtCorners(&plan)
      dropDuplicates(&plan)
      if !added && !split { break }
    }
    let used = Set(plan.walls.flatMap { [$0.start, $0.end] })
    plan.corners.removeAll { !used.contains($0.id) }
    OpeningFit.tidy(&plan)
  }

  /// Joins corners closer than `distance`. The earlier corner stays where it is. Returns whether anything merged.
  @discardableResult static func mergeCorners(_ plan: inout FloorPlan, within distance: Double) -> Bool {
    var kept: [Corner] = [], map: [UUID: UUID] = [:]
    for c in plan.corners {
      if let k = kept.first(where: { simd_distance($0.position, c.position) < distance }) { map[c.id] = k.id } else { kept.append(c) }
    }
    if !map.isEmpty {
      let before = plan
      plan.corners = kept
      for i in plan.walls.indices {
        plan.walls[i].start = map[plan.walls[i].start] ?? plan.walls[i].start
        plan.walls[i].end = map[plan.walls[i].end] ?? plan.walls[i].end
      }
      plan.walls.removeAll { $0.start == $0.end }
      keepOpeningsInPlace(&plan, before: before)
    }
    return !map.isEmpty
  }

  private static func addCrossings(_ plan: inout FloorPlan) -> Bool {
    let s = plan.segments
    var fresh: [Vec2] = []
    for i in s.indices {
      for j in s.indices.dropFirst(i + 1) {
        let p = s[i], q = s[j]
        guard min(p.a.x, p.b.x) <= max(q.a.x, q.b.x), min(q.a.x, q.b.x) <= max(p.a.x, p.b.x),
              min(p.a.y, p.b.y) <= max(q.a.y, q.b.y), min(q.a.y, q.b.y) <= max(p.a.y, p.b.y),
              let x = crossing(p.a, p.b, q.a, q.b) else { continue }
        if ![p.a, p.b, q.a, q.b].contains(where: { simd_distance($0, x) < tolerance }) && !fresh.contains(where: { simd_distance($0, x) < tolerance }) { fresh.append(x) }
      }
    }
    fresh.removeAll { f in plan.corners.contains { simd_distance($0.position, f) < tolerance } }
    plan.corners += fresh.map { Corner($0) }
    return !fresh.isEmpty
  }

  /// Where two segments properly cross, ends included.
  static func crossing(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Vec2? {
    let r = b - a, s = d - c, k = Geo.cross(r, s)
    guard abs(k) > 1e-9 * simd_length(r) * simd_length(s) + 1e-15 else { return nil }
    let t = Geo.cross(c - a, s) / k, u = Geo.cross(c - a, r) / k
    return (0...1).contains(t) && (0...1).contains(u) ? a + r * t : nil
  }

  private static func splitAtCorners(_ plan: inout FloorPlan) -> Bool {
    let at = Dictionary(plan.corners.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
    var result: [Wall] = [], changed = false
    for w in plan.walls {
      guard let a = at[w.start], let b = at[w.end] else { continue }
      let lo = simd_min(a, b) - tolerance, hi = simd_max(a, b) + tolerance
      var cuts: [(t: Double, id: UUID)] = []
      for c in plan.corners where c.id != w.start && c.id != w.end {
        let p = c.position
        guard p.x >= lo.x, p.y >= lo.y, p.x <= hi.x, p.y <= hi.y else { continue }
        let n = Geo.closest(on: a, b, to: p)
        if simd_distance(n.point, p) < tolerance && n.t > 0 && n.t < 1 { cuts.append((n.t, c.id)) }
      }
      if cuts.isEmpty { result.append(w); continue }
      changed = true
      cuts.sort { $0.t < $1.t }
      let length = simd_distance(a, b)
      let stops: [(Double, UUID)] = [(0, w.start)] + cuts.map { ($0.t * length, $0.id) } + [(length, w.end)]
      var pieces: [(wall: Wall, from: Double, to: Double)] = []
      for (i, (p, q)) in zip(stops, stops.dropFirst()).enumerated() {
        var piece = w
        if i > 0 { piece.id = UUID() }
        piece.start = p.1; piece.end = q.1
        pieces.append((piece, p.0, q.0)); result.append(piece)
      }
      for i in plan.openings.indices where plan.openings[i].wall == w.id {
        let o = plan.openings[i].offset
        guard let p = pieces.first(where: { o <= $0.to }) ?? pieces.last else { continue }
        plan.openings[i].wall = p.wall.id; plan.openings[i].offset = o - p.from
      }
    }
    plan.walls = result
    return changed
  }

  private static func dropDuplicates(_ plan: inout FloorPlan) {
    var seen: [Set<UUID>: Wall] = [:], lengths: [UUID: Double] = [:], result: [Wall] = []
    for s in plan.segments { lengths[s.id] = s.length }
    for w in plan.walls {
      guard let k = seen[[w.start, w.end]] else { seen[[w.start, w.end]] = w; result.append(w); continue }
      for i in plan.openings.indices where plan.openings[i].wall == w.id {
        plan.openings[i].wall = k.id
        if k.start != w.start { flip(&plan.openings[i], length: lengths[w.id] ?? 0) }
      }
    }
    if result.count != plan.walls.count { plan.walls = result }
  }

  /// Re-expresses an opening for the same wall drawn the other way round.
  static func flip(_ o: inout Opening, length: Double) {
    o.offset = length - o.offset; o.hingeAtStart.toggle(); o.swing = o.swing == .a ? .b : .a
  }

  /// After corners move, keeps each opening where people expect: same distance from the end that stayed put.
  static func keepOpeningsInPlace(_ plan: inout FloorPlan, before: FloorPlan) {
    let old = Dictionary(before.segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let new = Dictionary(plan.segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for i in plan.openings.indices {
      let o = plan.openings[i]
      guard let p = old[o.wall], let q = new[o.wall], p != q else { continue }
      let da = q.a - p.a, db = q.b - p.b
      if simd_length(da) < 1e-9 || simd_distance(da, db) < 1e-9 { continue }
      if simd_length(db) < 1e-9 { plan.openings[i].offset = q.length - (p.length - o.offset) }
      else { plan.openings[i].offset = simd_dot(p.point(at: o.offset) - q.a, q.direction) }
    }
  }

  /// Walls that continue `wall` in a straight line through shared corners, itself included.
  static func run(_ plan: FloorPlan, _ wall: UUID) -> Set<UUID> {
    let segs = Dictionary(plan.segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var byCorner: [UUID: [Wall]] = [:]
    for w in plan.walls { byCorner[w.start, default: []].append(w); byCorner[w.end, default: []].append(w) }
    guard let first = plan.wall(wall), let d = segs[wall]?.direction else { return [wall] }
    var found: Set<UUID> = [wall], queue = [first]
    while let w = queue.popLast() {
      for c in [w.start, w.end] {
        for n in byCorner[c] ?? [] where !found.contains(n.id) {
          if let e = segs[n.id]?.direction, abs(Geo.cross(d, e)) < 0.02 { found.insert(n.id); queue.append(n) }
        }
      }
    }
    return found
  }
}
