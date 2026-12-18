import DesignCore
import Foundation
import simd

/// Pure edits. Each one leaves a valid plan with its rooms up to date.
public enum PlanEdits {
  public static let shortestWall = 0.1
  public static let thicknessRange = 0.04...0.6, heightRange = 0.5...6.0, ceilingRange = 1.8...6.0
  /// Walls lower than `ceilingRange` are half walls: they divide a room without closing it.
  public static let halfWall = 1.07
  public static func isHalf(_ w: Wall) -> Bool { w.height < ceilingRange.lowerBound }

  // MARK: Walls

  /// Adds connected walls through `points`, joining corners that already exist there. Walls crossed on the way are split.
  public static func addWalls(_ plan: inout FloorPlan, _ points: [Vec2], thickness: Double = 0.12, height: Double = 2.6) {
    var ids: [UUID] = []
    for p in points where p.x.isFinite && p.y.isFinite {
      let id: UUID
      if let c = plan.corners.first(where: { simd_distance($0.position, p) < 0.01 }) { id = c.id } else { let c = Corner(p); plan.corners.append(c); id = c.id }
      if ids.last != id { ids.append(id) }
    }
    for (a, b) in zip(ids, ids.dropFirst()) where !plan.walls.contains(where: { Set([$0.start, $0.end]) == [a, b] }) {
      plan.walls.append(Wall(start: a, end: b, thickness: thickness, height: height))
    }
    RoomDetector.update(&plan)
  }

  public static func moveCorner(_ plan: inout FloorPlan, _ id: UUID, to p: Vec2) { moveCorners(&plan, [id: p]) }

  static func moveCorners(_ plan: inout FloorPlan, _ to: [UUID: Vec2]) {
    let before = plan
    for i in plan.corners.indices { if let p = to[plan.corners[i].id], p.x.isFinite, p.y.isFinite { plan.corners[i].position = p } }
    WallGraph.keepOpeningsInPlace(&plan, before: before)
    RoomDetector.update(&plan)
  }

  /// The whole straight wall a piece belongs to. This is what `moveWall` moves.
  public static func straightRun(_ plan: FloorPlan, _ wall: UUID) -> Set<UUID> { WallGraph.run(plan, wall) }

  /// Slides a straight wall sideways by `distance` towards its side A. Connected walls stretch and keep their direction.
  public static func moveWall(_ plan: inout FloorPlan, _ wall: UUID, by distance: Double) {
    guard distance != 0, let s = plan.wall(wall).flatMap({ plan.segment($0) }) else { return }
    let run = WallGraph.run(plan, wall), n = s.normal(.a)
    var to: [UUID: Vec2] = [:]
    for w in plan.walls where run.contains(w.id) {
      for c in [w.start, w.end] where to[c] == nil {
        guard let p = plan.corner(c) else { continue }
        let lines = plan.walls.filter { !run.contains($0.id) && ($0.start == c || $0.end == c) }.compactMap { plan.segment($0)?.direction }
        var shift = n * distance
        if let u = lines.first, lines.allSatisfy({ abs(Geo.cross($0, u)) < 0.02 }), abs(simd_dot(u, n)) > 0.35 { shift = u * (distance / simd_dot(u, n)) }
        to[c] = p + shift
      }
    }
    moveCorners(&plan, to)
  }

  /// The stretch of a straight wall between the same two rooms. This is what `pushWall` moves.
  public static func part(_ plan: FloorPlan, _ wall: UUID) -> Set<UUID> {
    func sides(_ s: WallSegment) -> Set<UUID?> { Set(WallSide.allCases.map { plan.room(at: (s.a + s.b) / 2 + s.normal($0) * (s.thickness / 2 + 0.02))?.id }) }
    guard let first = plan.wall(wall), let s = plan.segment(first) else { return [wall] }
    let run = WallGraph.run(plan, wall), want = sides(s)
    let alike = plan.walls.filter { w in run.contains(w.id) && plan.segment(w).map { sides($0) == want } ?? false }
    var found: Set<UUID> = [wall], ends: Set<UUID> = [first.start, first.end], grew = true
    while grew {
      grew = false
      for w in alike where !found.contains(w.id) && (ends.contains(w.start) || ends.contains(w.end)) { found.insert(w.id); ends.formUnion([w.start, w.end]); grew = true }
    }
    return found
  }

