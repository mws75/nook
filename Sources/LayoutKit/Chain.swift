import DesignCore
import Foundation
import simd

struct Random { var g: SplitMix64
  init(_ seed: UInt64) { g = SplitMix64(seed: seed) }
  @inline(__always) mutating func unit() -> Double { Double(g.next() >> 11) * 0x1p-53 }
  @inline(__always) mutating func below(_ n: Int) -> Int { Int(g.next() % UInt64(max(1, n))) }
  mutating func gauss() -> Double { (-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit()) }
}

struct Problem: Sendable {
  var space: RoomSpace, pieces: [Piece], structures: [Structure], prefs: LayoutPreferences
}
struct Solution: Sendable { var poses: [Pose], cost: Double, hard: Double, chain: Int }

/// What went wrong with a piece, used to explain why it was left out.
enum Trouble: Int, Sendable { case wall, overlap, door, reach }

/// A fixed-size table. Annealing reads these millions of times, and this skips reference counting and exclusivity checks.
struct Table<T> {
  let base: UnsafeMutableBufferPointer<T>
  init(_ a: some Collection<T>) { base = .allocate(capacity: max(1, a.count)); count = a.count; _ = base.initialize(from: a) }
  let count: Int
  var indices: Range<Int> { 0..<count }
  @inline(__always) subscript(i: Int) -> T { get { base.baseAddress.unsafelyUnwrapped[i] } nonmutating set { base.baseAddress.unsafelyUnwrapped[i] = newValue } }
  @inline(__always) func copy(from o: Table<T>) { for i in 0..<count { self[i] = o[i] } }
  func free() { base.deinitialize(); base.deallocate() }
}
/// The parts of a `Piece` the cost needs, with no arrays inside.
struct Body { var role: Role, unit: Piece.Unit, w, d, h, front, wall, corner: Double, fixed: Bool, movable: Bool, seat: Bool
  init(_ p: Piece) { role = p.role; unit = p.unit; w = p.w; d = p.d; h = p.h; front = p.front; wall = p.wall; corner = p.corner; fixed = p.fixed != nil; movable = p.role.isMovableSeat; seat = p.isSeat } }

/// One annealing run. Weights follow docs/research/05-import-and-generation.md, section 4.
final class Chain {
  private let s: RoomSpace, p: Table<Body>, groups: [Group], roots: [Int], prefs: LayoutPreferences, n: Int
  private var rng: Random
  private let pose: Table<Pose>, mode: Table<Int>, keptPose: Table<Pose>, keptMode: Table<Int>
  private let rects: Table<Rect>, parts: Table<Rect>, owner: Table<Int>, range: Table<Range<Int>>, box: Table<Rect>
  /// Pair tables, i * n + j: may stand close; may stand in front; may stand beside a bed.
  private let friends: Table<Bool>, welcome: Table<Bool>, bedside: Table<Bool>, onlySelf: Table<Bool>
  private let middle: Vec2
  private let edges: Table<RoomSpace.Edge>, doors: Table<RoomSpace.Door>, windows: Table<RoomSpace.Window>, cuts: Table<Rect>?, obstacles: Table<RoomSpace.Obstacle>
  private var reach: ReachGrid, comfort: ReachGrid
  private let sofa: Int?, tv: Int?, bed: Int?, coffee: Int?, table: Int?
  /// Nudges this run to try the main piece on one particular wall, so that the variants really differ. Not part of the final cost.
  private var homeSide: Int?
  private(set) var hard = 0.0
  private var trouble: [(Int, Trouble)]?

