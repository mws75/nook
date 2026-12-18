import DesignCore
import Foundation
import simd

/// An inside measurement: what a tape shows between two wall faces.
public struct InsideDimension: Hashable, Sendable {
  public var room: UUID
  /// Corners at the ends of the straight wall, in room order.
  public var from: UUID, to: UUID
  public var walls: [UUID]
  /// Ends on the inner wall face.
  public var a: Vec2, b: Vec2
  public var length: Double { simd_distance(a, b) }
}

public enum PlanMetrics {
  public struct Edge: Sendable { public var wall: UUID, from: UUID, to: UUID, a: Vec2, b: Vec2, thickness: Double }

  /// The walls around a room, in order, with the room on the (-d.y, d.x) side of each.
  public static func edges(_ plan: FloorPlan, _ r: Room) -> [Edge] {
    let at = Dictionary(plan.corners.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
    let walls = Dictionary(plan.walls.map { (Set([$0.start, $0.end]), $0) }, uniquingKeysWith: { a, _ in a })
    return r.corners.indices.compactMap { i in
      let p = r.corners[i], q = r.corners[(i + 1) % r.corners.count]
      guard let w = walls[[p, q]], let a = at[p], let b = at[q] else { return nil }
      return Edge(wall: w.id, from: p, to: q, a: a, b: b, thickness: w.thickness)
    }
  }

  /// The floor between the wall faces.
  public static func innerPolygon(_ plan: FloorPlan, _ r: Room) -> [Vec2] {
    let e = edges(plan, r)
    guard e.count == r.corners.count, e.count > 2 else { return plan.polygon(r) }
    return e.indices.flatMap { i in joint(e[(i + e.count - 1) % e.count], e[i]) }
  }
  /// Inner face points at the corner between two edges: one, or two where a straight wall changes thickness.
  private static func joint(_ p: Edge, _ q: Edge) -> [Vec2] {
    let d = simd_normalize(p.b - p.a), e = simd_normalize(q.b - q.a)
    let x = q.a + Vec2(-d.y, d.x) * p.thickness / 2, y = q.a + Vec2(-e.y, e.x) * q.thickness / 2, k = Geo.cross(d, e)
    if abs(k) < 0.05 { return simd_distance(x, y) < 1e-6 ? [x] : [x, y] }
    return [x + d * (Geo.cross(y - x, e) / k)]
  }

  /// Floor area between the walls, less any rooms standing inside this one.
  public static func area(_ plan: FloorPlan, _ r: Room) -> Double {
    func holds(_ big: Room, _ small: Room) -> Bool {
      let outer = plan.polygon(big)
      return big.id != small.id && Set(big.corners).isDisjoint(with: small.corners) && plan.polygon(small).allSatisfy { Geo.contains(outer, $0) }
    }
    let inside = plan.rooms.filter { holds(r, $0) }
    let top = inside.filter { o in !inside.contains { holds($0, o) } }
    return max(0, abs(Geo.signedArea(innerPolygon(plan, r))) - top.reduce(0) { $0 + abs(Geo.signedArea(plan.polygon($1))) })
  }

  /// One measurement per straight stretch of wall around the room.
  public static func dimensions(_ plan: FloorPlan, _ r: Room) -> [InsideDimension] {
    let e = edges(plan, r)
    guard e.count == r.corners.count, e.count > 2 else { return [] }
    func turns(_ i: Int) -> Bool { let p = e[(i + e.count - 1) % e.count]; return abs(Geo.cross(simd_normalize(p.b - p.a), simd_normalize(e[i].b - e[i].a))) > 0.05 }
    let starts = e.indices.filter(turns)
    return starts.indices.compactMap { k in
      let i = starts[k], n = (starts[(k + 1) % starts.count] - i + e.count - 1) % e.count + 1
      let part = (0..<n).map { e[(i + $0) % e.count] }, next = e[(i + n) % e.count]
      guard let last = part.last, let a = joint(e[(i + e.count - 1) % e.count], e[i]).last, let b = joint(last, next).first else { return nil }
      return InsideDimension(room: r.id, from: part[0].from, to: last.to, walls: part.map(\.wall), a: a, b: b)
    }
  }

  /// Sets a dimension to an exact inside length. `moveEnd` picks which end moves.
  public static func set(_ d: InsideDimension, to length: Double, moveEnd: Bool = true, in plan: inout FloorPlan) {
    guard let a = plan.corner(d.from), let b = plan.corner(d.to) else { return }
    let centre = simd_distance(a, b) + length - d.length
    PlanEdits.setDistance(&plan, from: moveEnd ? d.from : d.to, to: moveEnd ? d.to : d.from, centre)
  }

  /// Outside width and depth of everything, wall thickness included.
  public static func overall(_ plan: FloorPlan) -> Vec2? {
    let p = plan.segments.flatMap { s in s.footprint.corners }
    guard let f = p.first else { return nil }
    let lo = p.reduce(f) { simd_min($0, $1) }, hi = p.reduce(f) { simd_max($0, $1) }
    return hi - lo
  }
}
