import DesignCore
import Foundation
import PlanKit
import simd

/// Measurements and wall faces of one room, worked out from the plan.
struct RoomFacts {
  struct Edge: Identifiable {
    var id: UUID { wall }
    var wall: UUID, side: WallSide, a: Vec2, b: Vec2, inward: Vec2, thickness: Double, height: Double, name: String
    var length: Double { simd_distance(a, b) }
  }
  var polygon: [Vec2]
  var edges: [Edge]
  /// Floor between the walls, as the floor plan shows it.
  var area: Double

  init?(_ plan: FloorPlan, _ id: UUID) {
    guard let room = plan.room(id) else { return nil }
    let p = plan.polygon(room)
    guard p.count > 2, p.count == room.corners.count else { return nil }
    polygon = p
    let turn = Geo.signedArea(p) >= 0 ? 1.0 : -1.0
    var counts: [String: Int] = [:], found: [Edge] = []
    for i in p.indices {
      let j = (i + 1) % p.count, ids = Set([room.corners[i], room.corners[j]])
      guard let w = plan.walls.first(where: { Set([$0.start, $0.end]) == ids }), let s = plan.segment(w) else { continue }
      let d = simd_normalize(p[j] - p[i]), n = Vec2(-d.y, d.x) * turn
      let side = abs(n.x) > abs(n.y) ? (n.x > 0 ? "Left" : "Right") : (n.y > 0 ? "Top" : "Bottom")
      counts[side, default: 0] += 1
      let k = counts[side] ?? 1
      found.append(Edge(wall: w.id, side: simd_dot(s.normal(.a), n) > 0 ? .a : .b, a: p[i], b: p[j], inward: n,
                        thickness: w.thickness, height: w.height, name: k == 1 ? "\(side) wall" : "\(side) wall \(k)"))
    }
    edges = found
    area = PlanMetrics.area(plan, room)
  }

  var bounds: (min: Vec2, max: Vec2) { polygon.reduce((polygon[0], polygon[0])) { (simd_min($0.0, $1), simd_max($0.1, $1)) } }
  /// Wall-to-wall width and depth at the widest points.
  var interior: Vec2 {
    let b = bounds, t = edges.map(\.thickness).max() ?? 0
    return simd_max(b.max - b.min - Vec2(t, t), .zero)
  }
  var height: Double { edges.map(\.height).max() ?? 2.6 }

  static func items(in room: UUID?, _ design: Design, _ plan: FloorPlan) -> [PlacedItem] {
    guard let room, let r = plan.room(room) else { return design.items }
    let p = plan.polygon(r)
    return design.items.filter { Geo.contains(p, $0.position) }
  }
}

/// Painting walls and floors.
enum RoomPaint {
  static func walls(_ finish: Finish, room: UUID?, wall: UUID? = nil, plan: FloorPlan, in d: inout Design) {
    if let wall, let room, let e = RoomFacts(plan, room)?.edges.first(where: { $0.wall == wall }) {
      d.wallFinishes[Design.wallKey(e.wall, e.side)] = finish
    } else if let room {
      for e in RoomFacts(plan, room)?.edges ?? [] { d.wallFinishes[Design.wallKey(e.wall, e.side)] = finish }
    } else {
      for w in plan.walls { for s in WallSide.allCases { d.wallFinishes[Design.wallKey(w.id, s)] = finish } }
    }
  }
  static func floor(_ finish: Finish, room: UUID?, plan: FloorPlan, in d: inout Design) {
    for r in plan.rooms where room == nil || r.id == room { d.floorFinishes[r.id.uuidString] = finish }
  }
  /// The finish covering most of the walls.
  static func mainWall(room: UUID?, plan: FloorPlan, design: Design) -> Finish {
    var lengths: [Finish: Double] = [:]
    for r in plan.rooms where room == nil || r.id == room {
      for e in RoomFacts(plan, r.id)?.edges ?? [] { lengths[design.wallFinish(e.wall, e.side), default: 0] += e.length }
    }
    return lengths.max { ($0.value, $1.key.color.hex) < ($1.value, $0.key.color.hex) }?.key ?? Design.defaultWall
  }
}