  /// Pushes part of a straight wall sideways towards its side A and leaves the rest of the line. Short walls close the steps this makes.
  public static func pushWall(_ plan: inout FloorPlan, _ wall: UUID, by distance: Double) {
    guard abs(distance) > 1e-9, let s = plan.wall(wall).flatMap({ plan.segment($0) }) else { return }
    let run = WallGraph.run(plan, wall), part = part(plan, wall)
    guard part != run else { moveWall(&plan, wall, by: distance); return }
    let before = plan, shift = s.normal(.a) * distance, u = simd_normalize(shift), length = abs(distance)
    var to: [UUID: Vec2] = [:]
    for c in Set(plan.walls.filter { part.contains($0.id) }.flatMap { [$0.start, $0.end] }) {
      guard let p = plan.corner(c) else { continue }
      let there = before.walls.filter { !part.contains($0.id) && ($0.start == c || $0.end == c) }
      guard there.contains(where: { run.contains($0.id) }) else { to[c] = p + shift; continue }
      // The rest of the line goes on from here, so this corner stays and the part gets one of its own.
      var corner: UUID?, closed = false
      for w in there {
        let far = w.start == c ? w.end : w.start
        guard let q = plan.corner(far), simd_distance(q, p) > 1e-6, simd_dot(simd_normalize(q - p), u) > 0.9998 else { continue }
        if abs(simd_distance(q, p) - length) < 0.02 { corner = far; closed = true } else if simd_distance(q, p) > length { closed = true }
      }
      let new = corner ?? { let k = Corner(p + shift); plan.corners.append(k); return k.id }()
      for i in plan.walls.indices where part.contains(plan.walls[i].id) {
        if plan.walls[i].start == c { plan.walls[i].start = new }
        if plan.walls[i].end == c { plan.walls[i].end = new }
      }
      if !closed { plan.walls.append(Wall(start: c, end: new, thickness: s.thickness, height: s.height)) }
    }
    for i in plan.corners.indices { if let p = to[plan.corners[i].id] { plan.corners[i].position = p } }
    WallGraph.keepOpeningsInPlace(&plan, before: before)
    RoomDetector.update(&plan, before: before)
  }

  /// Sets the centreline distance between two corners joined by a straight wall. `to` moves and takes the wall across it along, so square rooms stay square.
  public static func setDistance(_ plan: inout FloorPlan, from: UUID, to: UUID, _ length: Double) {
    guard let a = plan.corner(from), let b = plan.corner(to), simd_distance(a, b) > 1e-6, length >= shortestWall, length.isFinite else { return }
    let d = simd_normalize(b - a), delta = length - simd_distance(a, b)
    let across = plan.walls.first { w in
      guard w.start == to || w.end == to, let s = plan.segment(w) else { return false }
      return abs(Geo.cross(s.direction, d)) > 0.35
    }
    if let w = across, let s = plan.segment(w) { moveWall(&plan, w.id, by: delta * simd_dot(d, s.normal(.a))) }
    else { moveCorner(&plan, to, to: b + d * delta) }
  }

  public static func setThickness(_ plan: inout FloorPlan, _ walls: Set<UUID>, _ v: Double) {
    for i in plan.walls.indices where walls.contains(plan.walls[i].id) { plan.walls[i].thickness = clamp(v, thicknessRange) }
    RoomDetector.update(&plan)
  }
  public static func setHeight(_ plan: inout FloorPlan, _ walls: Set<UUID>, _ v: Double) {
    for i in plan.walls.indices where walls.contains(plan.walls[i].id) { plan.walls[i].height = clamp(v, heightRange) }
    RoomDetector.update(&plan)
  }

  /// Adds a corner part way along a wall. Returns it.
  @discardableResult public static func split(_ plan: inout FloorPlan, _ wall: UUID, at offset: Double) -> UUID? {
    guard let s = plan.wall(wall).flatMap({ plan.segment($0) }), s.length >= 2 * shortestWall else { return nil }
    let c = Corner(s.point(at: clamp(offset, shortestWall...(s.length - shortestWall))))
    plan.corners.append(c)
    RoomDetector.update(&plan)
    return c.id
  }

  /// Removes walls, their openings, and corners left standing in the middle of a straight wall.
  public static func deleteWalls(_ plan: inout FloorPlan, _ ids: Set<UUID>) {
    let before = plan, ends = plan.walls.filter { ids.contains($0.id) }.flatMap { [$0.start, $0.end] }
    plan.walls.removeAll { ids.contains($0.id) }
    plan.openings.removeAll { ids.contains($0.wall) }
    for c in ends { join(&plan, c, onlyStraight: true) }
    RoomDetector.update(&plan, before: before)
  }

