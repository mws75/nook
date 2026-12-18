import DesignCore
import Foundation
import simd

/// Rebuilds `plan.rooms` from the wall graph, keeping id, name and kind of rooms that still exist.
public enum RoomDetector {
  /// Closed loops smaller than this are gaps between walls, not rooms.
  static let smallest = 0.15

  /// Also tidies the walls: crossings become shared corners, duplicates go, and openings are kept inside their wall.
  public static func update(_ plan: inout FloorPlan) { update(&plan, before: plan) }

  /// `before` supplies the old room shapes when an edit has already removed corners.
  static func update(_ plan: inout FloorPlan, before: FloorPlan) {
    let old = before.rooms.map { r in (room: r, polygon: before.polygon(r)) }
    WallGraph.clean(&plan)
    let at = Dictionary(plan.corners.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
    let faces = faces(plan, at).map { ids in Face(ids, ids.compactMap { at[$0] }) }.filter { $0.area > smallest }.sorted {
      $0.area != $1.area ? $0.area > $1.area : ($0.center.x, $0.center.y) < ($1.center.x, $1.center.y)
    }
    var owner: [Int: Room] = [:], used: Set<UUID> = []
    var pairs: [(score: Double, old: Int, face: Int)] = []
    for (i, o) in old.enumerated() {
      let mine = Set(o.room.corners), area = abs(Geo.signedArea(o.polygon)), center = Geo.centroid(o.polygon)
      for (j, f) in faces.enumerated() {
        let shared = Double(mine.intersection(f.set).count), overlap = shared / Double(max(1, mine.union(f.set).count))
        let near = area > 0 && (Geo.contains(f.polygon, center) || Geo.contains(o.polygon, f.center))
        guard overlap >= 0.5 || near else { continue }
        // Bigger wins ties, so dividing or joining rooms keeps the main one's name.
        pairs.append((overlap + (near ? 0.5 : 0) + 0.01 * min(area, f.area) / max(area, f.area, 1e-9) + 1e-5 * (area + f.area), i, j))
      }
    }
    pairs.sort { $0.score != $1.score ? $0.score > $1.score : ($0.old, $0.face) < ($1.old, $1.face) }
    for p in pairs where owner[p.face] == nil && !used.contains(old[p.old].room.id) {
      owner[p.face] = old[p.old].room; used.insert(old[p.old].room.id)
    }
    let order = Dictionary(old.enumerated().map { ($1.room.id, $0) }, uniquingKeysWith: { a, _ in a })
    var rooms: [(room: Room, area: Double, center: Vec2)] = []
    for (j, f) in faces.enumerated() {
      guard var r = owner[j] else { continue }
      r.corners = f.starting(at: r.corners); rooms.append((r, f.area, f.center))
    }
    rooms.sort { order[$0.room.id, default: 0] < order[$1.room.id, default: 0] }
    for (j, f) in faces.enumerated() where owner[j] == nil {
      let kind = PlanNames.guess(f.polygon, among: rooms.map(\.room))
      rooms.append((Room(name: PlanNames.unique(kind, among: rooms.map(\.room)), kind: kind, corners: f.ids), f.area, f.center))
    }
    // `room(at:)` returns the first hit, so a room standing inside another must come first.
    let polygons = rooms.map { r in r.room.corners.compactMap { at[$0] } }
    let nested = rooms.indices.contains { i in rooms.indices.contains { j in
      i != j && rooms[i].area < rooms[j].area && polygons[i].allSatisfy { Geo.contains(polygons[j], $0) } } }
    if nested { rooms.sort { $0.area < $1.area } }
    plan.rooms = rooms.map(\.room)
  }

  private struct Face {
    var ids: [UUID], polygon: [Vec2], area: Double, center: Vec2, set: Set<UUID>
    init(_ ids: [UUID], _ p: [Vec2]) { self.ids = ids; polygon = p; area = Geo.signedArea(p); center = Geo.centroid(p); set = Set(ids) }
    /// Same loop, begun at the old room's first surviving corner so unchanged rooms compare equal.
    func starting(at old: [UUID]) -> [UUID] {
      guard let i = old.lazy.compactMap({ ids.firstIndex(of: $0) }).first else { return ids }
      return Array(ids[i...] + ids[..<i])
    }
  }

  /// Interior loops, all with positive signed area.
  private static func faces(_ plan: FloorPlan, _ at: [UUID: Vec2]) -> [[UUID]] {
    var walls = plan.walls
    while true {
      var around: [UUID: [(angle: Double, to: UUID)]] = [:]
      for w in walls {
        guard let a = at[w.start], let b = at[w.end] else { continue }
        around[w.start, default: []].append((atan2(b.y - a.y, b.x - a.x), w.end))
        around[w.end, default: []].append((atan2(a.y - b.y, a.x - b.x), w.start))
      }
      for k in around.keys { around[k]?.sort { $0.angle < $1.angle } }
      var side: [Edge: Int] = [:], loops: [[UUID]] = []
      for w in walls {
        for e in [Edge(from: w.start, to: w.end), Edge(from: w.end, to: w.start)] where side[e] == nil {
          var loop: [UUID] = [], cur = e
          while side[cur] == nil {
            side[cur] = loops.count; loop.append(cur.from)
            guard let spokes = around[cur.to], let i = spokes.firstIndex(where: { $0.to == cur.from }) else { break }
            cur = Edge(from: cur.to, to: spokes[(i + spokes.count - 1) % spokes.count].to)
          }
          loops.append(loop)
        }
      }
      // A wall with the same face on both sides encloses nothing: dangling walls and links to islands.
      let kept = walls.filter { side[Edge(from: $0.start, to: $0.end)] != side[Edge(from: $0.end, to: $0.start)] }
      if kept.count == walls.count { return loops.filter { Geo.signedArea($0.compactMap { at[$0] }) > 0 } }
      walls = kept
    }
  }
  private struct Edge: Hashable { var from: UUID, to: UUID }
}

/// Friendly names for room kinds and automatic names for new rooms.
public enum PlanNames {
  public static func title(_ k: RoomKind) -> String {
    switch k {
    case .living: "Living room"; case .bedroom: "Bedroom"; case .dining: "Dining room"; case .kitchen: "Kitchen"; case .bathroom: "Bathroom"
    case .office: "Office"; case .hallway: "Hallway"; case .closet: "Closet"; case .other: "Room"
    }
  }
  public static func unique(_ kind: RoomKind, among rooms: [Room]) -> String {
    let names = Set(rooms.map(\.name)), base = title(kind)
    if kind != .other && !names.contains(base) { return base }
    var n = kind == .other ? 1 : 2
    while names.contains("\(base) \(n)") { n += 1 }
    return "\(base) \(n)"
  }
  /// True for names this app made up, which may change when the kind changes.
  public static func isAutomatic(_ name: String) -> Bool {
    RoomKind.allCases.contains { k in name == title(k) || (name.hasPrefix(title(k) + " ") && Int(name.dropFirst(title(k).count + 1)) != nil) }
  }
  /// A first guess from size and shape only. The user can change it.
  static func guess(_ polygon: [Vec2], among rooms: [Room]) -> RoomKind {
    let area = abs(Geo.signedArea(polygon))
    let perimeter = polygon.indices.reduce(0) { $0 + simd_distance(polygon[$1], polygon[($1 + 1) % polygon.count]) }
    let h = perimeter / 4, root = sqrt(max(0, h * h - area)), narrow = h - root, long = h + root
    if narrow < 1.5 && long > 2.2 * narrow && area > 1.8 { return .hallway }
    if area < 2.5 { return .closet }
    if area >= 11 && !rooms.contains(where: { $0.kind == .living }) { return .living }
    if area >= 8 { return .bedroom }
    return .other
  }
}
