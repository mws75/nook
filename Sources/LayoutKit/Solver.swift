import DesignCore
import Foundation
import simd

public enum LayoutSolver {
  /// Deterministic for a given request. Runs in parallel; call off the main actor. Honours task cancellation.
  ///
  /// Returns an empty list when cancelled or when the room does not exist. Otherwise at least one variant; items that
  /// cannot be placed well are in `unplaced`. New item ids are random; positions repeat for the same seed.
  public static func solve(_ r: LayoutRequest, shape: @escaping ShapeProvider) async -> [LayoutVariant] {
    guard let space = RoomSpace(r.plan, r.room) else { return [] }
    let job = LayoutJob(r: r, space: space, shape: shape)
    return await job.run()
  }
}

struct LayoutJob: Sendable {
  let r: LayoutRequest, space: RoomSpace, shape: ShapeProvider

  func run() async -> [LayoutVariant] {
    let floor = r.assets.indices.filter { r.assets[$0].support == .floor }
    var active: [Int] = [], left: [Int: String] = [:]
    for i in floor { if let why = hopeless(i) { left[i] = why } else { active.append(i) } }
    // Far too much furniture: drop the least important before trying.
    let taken = r.fixed.filter { $0.asset.support == .floor }.reduce(0.0) { $0 + $1.asset.size.x * $1.asset.size.z }
    func load(_ a: [Int]) -> Double { (taken + a.reduce(0.0) { $0 + r.assets[$1].size.x * r.assets[$1].size.z * (r.assets[$1].role.isMovableSeat ? 0.6 : 1) }) / space.area }
    while load(active) > 0.62, let i = active.last { active.removeLast(); left[i] = Self.full; orphans(&active, &left) }

    // Find a set that fits, with quick runs.
    var tries = 0
    while !active.isEmpty && !Task.isCancelled {
      let q = problem(active), found = await chains(q, count: 16, steps: 1500 + 350 * active.count, seed: r.seed &+ UInt64(tries) &* 7919)
      guard let best = found.first else { return [] }
      if best.hard <= 0.003 { break }
      let bad = trouble(q, best)
      guard let (i, t) = bad.filter({ $0.0 >= 0 && q.pieces[$0.0].asset >= 0 }).max(by: { q.pieces[$0.0].asset < q.pieces[$1.0].asset }) ?? active.last.map({ a in (q.pieces.firstIndex { $0.asset == a } ?? 0, Trouble.reach) }) else { break }
      let drop = q.pieces[i].asset
      active.removeAll { $0 == drop }; left[drop] = Self.reason(t, r.assets[drop]); orphans(&active, &left)
      tries += 1
    }
    // One thing too many may have been removed on the way; give the most important ones another go.
    for i in left.keys.sorted().prefix(3) where tries > 1 && hopeless(i) == nil && !Task.isCancelled {
      let more = (active + [i]).sorted()
      guard load(more) <= 0.62, !needsParent(i, more) else { continue }
      let q = problem(more), found = await chains(q, count: 16, steps: 2500 + 350 * more.count, seed: r.seed &+ 31 &* UInt64(i + 1))
      if let b = found.first, b.hard <= 0.003 { active = more; left[i] = nil }
    }
    if Task.isCancelled { return [] }
    let q = problem(active)
    let all = active.isEmpty ? [Solution(poses: q.pieces.compactMap(\.fixed), cost: 0, hard: 0, chain: 0)] : await chains(q, count: 48, steps: 4000 + 900 * active.count, seed: r.seed)
    if Task.isCancelled { return [] }
    let picked = choose(q, all)
    return picked.map { finish(q, $0, left) }
  }

  // MARK: Setting up

