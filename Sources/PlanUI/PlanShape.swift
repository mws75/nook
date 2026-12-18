import DesignCore
import Foundation
import PlanKit
import simd

/// Geometry worked out once per plan change, so panning and hovering stay quick on large plans.
struct PlanShape {
  struct RoomShape { var room: Room, polygon: [Vec2], inner: [Vec2], area: Double, label: Vec2, dimensions: [InsideDimension] }
  var plan: FloorPlan
  var segments: [WallSegment]
  var byID: [UUID: WallSegment]
  var rooms: [RoomShape]
  /// Filled corner notches where walls meet at an angle.
  var joints: [[Vec2]] = []

  init(_ p: FloorPlan) {
    plan = p; segments = p.segments
    byID = Dictionary(segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    rooms = p.rooms.map { r in
      let inner = PlanMetrics.innerPolygon(p, r)
      return RoomShape(room: r, polygon: p.polygon(r), inner: inner, area: PlanMetrics.area(p, r), label: Self.labelPoint(inner), dimensions: PlanMetrics.dimensions(p, r))
    }
    var spokes: [UUID: [(d: Vec2, half: Double)]] = [:]
    for w in p.walls {
      guard let s = byID[w.id] else { continue }
      spokes[w.start, default: []].append((s.direction, s.thickness / 2)); spokes[w.end, default: []].append((-s.direction, s.thickness / 2))
    }
    for c in p.corners {
      guard let around = spokes[c.id]?.sorted(by: { atan2($0.d.y, $0.d.x) < atan2($1.d.y, $1.d.x) }), around.count > 1 else { continue }
      for i in around.indices {
        let u = around[i], v = around[(i + 1) % around.count], k = Geo.cross(u.d, v.d)
        guard abs(k) > 0.08 else { continue }
        let a = Vec2(-u.d.y, u.d.x) * u.half, b = Vec2(v.d.y, -v.d.x) * v.half, x = a + u.d * (Geo.cross(b - a, v.d) / k)
        if simd_length(x) < 6 * max(u.half, v.half) { joints.append([c.position, c.position + a, c.position + x, c.position + b]) }
      }
    }
  }
  /// Middle of the room, or for bent rooms the roomiest spot found on a coarse grid.
  private static func labelPoint(_ p: [Vec2]) -> Vec2 {
    func clear(_ q: Vec2) -> Double { Geo.contains(p, q) ? p.indices.map { simd_distance(Geo.closest(on: p[$0], p[($0 + 1) % p.count], to: q).point, q) }.min() ?? 0 : -1 }
    let c = Geo.centroid(p)
    guard let f = p.first, p.count > 4 else { return c }
    let lo = p.reduce(f) { simd_min($0, $1) }, hi = p.reduce(f) { simd_max($0, $1) }
    var best = (c, clear(c) * 1.3)
    for i in 1..<10 { for j in 1..<10 { let q = lo + (hi - lo) * Vec2(Double(i), Double(j)) / 10, d = clear(q); if d > best.1 { best = (q, d) } } }
    return best.0
  }
}