  init(_ q: Problem, structure: Structure, seed: UInt64, homeSide: Int? = nil) {
    self.homeSide = homeSide
    let ps = q.pieces, n = ps.count
    s = q.space; p = Table(ps.map(Body.init)); groups = structure.groups; roots = structure.roots; prefs = q.prefs; self.n = n; rng = Random(seed)
    pose = Table(ps.map { $0.fixed ?? Pose(0, 0, 0) }); keptPose = Table(ps.map { $0.fixed ?? Pose(0, 0, 0) })
    mode = Table(groups.map { _ in 0 }); keptMode = Table(groups.map { _ in 0 })
    box = Table(ps.map { _ in Rect(0, 0, 0, 0) }); parts = Table(ps.flatMap(\.parts)); rects = Table(ps.flatMap(\.parts)); owner = Table(ps.indices.flatMap { i in ps[i].parts.map { _ in i } })
    var at = 0
    range = Table(ps.map { x in defer { at += x.parts.count }; return at..<(at + x.parts.count) })
    func pairs(_ f: (Int, Int) -> Bool) -> Table<Bool> { Table((0..<(n * n)).map { f($0 / max(1, n), $0 % max(1, n)) }) }
    friends = pairs { $0 != $1 && Self.belong(ps[$0].role, ps[$1].role) }
    welcome = pairs { i, j in
      if i == j || ps[j].role.isMovableSeat { return true }
      if ps[i].isSeat { return [.coffeeTable, .ottoman, .armchair, .sofa].contains(ps[j].role) }
      return ps[i].role == .bed && [.bench, .ottoman, .nightstand].contains(ps[j].role)
    }
    bedside = pairs { $0 == $1 || ps[$1].role == .nightstand }
    onlySelf = pairs { $0 == $1 }
    middle = s.cutouts?.isEmpty ?? false ? s.bounds.center : s.inner.reduce(.zero, +) / Double(s.inner.count)
    edges = Table(s.edges); doors = Table(s.doors); windows = Table(s.windows); cuts = s.cutouts.map { Table($0) }; obstacles = Table(s.obstacles)
    func role(_ r: Role) -> Int? { ps.firstIndex { $0.role == r } }
    sofa = role(.sofa); tv = role(.tvStand); bed = role(.bed); coffee = role(.coffeeTable); table = role(.diningTable)
    reach = ReachGrid(s, radius: 0.30); comfort = ReachGrid(s, radius: 0.38)
    for i in 0..<n where p[i].fixed { place(i) }
  }
  deinit {
    p.free(); pose.free(); mode.free(); keptPose.free(); keptMode.free(); rects.free(); parts.free(); owner.free(); range.free(); box.free(); friends.free(); welcome.free(); bedside.free(); onlySelf.free()
    edges.free(); doors.free(); windows.free(); cuts?.free(); obstacles.free()
  }

  /// Pieces that are meant to stand close, so a narrow gap between them is no fault.
  private static func belong(_ a: Role, _ b: Role) -> Bool {
    func both(_ set: Set<Role>) -> Bool { set.contains(a) && set.contains(b) }
    if (a.isMovableSeat && b.isTable) || (b.isMovableSeat && a.isTable) || (a.isMovableSeat && b.isMovableSeat) { return true }
    if a == .bed || b == .bed { return both([.bed, .nightstand, .bench, .ottoman]) }
    return both([.counter, .fridge, .tallKitchen]) || both([.tvStand, .speaker]) || both([.sofa, .sideTable, .floorLamp, .coffeeTable, .ottoman, .armchair, .plant])
  }

  // MARK: Geometry of the current state