  private func problem(_ active: [Int]) -> Problem {
    var s = space, pieces = active.map { Piece(r.assets[$0], index: $0, shape: shape(r.assets[$0])) }
    for f in r.fixed where f.asset.support != .rug && f.parent == nil {
      let local = s.toRoom(f.position), turn = Geo.normalized(angle: f.rotation - s.angle), k = Int((turn / (.pi / 2)).rounded())
      if f.asset.support == .floor { pieces.append(Piece(f.asset, index: -1, shape: shape(f.asset), fixed: Pose(local.x, local.y, k & 3, abs(turn - Double(k) * .pi / 2) < 1e-4 ? 0 : turn - Double(k) * .pi / 2))) }
      else if f.asset.role != .curtains { s.obstacles.append(.init(rect: Rect(f.footprint.corners.map(s.toRoom)), from: f.elevation)) }
    }
    return Problem(space: s, pieces: pieces, structures: Grouping.structures(pieces, s), prefs: r.preferences)
  }
  private func chains(_ q: Problem, count: Int, steps: Int, seed: UInt64) async -> [Solution] {
    // Two runs in five are free; the others each start from a wall.
    let walls = Set(space.edges.map(\.quarter)).sorted()
    @Sendable func side(_ k: Int) -> Int? { let i = k % (walls.count + 2); return i < walls.count ? walls[i] : nil }
    let all = await withTaskGroup(of: Solution.self) { g in
      for k in 0..<count {
        g.addTask(priority: .userInitiated) { Chain(q, structure: q.structures[k % q.structures.count], seed: seed &+ UInt64(k) &* 0x9E37, homeSide: side(k / q.structures.count)).run(steps: steps, index: k) }
      }
      return await g.reduce(into: [Solution]()) { $0.append($1) }
    }
    // The runs use a coarse grid, so walk each result once more on a fine one.
    var fine = ReachGrid(q.space, radius: 0.29, cell: 0.05, slack: 0)
    return all.map { s in
      guard s.hard <= 0.003, !walkable(q, s.poses, &fine) else { return s }
      var t = s; t.hard = 1; return t
    }.sorted { ($0.hard > 0.003 ? 1 : 0, $0.cost, $0.chain) < ($1.hard > 0.003 ? 1 : 0, $1.cost, $1.chain) }
  }
  private func walkable(_ q: Problem, _ poses: [Pose], _ g: inout ReachGrid) -> Bool {
    func boxes(_ i: Int) -> [Rect] {
      let o = poses[i], a = Double(o.r) * .pi / 2 + o.extra
      return q.pieces[i].parts.map { Rect(Footprint(center: o.p + Geo.rotate($0.center, a), half: [$0.w / 2, $0.h / 2], rotation: a).corners) }
    }
    g.clear()
    for i in q.pieces.indices where !q.pieces[i].role.isMovableSeat { for b in boxes(i) { g.block(b) } }
    g.flood()
    for d in q.space.doors.dropFirst() where !g.reaches(Rect(d.entry.x, d.entry.y, d.entry.x, d.entry.y), within: 0.25) { return false }
    let small: Set<Role> = [.floorLamp, .plant, .sideTable, .nightstand, .coatRack, .ottoman, .speaker, .divider]
    return q.pieces.indices.allSatisfy { i in
      let p = q.pieces[i]
      return p.fixed != nil || p.role.isMovableSeat || boxes(i).contains { g.reaches($0, within: small.contains(p.role) ? 0.6 : 0.45) }
    }
  }
  private func trouble(_ q: Problem, _ s: Solution) -> [(Int, Trouble)] { Chain(q, structure: q.structures[0], seed: 0).diagnose(s.poses) }

  // MARK: What to leave out

