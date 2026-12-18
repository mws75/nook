import DesignCore
import Foundation
import simd

/// Which walls drop out of the way so the room in focus can be seen.
public struct CutawayRule: Sendable {
  public private(set) var lowered: Set<UUID> = []
  public private(set) var focus: UUID?
  public init() {}

  public mutating func update(plan: FloorPlan, segments: [WallSegment], camera: StudioCamera, mode: WallMode, view: ViewMode, raised: UUID? = nil) {
    if view == .walk { lowered = []; return }
    if mode == .up { lowered = []; return }
    if mode == .down || camera.ortho || camera.pitch > 1.31 { lowered = Set(segments.map(\.id)); return }
    let target = camera.target.plan, eye = camera.position.plan
    if let r = plan.room(at: target) { focus = r.id } else if focus.flatMap(plan.room) == nil {
      focus = plan.rooms.min { simd_distance(Geo.centroid(plan.polygon($0)), target) < simd_distance(Geo.centroid(plan.polygon($1)), target) }?.id
    }
    guard let room = focus.flatMap(plan.room) else {
      lowered = Set(segments.filter { s in facing(s, inside: target, eye: eye, was: lowered.contains(s.id)) }.map(\.id))
      return
    }
    let poly = plan.polygon(room), c = Geo.centroid(poly)
    let inner = poly.map { $0 + simd_normalize(c - $0 + Vec2(1e-9, 0)) * 0.15 }
    var next: Set<UUID> = []
    for s in segments {
      let was = lowered.contains(s.id)
      let m = (s.a + s.b) / 2, n = s.normal(.a), probe = s.thickness / 2 + 0.05
      let a = Geo.contains(poly, m + n * probe), b = Geo.contains(poly, m - n * probe)
      if a != b {
        if facing(s, inside: m + (a ? n : -n), eye: eye, was: was) { next.insert(s.id) }
      } else if ([c] + inner).contains(where: { crosses(eye, $0, s.a, s.b) }) { next.insert(s.id) }
    }
    if let raised { next.remove(raised) }
    lowered = next
  }
  /// The outward normal points at the camera. Separate thresholds going down and up stop flicker.
  private func facing(_ s: WallSegment, inside: Vec2, eye: Vec2, was: Bool) -> Bool {
    let m = (s.a + s.b) / 2, n = s.side(of: inside) == .a ? s.normal(.b) : s.normal(.a), v = eye - m
    guard simd_length(v) > 1e-6 else { return was }
    return simd_dot(n, simd_normalize(v)) > (was ? 0.05 : 0.15)
  }
  private func crosses(_ p: Vec2, _ q: Vec2, _ a: Vec2, _ b: Vec2) -> Bool {
    let d1 = Geo.cross(b - a, p - a), d2 = Geo.cross(b - a, q - a), d3 = Geo.cross(q - p, a - p), d4 = Geo.cross(q - p, b - p)
    return d1 * d2 < 0 && d3 * d4 < 0
  }
}

/// Keeps a walker out of the walls. Doors and passages are gaps.
public struct WalkCollider: Sendable {
  var solids: [(a: Vec2, b: Vec2, radius: Double)] = []
  public init(_ plan: FloorPlan, body: Double = 0.2) {
    for s in plan.segments {
      var from = 0.0
      let gaps = plan.openings(on: s.id).filter { $0.kind != .window && $0.sill < 0.3 }.sorted { $0.offset < $1.offset }
      for g in gaps {
        let a = max(0, g.offset - g.width / 2), b = min(s.length, g.offset + g.width / 2)
        if a > from { solids.append((s.point(at: from), s.point(at: a), s.thickness / 2 + body)) }
        from = max(from, b)
      }
      if from < s.length - 1e-6 { solids.append((s.point(at: from), s.point(at: s.length), s.thickness / 2 + body)) }
    }
  }
  /// Moves in short steps so nothing is skipped, sliding along whatever is in the way.
  public func move(_ p: Vec2, by d: Vec2) -> Vec2 {
    let n = max(1, Int((simd_length(d) / 0.04).rounded(.up)))
    var q = p
    for _ in 0..<n { q = settle(q + d / Double(n)) }
    return q
  }
  public func settle(_ p: Vec2) -> Vec2 {
    var q = p
    for _ in 0..<4 {
      var moved = false
      for s in solids {
        let c = Geo.closest(on: s.a, s.b, to: q).point, v = q - c, l = simd_length(v)

        if l < s.radius - 1e-6 {
          let d = s.b - s.a
          q = c + (l > 1e-6 ? v / l : simd_normalize(Vec2(d.y, -d.x))) * s.radius; moved = true
        }
      }
      if !moved { break }
    }
    return q
  }
}

public extension FloorPlan {
  /// Wall faces that look into `room`, with the wall's segment.
  func faces(of room: Room) -> [(wall: WallSegment, side: WallSide)] {
    let poly = polygon(room)
    return segments.compactMap { s in
      // Sample along the wall: at a T-junction only part of it may border this room.
      for t in [0.5, 0.25, 0.75, 0.1, 0.9] {
        let p = s.a + (s.b - s.a) * t, n = s.normal(.a) * (s.thickness / 2 + 0.05)
        let a = Geo.contains(poly, p + n), b = Geo.contains(poly, p - n)
        if a != b { return (s, a ? .a : .b) }
      }
      return nil
    }
  }
}