  private func place(_ i: Int) {
    let q = pose[i], c = p[i]
    let half = q.r % 2 == 0 ? Vec2(c.w, c.d) / 2 : Vec2(c.d, c.w) / 2
    box[i] = Rect(q.x - half.x, q.y - half.y, q.x + half.x, q.y + half.y)
    if q.extra != 0 {
      let f = Footprint(center: q.p, half: [c.w / 2, c.d / 2], rotation: Double(q.r) * .pi / 2 + q.extra)
      box[i] = Rect(f.corners)
      for part in range[i] {
        let m = parts[part], a = Double(q.r) * .pi / 2 + q.extra
        rects[part] = Rect(Footprint(center: q.p + Geo.rotate(m.center, a), half: [m.w / 2, m.h / 2], rotation: a).corners)
      }
      return
    }
    for part in range[i] {
      let r = Quarter.turn(parts[part], q.r)
      rects[part] = Rect(q.x + r.x0, q.y + r.y0, q.x + r.x1, q.y + r.y1)
    }
  }
  private func layOut() {
    for k in groups.indices { groups[k].modes[mode[k]].withUnsafeBufferPointer { m in
      let a = pose[groups[k].anchor]
      for j in 0..<m.count { pose[groups[k].children[j]] = a.placing(m[j]) }
    } }
    for i in 0..<n where !p[i].fixed { place(i) }
  }
  @inline(__always) private func zone(_ i: Int, _ depth: Double, _ q: Int, inset: Double = 0) -> Rect {
    let b = box[i]
    return switch q {
    case 0: Rect(b.x0 + inset, b.y1, b.x1 - inset, b.y1 + depth)
    case 1: Rect(b.x1, b.y0 + inset, b.x1 + depth, b.y1 - inset)
    case 2: Rect(b.x0 + inset, b.y0 - depth, b.x1 - inset, b.y0)
    default: Rect(b.x0 - depth, b.y0 + inset, b.x0, b.y1 - inset)
    }
  }
  /// Area and depth of the part of `r` beyond the walls.
  @inline(__always) private func outside(_ r: Rect) -> (area: Double, depth: Double) {
    guard let cuts else { return s.outside(r) }
    let b = s.bounds
    var area = r.area - r.overlap(b), depth = max(0, max(max(b.x0 - r.x0, r.x1 - b.x1), max(b.y0 - r.y0, r.y1 - b.y1)))
    for k in cuts.indices { let a = r.overlap(cuts[k]); if a > 0 { area += a; depth = max(depth, r.depth(cuts[k])) } }
    return (area, depth)
  }
  /// Share of a zone that is wall or furniture, apart from what `fine` allows there.
  private func blocked(_ z: Rect, _ i: Int, _ fine: Table<Bool>) -> Double {
    var a = outside(z).area
    for k in rects.indices where !fine[i * n + owner[k]] { a += z.overlap(rects[k]) }
    for k in obstacles.indices where obstacles[k].from < 1.5 { a += z.overlap(obstacles[k].rect) }
    return min(1, a / max(1e-6, z.area))
  }
  /// How far an item is from the middle of the wall it backs on to.
  private func offCentre(_ i: Int) -> Double {
    let q = pose[i], at = back(box[i], q.r)
    var best = Double.infinity, off = 0.0
    for k in edges.indices where edges[k].quarter == q.r { let e = edges[k], d = abs(e.at - at); if d < best { best = d; off = abs((q.r % 2 == 0 ? q.x : q.y) - (e.lo + e.hi) / 2) } }
    return min(1, off / 1.2)
  }
  @inline(__always) private func band(_ d: Double, _ lo: Double, _ hi: Double) -> Double { d < lo ? 1 - (d / lo) * (d / lo) : d > hi ? 1 - (hi / d) * (hi / d) : 0 }

  // MARK: Cost

