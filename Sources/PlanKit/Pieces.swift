import DesignCore
import Foundation
import simd

/// Rooms that can be picked up, turned and put down. A piece is a small plan of its own, in plan coordinates.
public enum PlanPieces {
  public struct Lifted {
    /// The plan without the room.
    public var rest: FloorPlan
    public var piece: FloorPlan
    /// Copied walls (they were shared, so the originals stay behind), each with its original.
    public var copies: [UUID: UUID]
  }

  // MARK: Picking up

  /// Takes a room out with everything standing inside it. Walls shared with other rooms stay for them and the piece gets its own copy; doors and windows go with the room.
  public static func lift(_ plan: FloorPlan, room: UUID) -> Lifted? {
    guard let r = plan.room(room) else { return nil }
    let outline = plan.polygon(r), edges = Set(PlanMetrics.edges(plan, r).map(\.wall))
    guard outline.count > 2, !edges.isEmpty else { return nil }
    let inside = Set(plan.segments.filter { !edges.contains($0.id) && Geo.contains(outline, ($0.a + $0.b) / 2) }.map(\.id))
    // Rooms boxed off inside this one go along with it.
    let moving = Set(plan.rooms.filter { o in o.id == room || (PlanMetrics.edges(plan, o).contains { inside.contains($0.wall) } && Geo.contains(outline, Geo.centroid(plan.polygon(o))) && abs(Geo.signedArea(plan.polygon(o))) < abs(Geo.signedArea(outline))) }.map(\.id))
    let needed = plan.rooms.filter { !moving.contains($0.id) }.reduce(into: Set<UUID>()) { $0.formUnion(PlanMetrics.edges(plan, $1).map(\.wall)) }

    var rest = plan, piece = FloorPlan(), copies: [UUID: UUID] = [:], renamed: [UUID: UUID] = [:]
    rest.walls.removeAll { (edges.contains($0.id) || inside.contains($0.id)) && !needed.contains($0.id) }
    rest.openings.removeAll { edges.contains($0.wall) || inside.contains($0.wall) }
    rest.rooms.removeAll { moving.contains($0.id) }
    let stay = Set(rest.walls.flatMap { [$0.start, $0.end] })
    func corner(_ id: UUID) -> UUID {
      if let n = renamed[id] { return n }
      let n = stay.contains(id) ? UUID() : id
      renamed[id] = n
      if let p = plan.corner(id) { piece.corners.append(Corner(id: n, p)) }
      return n
    }
    for w in plan.walls where edges.contains(w.id) || inside.contains(w.id) {
      var c = w
      c.start = corner(w.start); c.end = corner(w.end)
      if needed.contains(w.id) { c.id = UUID(); copies[c.id] = w.id }
      piece.walls.append(c)
      piece.openings += plan.openings(on: w.id).map { o in var o = o; o.wall = c.id; return o }
    }
    piece.rooms = plan.rooms.filter { moving.contains($0.id) }.map { r in var r = r; r.corners = r.corners.map { renamed[$0] ?? $0 }; return r }
    tidy(&rest); tidy(&piece)
    return Lifted(rest: rest, piece: piece, copies: copies)
  }
  /// Straightens out corners that only existed for a wall that has gone.
  private static func tidy(_ p: inout FloorPlan) {
    let before = p
    for c in p.corners.map(\.id) { PlanEdits.join(&p, c, onlyStraight: true) }
    RoomDetector.update(&p, before: before)
  }

  // MARK: Putting down

  /// The plan with the piece added `shift` away, sharing walls where they line up. Nil when the piece would cut across other rooms.
  /// Standing wholly inside another room is fine: that is how a closet or bathroom is boxed off.
  public static func place(_ piece: FloorPlan, shift: Vec2, in rest: FloorPlan) -> FloorPlan? {
    var out = rest
    out.corners += piece.corners.map { Corner(id: $0.id, $0.position + shift) }
    out.walls += piece.walls; out.openings += piece.openings
    out.rooms += piece.rooms
    let before = out
    RoomDetector.update(&out, before: before)
    func area(_ p: FloorPlan, _ r: Room) -> Double { abs(Geo.signedArea(p.polygon(r))) }
    for r in piece.rooms {
      guard let now = out.room(r.id), abs(area(out, now) - area(piece, r)) < 0.02 + 0.01 * area(piece, r) else { return nil }
      let outline = out.polygon(now)
      // The same place, not just the same size.
      guard simd_distance(Geo.centroid(outline), Geo.centroid(piece.polygon(r)) + shift) < 0.1 else { return nil }
      for o in rest.rooms where area(rest, o) <= area(piece, r) + 0.02 && Geo.contains(outline, Geo.centroid(rest.polygon(o))) { return nil }
    }
    guard rest.rooms.allSatisfy({ out.room($0.id) != nil }) else { return nil }
    return out
  }

  /// Nudges a piece so its walls land on, or line up with, walls already there. Otherwise its top left corner goes to the grid.
  public static func snap(_ piece: FloorPlan, shift: Vec2, in rest: FloorPlan, _ o: PlanSnap.Options) -> (shift: Vec2, guides: [(from: Vec2, to: Vec2)]) {
    guard o.enabled, let b = piece.bounds else { return (shift, []) }
    var out = shift, matches: [(from: Vec2, to: Vec2)?] = [nil, nil]
    for axis in 0...1 {
      var best: (score: Double, d: Double, rest: Vec2, piece: Vec2)?
      for c in piece.corners.map({ $0.position + shift }) {
        for r in rest.corners.map(\.position) {
          let d = r[axis] - c[axis]
          guard abs(d) < o.reach else { continue }
          // Of equally good lines prefer the one that is close by.
          let score = abs(d) + 0.002 * abs(r[1 - axis] - c[1 - axis])
          if best.map({ score < $0.score }) ?? true { best = (score, d, r, c) }
        }
      }
      if let m = best { out[axis] += m.d; matches[axis] = (m.rest, m.piece) }
      else if o.grid > 0 { let v = b.min[axis] + shift[axis]; out[axis] += (v / o.grid).rounded() * o.grid - v }
    }
    return (out, matches.compactMap { $0.map { ($0.from, $0.to + out - shift) } })
  }