  static let full = "There isn't enough floor for it once the more important pieces are in."
  static func reason(_ t: Trouble, _ a: Asset) -> String {
    switch t {
    case .wall: "No clear stretch of wall or floor is big enough for it alongside the other pieces."
    case .overlap: "It would overlap the other furniture."
    case .door: "It would get in the way of a door."
    case .reach: "It would leave too little room to walk around."
    }
  }
  private func hopeless(_ i: Int) -> String? {
    let a = r.assets[i], w = a.size.x, d = a.size.z, b = space.bounds
    if a.size.y > space.height + 0.005 { return "It is taller than the room." }
    if !((w <= b.w + 0.003 && d <= b.h + 0.003) || (d <= b.w + 0.003 && w <= b.h + 0.003)) { return "It is bigger than the room." }
    if a.role != .sofa, Piece(a, index: 0, shape: .bounding(a)).wall >= 5, !space.edges.isEmpty, !space.edges.contains(where: { $0.length >= w - 0.003 }) { return "No wall is long enough for it." }
    return nil
  }
  /// Chairs need a table, nightstands a bed.
  private func needsParent(_ i: Int, _ active: [Int]) -> Bool {
    let present = active.map { r.assets[$0].role } + r.fixed.map(\.asset.role), asked = r.assets.map(\.role)
    func lost(_ parents: [Role]) -> Bool { asked.contains(where: parents.contains) && !present.contains(where: parents.contains) }
    switch r.assets[i].role {
    case .chair: return lost([.diningTable, .desk])
    case .stool: return lost([.island])
    case .officeChair: return lost([.desk])
    case .nightstand: return lost([.bed])
    case .coffeeTable: return lost([.sofa])
    default: return false
    }
  }
  private func orphans(_ active: inout [Int], _ left: inout [Int: String]) {
    for i in active where needsParent(i, active) { active.removeAll { $0 == i }; left[i] = "The piece it goes with did not fit." }
  }

  // MARK: Choosing variants

  private func difference(_ q: Problem, _ a: [Pose], _ b: [Pose]) -> Double {
    var sum = 0.0, total = 0.0
    for i in q.pieces.indices where q.pieces[i].fixed == nil && !q.pieces[i].role.isMovableSeat {
      let x = q.pieces[i], k = x.w * x.d
      total += k; sum += k * (min(2, simd_distance(a[i].p, b[i].p)) + (a[i].r == b[i].r ? 0 : 0.5))
    }
    return total > 0 ? sum / total : 0
  }
  private func choose(_ q: Problem, _ all: [Solution]) -> [Solution] {
    guard let first = all.first else { return [] }
    var picked = [first]
    let good = all.filter { $0.hard <= 0.003 }
    for (slack, apart) in [(4.0, 0.35), (8.0, 0.2), (12.0, 0.08), (25.0, 0.04)] {
      while picked.count < max(1, r.variants) {
        func score(_ s: Solution) -> Double? {
          let d = picked.map { difference(q, $0.poses, s.poses) }.min() ?? 0
          return d >= apart && s.cost <= first.cost + slack ? s.cost - 3 * d : nil
        }
        guard let b = good.compactMap({ s in score(s).map { (s, $0) } }).min(by: { ($0.1, $0.0.chain) < ($1.1, $1.0.chain) }) else { break }
        picked.append(b.0)
      }
    }
    return picked.sorted { ($0.cost, $0.chain) < ($1.cost, $1.chain) }
  }
  private func finish(_ q: Problem, _ s: Solution, _ left: [Int: String]) -> LayoutVariant {
    var items: [PlacedItem] = []
    for (x, o) in zip(q.pieces, s.poses) where x.asset >= 0 {
      let p = (space.toPlan(o.p) * 1000).rounded(.toNearestOrAwayFromZero) / 1000
      items.append(PlacedItem(asset: r.assets[x.asset], position: p, elevation: 0, rotation: Geo.normalized(angle: space.angle + Double(o.r) * .pi / 2 + o.extra)))
    }
    var f = Finisher(geo: PlanGeometry(r.plan), space: space, shape: shape, fixed: r.fixed, items: items)
    for i in r.assets.indices where r.assets[i].support != .floor { f.queue.append((i, r.assets[i])) }
    f.run()
    let left = left.merging(f.left) { a, _ in a }
    return LayoutVariant(items: f.items, unplaced: left.keys.sorted().map { (r.assets[$0], left[$0] ?? "") }, cost: s.cost)
  }
}