  /// Stops early and returns infinity once the cost passes `limit`.
  private func cost(limit: Double) -> Double {
    var c = 0.0
    hard = 0
    func break_(_ i: Int, _ t: Trouble, _ depth: Double, _ area: Double) {
      c += 40 * area + 8 * depth
      if depth > 0.003 { c += 0.6; hard += depth; trouble?.append((i, t)) }
    }
    // Solid things: walls, each other, doors.
    for k in rects.indices {
      let i = owner[k], r = rects[k], isFixed = p[i].fixed
      if !isFixed {
        let o = outside(r)
        if o.depth > 1e-6 { break_(i, .wall, o.depth, o.area) }
        for k in obstacles.indices where obstacles[k].from < p[i].h { let b = obstacles[k], d = r.depth(b.rect); if d > 1e-6 { break_(i, .wall, d, r.overlap(b.rect)) } }
        for k in doors.indices { let d = doors[k], q = r.depth(d.clear); if q > 1e-6 { break_(i, .door, q, r.overlap(d.clear)) } }
        for k in windows.indices where p[i].h > windows[k].sill + 0.1 { let w = windows[k]; c += 5 * min(1, r.overlap(w.strip) / max(0.1, w.strip.area)) * min(1, (p[i].h - w.sill) / 0.5) }
      }
      for m in (k + 1)..<max(k + 1, rects.count) {
        let j = owner[m]
        if j == i || (isFixed && p[j].fixed) { continue }
        let d = r.depth(rects[m])
        if d > 1e-6 && !(friends[i * n + j] && (p[i].movable != p[j].movable)) { break_(max(i, j), .overlap, d, r.overlap(rects[m])) }
      }
    }
    if c > limit { return .infinity }

    if let homeSide, let a = bed ?? sofa ?? table ?? roots.first, !p[a].fixed, pose[a].r != homeSide { c += 3 }
    let open = 0.6 + 0.8 * prefs.openness, tidy = 0.3 + 1.4 * prefs.symmetry
    for i in 0..<n where !p[i].fixed {
      let x = p[i], q = pose[i], b = box[i]
      // Back to a wall, fully supported by it.
      if x.wall > 0 || x.corner > 0 {
        var gap = 2.0, side = 2.0
        let along = q.r % 2 == 0, lo = along ? b.x0 : b.y0, hi = along ? b.x1 : b.y1
        let back = q.r == 0 ? b.y0 : q.r == 1 ? b.x0 : q.r == 2 ? b.y1 : b.x1
        for k in edges.indices {
          let e = edges[k]
          if e.quarter == q.r {
            let on = max(0, min(hi, e.hi) - max(lo, e.lo)) / max(0.01, hi - lo)
            gap = min(gap, abs(back - e.at) + (1 - on) * 0.6)
          } else if (e.quarter + q.r) % 2 == 1, min(along ? b.y1 : b.x1, e.hi) - max(along ? b.y0 : b.x0, e.lo) > 0.05 {
            side = min(side, e.quarter == 1 || e.quarter == 0 ? abs(lo - e.at) : abs(hi - e.at))
          }
        }
        if x.wall > 0 { c += (x.role == .sofa ? x.wall * (0.6 + 0.8 * (1 - abs(prefs.openness - 0.5))) : x.wall) * min(1, gap / 0.5) + (gap > 0.004 && gap < 0.2 ? 0.4 : 0) }
        if x.corner > 0 { c += x.corner * (min(1, side / 0.8) + (x.wall == 0 ? min(1, gap / 0.8) : 0)) }
        if x.wall >= 4, side > 0.03, side < 0.3 { c += 0.5 } // A sliver that only collects dust.
      }
      // Room to use it.
      if x.front > 0.2 && !x.movable && x.role != .diningTable && x.role != .coffeeTable {
        let z = zone(i, x.front, q.r, inset: min(0.05, x.w * 0.1))
        let v = blocked(z, i, welcome)
        c += (x.unit == .wet || x.unit == .hot ? 12 : x.role == .counter || x.role == .fridge || x.role == .toilet ? 7 : x.role == .sofa || x.role == .armchair ? 3 : 5) * open * v
      }
      switch x.role {
      case .bed:
        // A way in on both sides of a big bed, on one side of a small one.
        let l = blocked(zone(i, 0.6, (q.r + 3) % 4) , i, bedside), r = blocked(zone(i, 0.6, (q.r + 1) % 4) , i, bedside)
        c += 5 * min(l, r) + (x.w > 1.2 ? 3.5 : 0.3) * max(l, r)
        for k in doors.indices { c += 1.2 * min(1, b.overlap(doors[k].path) / max(0.2, b.area * 0.5)) }
        for k in windows.indices where windows[k].quarter == q.r { c += 0.8 * min(1, b.overlap(windows[k].strip) / max(0.05, windows[k].strip.area * 0.5)) }
        c += 0.9 * tidy * offCentre(i)
      case .diningTable:
        let wish = s.room.kind == .dining || n < 8 ? 1.5 : 0.4, m = middle
        c += wish * tidy * min(1, simd_distance(q.p, m) / 1.5)
        var seats = Vec2.zero, count = 0.0 // Balanced round the table.
        for j in 0..<n where p[j].role == .chair && box[j].gap(b) < 0.05 { seats += pose[j].p; count += 1 }
        if count > 1 { c += 1.2 * tidy * min(1, simd_distance(seats / count, q.p) / 0.4) }
      case .chair, .officeChair:
        // Somewhere to push the chair back to.
        c += 1.6 * open * blocked(zone(i, 0.45, (q.r + 2) % 4), i, onlySelf)
      case .armchair:
        if let a = sofa ?? coffee {
          let d = box[a].gap(b); c += 1.5 * band(max(0.01, d), 0.15, 1.6)
          let v = (coffee.map { pose[$0].p } ?? pose[a].p) - q.p, l = max(1e-6, simd_length(v)); c += 1.2 * (1 - simd_dot(v / l, Quarter.front[q.r]))
        }
        else { let v = middle - q.p, l = max(1e-6, simd_length(v)); c += 1.2 * (1 - simd_dot(v / l, Quarter.front[q.r])) } // A reading chair looks into the room.
        if let t = tv { let v = pose[t].p - q.p, l = max(1e-6, simd_length(v)); c += 0.8 * max(0, 0.5 - simd_dot(v / l, Quarter.front[q.r])) }
      case .floorLamp:
        var g = Double.infinity
        for j in 0..<n where p[j].seat || p[j].role == .desk || p[j].role == .bed { g = min(g, box[j].gap(b)) }
        if g < .infinity { c += 1.5 * band(max(0.01, g), 0.001, 0.35) }
      case .sideTable:
        var g = Double.infinity
        for j in 0..<n where p[j].seat { g = min(g, box[j].gap(b)) }
        if g < .infinity { c += 8 * band(max(0.01, g), 0.001, 0.15) }
      case .desk:
        if windows.count > 0 {
          let w = windows[0]
          c += 0.6 * abs(simd_dot(Quarter.front[q.r], Quarter.front[w.quarter])) + 0.8 * min(1, simd_distance(q.p, w.center) / 4)
        }
      case .toilet:
        let pad = max(0, 0.38 - x.w / 2)
        if pad > 0.01 { c += 4 * (blocked(zone(i, pad, (q.r + 1) % 4), i, onlySelf) + blocked(zone(i, pad, (q.r + 3) % 4), i, onlySelf)) }
        for k in doors.indices { c += 0.5 * min(1, b.overlap(doors[k].path) / b.area) }
      case .tvStand, .counter: // Glare behind a screen; a cooker needs a hood.
        if x.role == .tvStand || x.unit == .hot { for k in windows.indices where windows[k].quarter == q.r { let w = windows[k]; c += (x.unit == .hot ? 2.5 : 1.2) * min(1, b.overlap(w.strip) / max(0.05, w.strip.area * 0.5)) } }
      default: break
      }
      if (x.role == .sofa || x.role == .desk) && prefs.faceWindow != 0.5, windows.count > 0 {
        let w = windows[0]
        // A window's inward direction is the opposite of looking at it.
        c += 5 * (prefs.faceWindow - 0.5) * (1 + simd_dot(Quarter.front[q.r], Quarter.front[w.quarter])) / 2 + (prefs.faceWindow < 0.5 ? 2.5 * (0.5 - prefs.faceWindow) : 0)
      }
      if prefs.openness > 0.5 {
        let m = s.bounds, mid = Rect(m.x0 + m.w * 0.3, m.y0 + m.h * 0.3, m.x1 - m.w * 0.3, m.y1 - m.h * 0.3)
        c += 3 * (prefs.openness - 0.5) * 2 * b.overlap(mid) / mid.area
      }
      // Awkward gaps between neighbours.
      for j in 0..<n where j != i && !friends[i * n + j] && (j > i || p[j].fixed) {
        let g = box[j].gap(b)
        if g > 0.02 && g < 0.35 { c += 1.1 * (1 - g / 0.35) + 0.3 }
      }
    }
    if c > limit { return .infinity }
    relations(&c, tidy)
    // Weight spread across the room.
    var m = Vec2.zero, total = 0.0
    for i in 0..<n { m += box[i].center * box[i].area; total += box[i].area }
    if total > 0 { let o = m / total - s.bounds.center; c += 3 * simd_length(Vec2(o.x / s.bounds.w, o.y / s.bounds.h)) }
    if c > limit { return .infinity }
    walk(&c)
    return c
  }
  @inline(__always) private func back(_ b: Rect, _ r: Int) -> Double { r == 0 ? b.y0 : r == 1 ? b.x0 : r == 2 ? b.y1 : b.x1 }