  // MARK: Changing a piece

  /// A quarter turn clockwise about `center`. Furniture uses the same turn: `Geo.rotate` by -90 degrees.
  public static func turned(_ p: FloorPlan, about center: Vec2) -> FloorPlan {
    var p = p
    for i in p.corners.indices { let v = p.corners[i].position - center; p.corners[i].position = center + Vec2(-v.y, v.x) }
    return p
  }
  /// Left and right swapped about `center`.
  public static func mirrored(_ p: FloorPlan, about center: Vec2) -> FloorPlan {
    var p = p
    for i in p.corners.indices { p.corners[i].position.x = 2 * center.x - p.corners[i].position.x }
    for i in p.openings.indices { p.openings[i].swing = p.openings[i].swing == .a ? .b : .a }
    for i in p.rooms.indices { p.rooms[i].corners.reverse() }
    return p
  }
  /// The same piece with ids of its own and names not yet used in `rooms`.
  public static func copy(_ p: FloorPlan, among rooms: [Room]) -> FloorPlan {
    var ids: [UUID: UUID] = [:], out = FloorPlan(), taken = rooms
    func fresh(_ id: UUID) -> UUID { if let n = ids[id] { return n }; let n = UUID(); ids[id] = n; return n }
    out.corners = p.corners.map { Corner(id: fresh($0.id), $0.position) }
    out.walls = p.walls.map { w in var w = w; w.id = fresh(w.id); w.start = fresh(w.start); w.end = fresh(w.end); return w }
    out.openings = p.openings.map { o in var o = o; o.id = UUID(); o.wall = fresh(o.wall); return o }
    for r in p.rooms {
      let n = Room(name: PlanNames.unique(r.kind, among: taken), kind: r.kind, corners: r.corners.map(fresh))
      out.rooms.append(n); taken.append(n)
    }
    return out
  }

  // MARK: New rooms

  public enum Shape: String, CaseIterable, Sendable { case rectangle, ell, tee, you }

  /// A room around the origin. `width` and `depth` are between wall faces. Without a kind, size decides.
  public static func room(_ shape: Shape, width: Double, depth: Double, kind: RoomKind?, among rooms: [Room], thickness: Double, height: Double) -> FloorPlan {
    let w = max(0.5, width) + thickness, d = max(0.5, depth) + thickness
    // Corners as fractions of the width and depth.
    let loop: [(Double, Double)]
    switch shape {
    case .rectangle: loop = [(0, 0), (1, 0), (1, 1), (0, 1)]
    case .ell: loop = [(0, 0), (0.55, 0), (0.55, 0.45), (1, 0.45), (1, 1), (0, 1)]
    case .tee: loop = [(0, 0), (1, 0), (1, 0.5), (0.7, 0.5), (0.7, 1), (0.3, 1), (0.3, 0.5), (0, 0.5)]
    case .you: loop = [(0, 0), (0.32, 0), (0.32, 0.5), (0.68, 0.5), (0.68, 0), (1, 0), (1, 1), (0, 1)]
    }
    let corners: [Vec2] = loop.map { Vec2(($0.0 - 0.5) * w, ($0.1 - 0.5) * d) }
    return room(corners, kind: kind, among: rooms, thickness: thickness, height: height)
  }
  /// A room with these corners on the wall centres.
  public static func room(_ loop: [Vec2], kind: RoomKind?, among rooms: [Room], thickness: Double, height: Double) -> FloorPlan {
    var p = FloorPlan()
    guard let f = loop.first else { return p }
    PlanEdits.addWalls(&p, loop + [f], thickness: thickness, height: height)
    if !p.rooms.isEmpty {
      let k = kind ?? PlanNames.guess(p.polygon(p.rooms[0]), among: rooms)
      p.rooms[0].kind = k; p.rooms[0].name = PlanNames.unique(k, among: rooms)
    }
    return p
  }
}

public extension PlanSnap {
  /// Opposite corner of a rectangle being dragged out from `a`. Each side lines up with a nearby corner, or gets a round inside length.
  static func rectangle(from a: Vec2, to p: Vec2, square: Bool = false, in plan: FloorPlan, _ o: Options) -> Result {
    var q = p
    if square {
      let v = p - a, m = max(abs(v.x), abs(v.y))
      q.x = a.x + (v.x < 0 ? -m : m); q.y = a.y + (v.y < 0 ? -m : m)
    }
    guard o.enabled else { return Result(point: q, kind: .free) }
    var r = Result(point: q, kind: .grid), hits: [Vec2] = []
    for axis in 0...1 {
      let want = q[axis], start = a[axis]
      var near: Vec2?
      for c in plan.corners.map(\.position) where abs(c[axis] - want) < o.reach && abs(c[axis] - start) > 0.3 {
        if let n = near, abs(n[axis] - want) <= abs(c[axis] - want) { continue }
        near = c
      }
      if let c = near, !square { r.point[axis] = c[axis]; hits.append(c); continue }
      let v = want - start, l = max(0, abs(v) - o.lengthBias)
      let round = o.grid > 0 ? (l / o.grid).rounded() * o.grid : l, full = round + o.lengthBias
      r.point[axis] = v < 0 ? start - full : start + full
    }
    if !hits.isEmpty { r.kind = .align; r.guides = hits.map { ($0, r.point) } }
    return r
  }
}