  /// Removes a corner. Two walls become one straight wall; a loose end removes its wall. False when three or more walls meet there.
  @discardableResult public static func deleteCorner(_ plan: inout FloorPlan, _ id: UUID) -> Bool {
    let before = plan, touching = plan.walls.filter { $0.start == id || $0.end == id }
    if touching.count == 1 { deleteWalls(&plan, [touching[0].id]); return true }
    guard touching.count == 2, join(&plan, id, onlyStraight: false) else { return false }
    RoomDetector.update(&plan, before: before)
    return true
  }

  /// Walls that only this room uses.
  public static func ownWalls(_ plan: FloorPlan, room: UUID) -> Set<UUID> {
    func walls(_ r: Room) -> Set<UUID> { Set(PlanMetrics.edges(plan, r).map(\.wall)) }
    guard let r = plan.room(room) else { return [] }
    return plan.rooms.filter { $0.id != room }.reduce(walls(r)) { $0.subtracting(walls($1)) }
  }

  @discardableResult static func join(_ plan: inout FloorPlan, _ c: UUID, onlyStraight: Bool) -> Bool {
    let t = plan.walls.filter { $0.start == c || $0.end == c }.compactMap { plan.segment($0) }
    guard t.count == 2, var keep = plan.wall(t[0].length >= t[1].length ? t[0].id : t[1].id) else { return false }
    let long = keep.id == t[0].id ? t[0] : t[1], short = keep.id == t[0].id ? t[1] : t[0]
    guard let other = plan.wall(short.id) else { return false }
    if onlyStraight && (abs(Geo.cross(long.direction, short.direction)) > 0.01 || long.thickness != short.thickness || long.height != short.height) { return false }
    let far = other.start == c ? other.end : other.start
    guard far != keep.start, far != keep.end else { return false }
    if plan.walls.contains(where: { $0.id != keep.id && $0.id != other.id && Set([$0.start, $0.end]) == [far, keep.start == c ? keep.end : keep.start] }) { return false }
    if keep.start == c { keep.start = far } else { keep.end = far }
    guard let joined = plan.segment(keep) else { return false }
    let sameWay = simd_dot(short.direction, joined.direction) >= 0
    for i in plan.openings.indices {
      let o = plan.openings[i]
      guard o.wall == long.id || o.wall == short.id else { continue }
      let p = (o.wall == long.id ? long : short).point(at: o.offset)
      if o.wall == short.id && !sameWay { plan.openings[i].hingeAtStart.toggle(); plan.openings[i].swing = o.swing == .a ? .b : .a }
      plan.openings[i].wall = keep.id; plan.openings[i].offset = simd_dot(p - joined.a, joined.direction)
    }
    plan.walls.removeAll { $0.id == other.id }
    if let i = plan.walls.firstIndex(where: { $0.id == keep.id }) { plan.walls[i] = keep }
    plan.corners.removeAll { $0.id == c }
    return true
  }

  /// Joins corners that nearly touch and pulls loose ends onto walls they nearly reach.
  public static func mergeNearby(_ plan: inout FloorPlan, within distance: Double = 0.08) {
    let start = plan
    WallGraph.mergeCorners(&plan, within: distance)
    let before = plan
    for i in plan.corners.indices {
      let c = plan.corners[i]
      guard plan.walls.filter({ $0.start == c.id || $0.end == c.id }).count == 1 else { continue }
      let near = plan.walls.filter { $0.start != c.id && $0.end != c.id }.compactMap { plan.segment($0) }
        .map { Geo.closest(on: $0.a, $0.b, to: c.position).point }.min { simd_distance($0, c.position) < simd_distance($1, c.position) }
      if let p = near, simd_distance(p, c.position) < distance { plan.corners[i].position = p }
    }
    WallGraph.keepOpeningsInPlace(&plan, before: before)
    RoomDetector.update(&plan, before: start)
  }

  /// Scales positions and openings about `center`, for a corrected image scale. Wall thickness and height stay.
  public static func scale(_ plan: inout FloorPlan, by f: Double, about center: Vec2) {
    guard f > 0, f.isFinite else { return }
    for i in plan.corners.indices { plan.corners[i].position = center + (plan.corners[i].position - center) * f }
    for i in plan.openings.indices { plan.openings[i].offset *= f; plan.openings[i].width *= f }
    RoomDetector.update(&plan)
  }

  // MARK: Openings