  /// Sofa, TV and bed as a set.
  private func relations(_ c: inout Double, _ tidy: Double) {
    if let t = tv, let v = sofa ?? bed {
      let d = pose[t].p - pose[v].p, l = max(1e-6, simd_length(d)), f = Quarter.front[pose[v].r], look = simd_dot(d / l, f), facing = -simd_dot(d / l, Quarter.front[pose[t].r])
      let off = abs(Geo.cross(d, f)), near = prefs.openness < 0.5 ? 2.6 : 3.4
      c += 4 * ((1 - look) + (1 - facing)) + 3 * tidy * min(1, off / 0.7) + 4 * band(l, 1.9, sofa == nil ? 5 : near + 0.4)
      // Nothing tall or seated between them.
      let a = box[v], b = box[t], vertical = pose[v].r % 2 == 0
      let lane = vertical ? Rect(max(a.x0, b.x0), min(a.y1, b.y1), min(a.x1, b.x1), max(a.y0, b.y0)) : Rect(min(a.x1, b.x1), max(a.y0, b.y0), max(a.x0, b.x0), min(a.y1, b.y1))
      if lane.w > 0, lane.h > 0 { for i in 0..<n where i != t && i != v && p[i].h > 0.55 { c += 4 * min(1, lane.overlap(box[i]) / max(0.1, box[i].area)) } }
    }
    if let a = sofa {
      for i in 0..<n where p[i].role == .diningTable || p[i].role == .desk { let g = box[a].gap(box[i]); if g < 0.8 { c += 2 * (1 - g / 0.8) } }
      // A dining table in the middle of the seating area.
      if let t = table, !p[t].fixed || !p[a].fixed { c += 5 * min(1, zone(a, 2.1, pose[a].r).overlap(box[t].grown(0.2)) / max(0.1, box[t].area)) }
      if tv == nil { // Look into the room rather than at a nearby wall.
        c += 2 * outside(zone(a, 2, pose[a].r)).area / max(0.1, 2 * p[a].w)
        c += 0.6 * tidy * offCentre(a)
      }
      if let k = coffee, p[k].fixed || p[a].fixed { // Not tied as a group when either is locked.
        let v = pose[k].p - pose[a].p; c += 4 * band(max(0.01, box[a].gap(box[k])), 0.36, 0.48) + 2 * (1 - simd_dot(v, Quarter.front[pose[a].r]) / max(1e-6, simd_length(v)))
      }
    }
  }
  /// Can someone get in, and to everything?
  private func walk(_ c: inout Double) {
    reach.clear()
    for k in rects.indices where !p[owner[k]].movable { reach.block(rects[k]) }
    reach.flood()
    var lost = 0.0
    for i in 0..<n where !p[i].fixed && !reached(i, reach) { lost += 1; trouble?.append((i, .reach)) }
    for d in s.doors.dropFirst() where !reach.touches(Rect(d.entry.x, d.entry.y, d.entry.x, d.entry.y).grown(0.15)) { lost += 2; trouble?.append((-1, .reach)) }
    if lost > 0 { c += 6 * lost + 1; hard += lost; return }
    comfort.clear()
    for k in rects.indices where !p[owner[k]].movable { comfort.block(rects[k]) }
    comfort.flood()
    for i in 0..<n where !p[i].fixed && p[i].front > 0.3 && !reached(i, comfort) { c += 0.5 }
    for d in s.doors.dropFirst() where !comfort.touches(Rect(d.entry.x, d.entry.y, d.entry.x, d.entry.y).grown(0.15)) { c += 1.2 }
  }
  private func reached(_ i: Int, _ g: ReachGrid) -> Bool {
    switch p[i].role {
    case .chair, .stool, .officeChair: return true // Judged by their table.
    case .tvStand, .sofa, .desk, .lowStorage, .tallStorage, .counter, .fridge, .tallKitchen, .toilet, .vanity, .floorMirror, .console, .armchair:
      return g.touches(zone(i, 0.55, pose[i].r)) || (p[i].seat && g.touches(box[i].grown(0.35)))
    case .bed, .diningTable, .island, .tub, .shower: return g.touches(box[i].grown(0.42))
    default: return g.touches(box[i].grown(0.45)) // Lamps, plants and side tables only need an arm's length.
    }
  }

