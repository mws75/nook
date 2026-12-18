import DesignCore
import Foundation
import simd

/// Pointer snapping for drawing and moving corners.
public enum PlanSnap {
  public enum Kind: Sendable { case corner, wall, angle, align, grid, free }
  public struct Result: Sendable {
    public var point: Vec2
    public var kind: Kind
    /// Lines to draw so the user sees why the point jumped.
    public var guides: [(from: Vec2, to: Vec2)] = []
    public init(point: Vec2, kind: Kind, guides: [(from: Vec2, to: Vec2)] = []) { self.point = point; self.kind = kind; self.guides = guides }
  }
  public struct Options: Sendable {
    /// Reach in metres; pass a fixed number of screen points times metres per point.
    public var reach: Double
    public var grid: Double
    /// Subtracted before rounding a length to the grid, so the inside length shown is a round number.
    public var lengthBias: Double
    public var enabled: Bool
    public init(reach: Double, grid: Double, lengthBias: Double = 0, enabled: Bool = true) {
      self.reach = reach; self.grid = grid; self.lengthBias = lengthBias; self.enabled = enabled
    }
  }

  /// Priority: corner, then direction from `from` in 15 degree steps, wall line, alignment with other corners, grid.
  public static func snap(_ p: Vec2, from: Vec2? = nil, extra: [Vec2] = [], ignoring: Set<UUID> = [], in plan: FloorPlan, _ o: Options) -> Result {
    guard o.enabled else { return Result(point: p, kind: .free) }
    let corners = plan.corners.filter { !ignoring.contains($0.id) }.map(\.position) + extra
    if let c = corners.filter({ $0 != from }).min(by: { simd_distance($0, p) < simd_distance($1, p) }), simd_distance(c, p) < o.reach { return Result(point: c, kind: .corner) }
    let walls = plan.walls.filter { !ignoring.contains($0.start) && !ignoring.contains($0.end) }.compactMap { plan.segment($0) }
    if let from, let r = along(p, from, corners, walls, o) { return r }
    if let w = walls.map({ ($0, Geo.closest(on: $0.a, $0.b, to: p).point) }).min(by: { simd_distance($0.1, p) < simd_distance($1.1, p) }), simd_distance(w.1, p) < o.reach {
      // Slide along the wall to line up with another corner when one is close.
      let d = w.0.direction
      for c in corners {
        for axis in [Vec2(1, 0), Vec2(0, 1)] where abs(simd_dot(d, axis)) > 0.5 {
          let q = w.1 + d * (simd_dot(c - w.1, axis) / simd_dot(d, axis))
          if simd_distance(q, w.1) < o.reach * 0.7, simd_distance(Geo.closest(on: w.0.a, w.0.b, to: q).point, q) < 1e-6 { return Result(point: q, kind: .wall, guides: [(c, q)]) }
        }
      }
      return Result(point: w.1, kind: .wall)
    }
    var r = Result(point: p, kind: .free)
    let cx = corners.min { abs($0.x - p.x) < abs($1.x - p.x) }, cy = corners.min { abs($0.y - p.y) < abs($1.y - p.y) }
    var x: Double?, y: Double?
    if let c = cx, abs(c.x - p.x) < o.reach * 0.7 { x = c.x }
    if let c = cy, abs(c.y - p.y) < o.reach * 0.7 { y = c.y }
    r.point = [x ?? round(p.x, o.grid), y ?? round(p.y, o.grid)]
    r.kind = x != nil || y != nil ? .align : .grid
    if x != nil, let c = cx { r.guides.append((c, r.point)) }
    if y != nil, let c = cy { r.guides.append((c, r.point)) }
    return r
  }

  private static func along(_ p: Vec2, _ from: Vec2, _ corners: [Vec2], _ walls: [WallSegment], _ o: Options) -> Result? {
    let v = p - from, l = simd_length(v)
    guard l > 1e-6 else { return nil }
    let step = Double.pi / 12, angle = atan2(v.y, v.x), snapped = (angle / step).rounded() * step
    // Right angles pull harder than the steps between.
    let square = abs(sin(2 * snapped)) < 1e-6, off = abs(sin(angle - snapped)) * l
    guard abs(angle - snapped) < (square ? 0.105 : 0.045) || off < o.reach * 0.5 else { return nil }
    var u = Vec2(cos(snapped), sin(snapped))
    if abs(u.x) < 1e-12 { u.x = 0 }; if abs(u.y) < 1e-12 { u.y = 0 }
    let t = simd_dot(v, u)
    guard t > 1e-6 else { return nil }
    var best: (t: Double, kind: Kind, guide: Vec2?)?
    func offer(_ c: Double, _ k: Kind, _ g: Vec2?, reach: Double) {
      if c > 0.01, abs(c - t) < reach, best.map({ abs(c - t) < abs($0.t - t) }) ?? true { best = (c, k, g) }
    }
    for w in walls {
      let k = Geo.cross(u, w.b - w.a)
      guard abs(k) > 0.05 * w.length else { continue }
      let s = Geo.cross(w.a - from, u) / k
      if (-1e-6...1 + 1e-6).contains(s) { offer(Geo.cross(w.a - from, w.b - w.a) / k, .wall, nil, reach: o.reach) }
    }
    if best == nil {
      for c in corners where c != from {
        if abs(u.x) > 0.5 { offer((c.x - from.x) / u.x, .align, c, reach: o.reach * 0.7) }
        if abs(u.y) > 0.5 { offer((c.y - from.y) / u.y, .align, c, reach: o.reach * 0.7) }
      }
    }
    let end = best?.t ?? max(o.grid, round(t - o.lengthBias, o.grid) + o.lengthBias)
    var r = Result(point: from + u * end, kind: best?.kind ?? .angle)
    if let g = best?.guide { r.guides = [(g, r.point)] }
    return r
  }
  private static func round(_ v: Double, _ step: Double) -> Double { step > 0 ? (v / step).rounded() * step : v }

  /// The wall under a point, with the distance from its start.
  public static func nearestWall(_ plan: FloorPlan, to p: Vec2, within reach: Double) -> (segment: WallSegment, offset: Double, distance: Double)? {
    plan.segments.map { s in let c = Geo.closest(on: s.a, s.b, to: p); return (s, c.t * s.length, simd_distance(c.point, p)) }
      .filter { $0.2 <= reach + $0.0.thickness / 2 }.min { $0.2 < $1.2 }.map { (segment: $0.0, offset: $0.1, distance: $0.2) }
  }
}