  /// Where an opening would go, or nil when the wall has no space.
  public static func fit(_ plan: FloorPlan, _ o: Opening) -> Opening? {
    guard let s = plan.wall(o.wall).flatMap({ plan.segment($0) }),
          let p = OpeningFit.place(plan, s, wanted: o.offset, width: o.width, avoiding: plan.openings.filter { $0.wall == o.wall && $0.id != o.id }) else { return nil }
    var r = o
    r.offset = p.offset; r.width = p.width
    r.sill = clamp(o.sill, 0...max(0, s.height - OpeningFit.smallest))
    r.height = clamp(o.height, OpeningFit.smallest...max(OpeningFit.smallest, s.height - r.sill))
    return r
  }
  /// Adds or replaces an opening (matched by id), moved to the nearest place it fits. False when there is no space.
  @discardableResult public static func setOpening(_ plan: inout FloorPlan, _ o: Opening) -> Bool {
    guard let f = fit(plan, o) else { return false }
    if let i = plan.openings.firstIndex(where: { $0.id == o.id }) { plan.openings[i] = f } else { plan.openings.append(f) }
    return true
  }

  // MARK: Rooms

  /// Changes a room's kind. An automatic name follows; a typed name stays.
  public static func setKind(_ plan: inout FloorPlan, _ room: UUID, _ kind: RoomKind) {
    guard let i = plan.rooms.firstIndex(where: { $0.id == room }), plan.rooms[i].kind != kind else { return }
    plan.rooms[i].kind = kind
    if PlanNames.isAutomatic(plan.rooms[i].name) { plan.rooms[i].name = PlanNames.unique(kind, among: plan.rooms.filter { $0.id != room }) }
  }

  /// Copies paint and flooring onto walls and rooms that were split off existing ones.
  public static func carryFinishes(from old: FloorPlan, to new: FloorPlan, in designs: inout [Design]) {
    let known = Set(old.walls.map(\.id)), before = old.segments
    for s in new.segments where !known.contains(s.id) {
      let mid = (s.a + s.b) / 2
      guard let p = before.first(where: { abs(Geo.cross($0.direction, s.direction)) < 0.02 && simd_distance(Geo.closest(on: $0.a, $0.b, to: mid).point, mid) < 0.02 }) else { continue }
      let same = simd_dot(p.direction, s.direction) > 0
      for i in designs.indices {
        for side in WallSide.allCases {
          let f = designs[i].wallFinishes[Design.wallKey(p.id, same ? side : side == .a ? .b : .a)]
          if let f, designs[i].wallFinishes[Design.wallKey(s.id, side)] == nil { designs[i].wallFinishes[Design.wallKey(s.id, side)] = f }
        }
      }
    }
    let rooms = Set(old.rooms.map(\.id))
    for r in new.rooms where !rooms.contains(r.id) {
      guard let p = old.room(at: Geo.centroid(new.polygon(r))) else { continue }
      for i in designs.indices where designs[i].floorFinishes[r.id.uuidString] == nil { designs[i].floorFinishes[r.id.uuidString] = designs[i].floorFinishes[p.id.uuidString] }
    }
  }
  static func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { v.isFinite ? min(r.upperBound, max(r.lowerBound, v)) : r.lowerBound }
}

public extension PlanEdits {
  /// Adds a copy of another plan's walls and openings to the right of this one.
  static func insert(_ plan: inout FloorPlan, _ other: FloorPlan, gap: Double = 1) {
    guard !plan.walls.isEmpty, let b = plan.bounds, let o = other.bounds else {
      let u = plan.underlay; plan = other; plan.underlay = other.underlay ?? u
      RoomDetector.update(&plan); return
    }
    let shift = Vec2(b.max.x + gap - o.min.x, b.min.y - o.min.y)
    var ids: [UUID: UUID] = [:]
    func fresh(_ id: UUID) -> UUID { if let n = ids[id] { return n }; let n = UUID(); ids[id] = n; return n }
    plan.corners += other.corners.map { Corner(id: fresh($0.id), $0.position + shift) }
    plan.walls += other.walls.map { w in var w = w; w.id = fresh(w.id); w.start = fresh(w.start); w.end = fresh(w.end); return w }
    plan.openings += other.openings.map { o in var o = o; o.id = UUID(); o.wall = fresh(o.wall); return o }
    plan.rooms += other.rooms.map { r in
      Room(name: plan.rooms.contains { $0.name == r.name } ? PlanNames.unique(r.kind, among: plan.rooms) : r.name, kind: r.kind, corners: r.corners.map(fresh))
    }
    RoomDetector.update(&plan)
  }
}