  // MARK: Moves

  /// Puts a piece flush against a random stretch of wall that can hold it.
  private func toWall(_ i: Int) {
    guard !s.edges.isEmpty else { return }
    let x = p[i]
    for _ in 0..<4 {
      let e = s.edges[rng.below(s.edges.count)]
      guard e.length >= x.w - 0.002 else { continue }
      let room = max(0, e.length - x.w), pick = rng.below(6)
      let t = e.lo + x.w / 2 + (pick == 0 ? 0 : pick == 1 ? room : pick == 2 ? room / 2 : rng.unit() * room)
      pose[i] = against(e, t, x.d); return
    }
  }
  private func against(_ e: RoomSpace.Edge, _ t: Double, _ d: Double) -> Pose {
    switch e.quarter { case 0: Pose(t, e.at + d / 2, 0); case 1: Pose(e.at + d / 2, t, 1); case 2: Pose(t, e.at - d / 2, 2); default: Pose(e.at - d / 2, t, 3) }
  }
  private func start() {
    for i in roots {
      let m = s.bounds
      pose[i] = Pose(m.x0 + rng.unit() * m.w, m.y0 + rng.unit() * m.h, rng.below(4))
      if p[i].wall > 0 { toWall(i) }
    }
    for g in groups.indices { mode[g] = rng.below(groups[g].modes.count) }
  }
  private func move(_ heat: Double) {
    let spread = 0.8 * pow(0.03 / 0.8, heat), k = rng.below(100)
    if k >= 84 && !groups.isEmpty || roots.isEmpty { if !groups.isEmpty { let g = rng.below(groups.count); mode[g] = rng.below(groups[g].modes.count) }; return }
    let i = roots[rng.below(roots.count)], x = p[i]
    switch k {
    case 0..<46:
      // Things on a wall slide along it.
      let dx = rng.gauss() * spread, dy = rng.gauss() * spread, stay = x.wall > 0 && rng.unit() < 0.7
      if !stay || pose[i].r % 2 == 0 { pose[i].x += dx }
      if !stay || pose[i].r % 2 == 1 { pose[i].y += dy }
    case 46..<52: pose[i].r = rng.below(4)
    case 52..<70: if x.wall > 0 || x.corner > 0 || rng.unit() < 0.3 { toWall(i) } else { let m = s.bounds; pose[i].x = m.x0 + rng.unit() * m.w; pose[i].y = m.y0 + rng.unit() * m.h }
    case 70..<75:
      let j = roots[rng.below(roots.count)]
      let q = pose[i]; pose[i] = pose[j]; pose[j] = q
    default: relate(i)
    }
  }
  /// Moves that put a piece where it usually belongs.
  private func relate(_ i: Int) {
    if i == tv, let v = sofa ?? bed { facing(i, v) }
    else if i == sofa, let t = tv, p[t].fixed || rng.unit() < 0.5 {
      let q = pose[t], l = 2.1 + rng.unit() * 1.4, f = q.p + Quarter.front[q.r] * l
      pose[i] = Pose(f.x, f.y, (q.r + 2) & 3)
    } else if p[i].role == .diningTable { let m = s.bounds.center; pose[i].x = m.x; pose[i].y = m.y }
    else if p[i].role == .floorLamp || p[i].role == .sideTable || p[i].role == .armchair, let v = sofa ?? p.indices.first(where: { p[$0].seat || p[$0].role == .desk }), v != i {
      let side = rng.unit() < 0.5 ? -1.0 : 1.0
      pose[i] = pose[v].placing(p[i].role == .armchair ? Pose(side * (p[v].w / 2 + 0.1 + rng.unit() * 0.4 + p[i].d / 2), p[v].d / 2 + 0.7, side < 0 ? 1 : 3)
                                                      : Pose(side * (p[v].w / 2 + 0.05 + p[i].w / 2), -p[v].d / 2 + p[i].d / 2, 0))
    } else if p[i].wall > 0 { // Beside another piece on the same wall.
      let j = roots[rng.below(roots.count)]
      guard j != i, p[j].wall > 0 else { return }
      let side = rng.unit() < 0.5 ? -1.0 : 1.0
      pose[i] = pose[j].placing(Pose(side * (p[j].w + p[i].w) / 2, (p[i].d - p[j].d) / 2, 0))
    }
  }
  /// Puts a screen on the wall its viewer looks at.
  private func facing(_ i: Int, _ v: Int) {
    let q = pose[v], f = (q.r + 2) & 3, t = q.r % 2 == 0 ? q.x : q.y
    let ahead = s.edges.filter { $0.quarter == f && $0.lo <= t && $0.hi >= t && (Quarter.front[q.r].x + Quarter.front[q.r].y) * ($0.at - (q.r % 2 == 0 ? q.y : q.x)) > 0 }
    if let e = ahead.min(by: { abs($0.at - (q.r % 2 == 0 ? q.y : q.x)) < abs($1.at - (q.r % 2 == 0 ? q.y : q.x)) }) { pose[i] = against(e, min(max(t, e.lo + p[i].w / 2), max(e.lo + p[i].w / 2, e.hi - p[i].w / 2)), p[i].d) }
  }

