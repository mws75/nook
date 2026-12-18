import DesignCore
import Foundation
import simd

/// Turns a detected draft into real walls, on request only.
public enum DraftMerge {
  public static func line(_ w: PlanDraft.WallDraft, _ u: Underlay) -> (a: Vec2, b: Vec2) { (u.planPoint(pixel: w.a), u.planPoint(pixel: w.b)) }

  /// Draft walls that run along a wall already in the plan.
  public static func alreadyDrawn(_ draft: PlanDraft, _ u: Underlay, in plan: FloorPlan) -> Set<Int> {
    let segs = plan.segments
    return Set(draft.walls.indices.filter { i in
      let (a, b) = line(draft.walls[i], u)
      return [0.15, 0.5, 0.85].allSatisfy { t in
        let p = a + (b - a) * t
        return segs.contains { s in simd_distance(Geo.closest(on: s.a, s.b, to: p).point, p) < 0.15 && abs(Geo.cross(s.direction, simd_normalize(b - a))) < 0.2 }
      }
    })
  }

  /// Adds the chosen draft walls with their doors and windows. Walls already in the plan are never moved.
  public static func add(_ draft: PlanDraft, walls chosen: Set<Int>, openings chosenOpenings: Set<Int>, underlay u: Underlay, height: Double = 2.6, to plan: inout FloorPlan) {
    let existing = Set(plan.corners.map(\.id))
    var ends: [(at: Vec2, reach: Double, id: UUID)] = plan.corners.map { ($0.position, 0.1, $0.id) }
    func corner(_ p: Vec2, _ reach: Double) -> UUID {
      if let c = ends.filter({ simd_distance($0.at, p) < max(reach, $0.reach) }).min(by: { simd_distance($0.at, p) < simd_distance($1.at, p) }) { return c.id }
      let c = Corner(p); plan.corners.append(c); ends.append((p, reach, c.id)); return c.id
    }
    var made: [Int: (a: Vec2, b: Vec2)] = [:]
    for i in chosen.sorted() where draft.walls.indices.contains(i) {
      let w = draft.walls[i], (a, b) = line(w, u), t = min(0.4, max(0.06, w.thickness * u.metresPerPixel)), reach = min(0.2, max(0.06, t * 0.75))
      guard simd_distance(a, b) > max(PlanEdits.shortestWall, reach) else { continue }
      let s = corner(a, reach), e = corner(b, reach)
      guard s != e else { continue }
      plan.walls.append(Wall(start: s, end: e, thickness: (t * 100).rounded() / 100, height: height)); made[i] = (a, b)
    }
    // Pull new loose ends onto the wall they almost touch.
    for k in plan.corners.indices where !existing.contains(plan.corners[k].id) {
      let c = plan.corners[k]
      guard plan.walls.filter({ $0.start == c.id || $0.end == c.id }).count == 1 else { continue }
      let near = plan.walls.filter { $0.start != c.id && $0.end != c.id }.compactMap { plan.segment($0) }.map { ($0, Geo.closest(on: $0.a, $0.b, to: c.position).point) }
        .filter { simd_distance($0.1, c.position) < $0.0.thickness / 2 + 0.08 }.min { simd_distance($0.1, c.position) < simd_distance($1.1, c.position) }
      if let near { plan.corners[k].position = near.1 }
    }
    RoomDetector.update(&plan)
    for i in chosenOpenings.sorted() where draft.openings.indices.contains(i) {
      let o = draft.openings[i]
      guard let l = made[o.wall], simd_distance(l.a, l.b) > 0 else { continue }
      let d = simd_normalize(l.b - l.a), at = l.a + d * (o.offset * u.metresPerPixel)
      guard let hit = PlanSnap.nearestWall(plan, to: at, within: 0.15) else { continue }
      let same = simd_dot(hit.segment.direction, d) >= 0
      PlanEdits.setOpening(&plan, Opening(wall: hit.segment.id, kind: o.kind, offset: hit.offset, width: o.width * u.metresPerPixel,
                                          hingeAtStart: same == o.hingeAtStart, swing: same ? o.swing : o.swing == .a ? .b : .a))
    }
    for l in draft.labels {
      guard let k = l.kind, let r = plan.room(at: u.planPoint(pixel: l.center)), PlanNames.isAutomatic(r.name), r.kind != k else { continue }
      PlanEdits.setKind(&plan, r.id, k)
    }
  }
}
