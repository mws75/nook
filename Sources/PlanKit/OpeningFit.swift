import DesignCore
import Foundation
import simd

/// Keeps doors and windows inside their wall and apart from each other.
enum OpeningFit {
  static let smallest = 0.3

  /// How far the walls meeting this end reach into it.
  static func inset(_ plan: FloorPlan, _ s: WallSegment, atStart: Bool) -> Double {
    guard let w = plan.wall(s.id) else { return 0 }
    let c = atStart ? w.start : w.end
    var r = 0.0
    for n in plan.walls where n.id != w.id && (n.start == c || n.end == c) {
      if let e = plan.segment(n), abs(Geo.cross(e.direction, s.direction)) > 0.1 { r = max(r, n.thickness / 2) }
    }
    return r
  }

  /// Nearest offset to `wanted` that fits, narrowing only when no gap is wide enough. Nil when the wall is full or too short.
  static func place(_ plan: FloorPlan, _ s: WallSegment, wanted: Double, width: Double, avoiding others: [Opening]) -> (offset: Double, width: Double)? {
    let lo = inset(plan, s, atStart: true), hi = s.length - inset(plan, s, atStart: false)
    var gaps: [(Double, Double)] = [], from = lo
    for o in others.sorted(by: { $0.offset < $1.offset }) {
      gaps.append((from, o.offset - o.width / 2)); from = max(from, o.offset + o.width / 2)
    }
    gaps.append((from, hi))
    let width = max(smallest, width), slack = 1e-9
    let fits = gaps.filter { $0.1 - $0.0 >= width - slack }.map { g in min(max(wanted, g.0 + width / 2), max(g.0 + width / 2, g.1 - width / 2)) }
    if let best = fits.min(by: { abs($0 - wanted) < abs($1 - wanted) }) { return (best, width) }
    guard let g = gaps.max(by: { $0.1 - $0.0 < $1.1 - $1.0 }), g.1 - g.0 >= smallest else { return nil }
    return ((g.0 + g.1) / 2, g.1 - g.0)
  }

  static func tidy(_ plan: inout FloorPlan) {
    let segs = Dictionary(plan.segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var placed: [UUID: [Opening]] = [:], gone: Set<UUID> = []
    for i in plan.openings.indices {
      var o = plan.openings[i]
      guard let s = segs[o.wall], o.offset.isFinite, let spot = place(plan, s, wanted: o.offset, width: o.width, avoiding: placed[o.wall] ?? []) else { gone.insert(o.id); continue }
      (o.offset, o.width) = (spot.offset, spot.width)
      o.sill = min(max(0, o.sill), max(0, s.height - smallest))
      o.height = min(max(smallest, o.height), s.height - o.sill)
      placed[o.wall, default: []].append(o)
      if o != plan.openings[i] { plan.openings[i] = o }
    }
    if !gone.isEmpty { plan.openings.removeAll { gone.contains($0.id) } }
  }
}