  // MARK: Run

  func run(steps: Int, index: Int) -> Solution {
    start(); layOut()
    var c = cost(limit: .infinity), best = (Array(pose.base.prefix(n)), Array(mode.base.prefix(mode.count)), c)
    for k in 0..<steps {
      if k & 511 == 0 && Task.isCancelled { break }
      let heat = Double(k) / Double(steps), t = 4 * pow(0.01 / 4, heat)
      save()
      move(heat); layOut()
      let limit = c - t * log(max(1e-300, rng.unit())), new = cost(limit: limit)
      if new <= limit { c = new; if c < best.2 { best = (Array(pose.base.prefix(n)), Array(mode.base.prefix(mode.count)), c) } } else { restore() }
    }
    for i in 0..<n { pose[i] = best.0[i] }
    for g in groups.indices { mode[g] = best.1[g] }
    layOut()
    homeSide = nil
    polish(cost(limit: .infinity))
    layOut()
    let final = cost(limit: .infinity)
    return Solution(poses: Array(pose.base.prefix(n)), cost: final, hard: hard, chain: index)
  }
  private func save() { keptPose.copy(from: pose); keptMode.copy(from: mode) }
  private func restore() { pose.copy(from: keptPose); mode.copy(from: keptMode) }
  /// Small exact moves that make things flush and centred.
  private func polish(_ start: Double) {
    var c = start
    func attempt(_ edit: () -> Void) {
      save()
      edit(); layOut()
      let new = cost(limit: c + 1e-9)
      if new < c - 1e-9 { c = new } else { restore(); layOut() }
    }
    for round in 0..<3 {
      for i in roots {
        for e in s.edges {
          let q = pose[i], b = box[i], along = q.r % 2 == 0
          if e.quarter == q.r { attempt { self.pose[i] = self.against(e, along ? q.x : q.y, self.p[i].d) } }
          else if (e.quarter + q.r) % 2 == 1 {
            let d = e.quarter == 1 ? e.at - b.x0 : e.quarter == 3 ? e.at - b.x1 : e.quarter == 0 ? e.at - b.y0 : e.at - b.y1
            attempt { if along { self.pose[i].x += d } else { self.pose[i].y += d } }
          }
          if e.quarter == q.r { attempt { if along { self.pose[i].x = (e.lo + e.hi) / 2 } else { self.pose[i].y = (e.lo + e.hi) / 2 } } }
        }
        if let t = tv, let v = sofa ?? bed, i == t || i == v {
          let o = i == t ? v : t
          attempt { if self.pose[o].r % 2 == 0 { self.pose[i].x = self.pose[o].x } else { self.pose[i].y = self.pose[o].y } }
        }
        for j in 0..<n where j != i { // Shoulder to shoulder.
          let a = box[i], b = box[j]
          for d in [Vec2(b.x1 - a.x0, 0), Vec2(b.x0 - a.x1, 0), Vec2(0, b.y1 - a.y0), Vec2(0, b.y0 - a.y1)] where simd_length(d) < 0.4 { attempt { self.pose[i].x += d.x; self.pose[i].y += d.y } }
        }
        for d in [0.25, 0.1, 0.04, 0.01] { for v in Quarter.front { attempt { self.pose[i].x += v.x * d; self.pose[i].y += v.y * d } } }
      }
      for g in groups.indices { for m in groups[g].modes.indices where m != mode[g] && round < 2 { attempt { self.mode[g] = m } } }
    }
  }
  /// Everything wrong with a finished layout.
  func diagnose(_ poses: [Pose]) -> [(Int, Trouble)] {
    for i in 0..<n { pose[i] = poses[i]; place(i) }
    trouble = []
    _ = cost(limit: .infinity)
    defer { trouble = nil }
    return trouble ?? []
  }
}
