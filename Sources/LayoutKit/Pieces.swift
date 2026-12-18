import DesignCore
import Foundation
import simd

/// Position in the room frame: centre, quarter turns, and a small extra angle for seats round a circular table.
struct Pose: Sendable, Hashable {
  var x, y: Double, r: Int, extra: Double
  init(_ x: Double, _ y: Double, _ r: Int, _ extra: Double = 0) { self.x = x; self.y = y; self.r = r; self.extra = extra }
  var p: Vec2 { [x, y] }
  /// A pose given relative to this one.
  @inline(__always) func placing(_ c: Pose) -> Pose {
    let q = p + Quarter.right[r] * c.x + Quarter.front[r] * c.y
    return Pose(q.x, q.y, (r + c.r) & 3, c.extra)
  }
}

extension Pose {
  /// The inverse of `placing`: `q` as seen from this pose.
  func relative(_ q: Pose) -> Pose {
    let v = q.p - p
    return Pose(simd_dot(v, Quarter.right[r]), simd_dot(v, Quarter.front[r]), (q.r - r) & 3, q.extra)
  }
}

/// One item as the solver sees it.
struct Piece: Sendable {
  enum Unit: Sendable { case plain, cold, wet, hot }
  /// Index in the request's assets; -1 for an item that is already in the room.
  var asset: Int
  var role: Role
  var w, d, h: Double
  /// Solid parts at quarter turn 0, relative to the centre.
  var parts: [Rect]
  /// Free depth wanted in front.
  var front: Double
  /// How much it wants its back, and its side, against a wall.
  var wall = 0.0, corner = 0.0
  var fixed: Pose?
  /// Place in a kitchen row.
  var unit = Unit.plain
  var isSeat: Bool { role == .sofa || role == .armchair }

  init(_ a: Asset, index: Int, shape: ItemShape, fixed: Pose? = nil) {
    asset = index; role = a.role; w = a.size.x; d = a.size.z; h = a.size.y; self.fixed = fixed
    let whole = Rect(-w / 2, -d / 2, w / 2, d / 2)
    parts = [whole]
    // L-shaped pieces keep their notch; everything else is its bounding box.
    if ["sectional_l", "sofa_chaise", "desk_l"].contains(a.type ?? "") {
      let all = shape.boxes.map { Rect($0.min.x, $0.min.z, $0.max.x, $0.max.z) }.sorted { $0.area > $1.area }
      var kept: [Rect] = []
      for r in all where r.w > 0.1 && r.h > 0.1 && !kept.contains(where: { $0.overlap(r) > r.area * 0.98 }) { kept.append(r) }
      if kept.count > 1 && kept.count <= 6 { parts = kept }
    }
    front = min(a.frontClearance, 0.95)
    switch role {
    case .sofa: wall = 2; front = min(front, 0.8)
    case .armchair: front = 0.4
    case .bed: wall = 5; front = 0.65
    case .crib: wall = 4; corner = 0.5
    case .tvStand: wall = 6
    case .tallStorage, .lowStorage: wall = a.type == "filing_cabinet" ? 3 : 6; corner = 0.3; front = max(front, 0.6)
    case .console: wall = 4
    case .desk: wall = 2.5; front = max(front, 0.85)
    case .counter, .fridge, .tallKitchen: wall = 7; front = max(front, 0.95); corner = 0.3
    case .toilet: wall = 7; front = max(front, 0.6)
    case .vanity: wall = 7; front = max(front, 0.65)
    case .tub: wall = 5; corner = 2; front = max(front, 0.6)
    case .shower: wall = 5; corner = 3; front = max(front, 0.6)
    case .bench: wall = 2; front = 0.5
    case .plant: corner = 1.2
    case .floorLamp: corner = 0.8
    case .coatRack, .speaker, .divider: corner = 0.8
    case .floorMirror: wall = 5
    case .island: front = max(front, 0.95)
    case .nightstand: wall = 3
    default: break
    }
    switch a.type ?? "" {
    case "refrigerator", "tall_cabinet": unit = .cold
    case "sink_cabinet", "dishwasher": unit = .wet
    case "range": unit = .hot
    default: break
    }
    if role == .other && a.backToWall { wall = 4 }
  }
}

/// Pieces that belong together, held at sensible distances. The solver picks a mode instead of five separate positions.
struct Group: Sendable { var anchor: Int, children: [Int], modes: [[Pose]] }
struct Structure: Sendable { var groups: [Group], roots: [Int] }

enum Grouping {
  /// Different ways to tie the pieces together. Chains try each, so a lamp that cannot stand by the sofa may go to a corner.
  static func structures(_ p: [Piece], _ space: RoomSpace) -> [Structure] {
    var out = [build(p, space, loose: [], splitKitchen: false)]
    let extras = p.indices.filter { p[$0].fixed == nil && [.floorLamp, .sideTable].contains(p[$0].role) }
    if !extras.isEmpty { out.append(build(p, space, loose: Set(extras), splitKitchen: false)) }
    if p.filter({ kitchen($0) && $0.fixed == nil }).count > 3 { out.append(build(p, space, loose: [], splitKitchen: true)) }
    return out
  }
  private static func kitchen(_ p: Piece) -> Bool { [.counter, .fridge, .tallKitchen].contains(p.role) }

  private static func build(_ p: [Piece], _ space: RoomSpace, loose: Set<Int>, splitKitchen: Bool) -> Structure {
    var groups: [Group] = [], taken = loose
    func all(_ r: Role...) -> [Int] { p.indices.filter { r.contains(p[$0].role) } }
    func new(_ r: Role...) -> [Int] { p.indices.filter { r.contains(p[$0].role) && p[$0].fixed == nil && !taken.contains($0) } }
    func tie(_ a: Int, _ c: [Int], _ modes: [[Pose]]) { if !c.isEmpty && !modes.isEmpty { groups.append(Group(anchor: a, children: c, modes: modes)); taken.formUnion(c) } }
    let hasTV = !all(.tvStand).isEmpty

    // Sofa: coffee table, side tables and lamps, armchairs.
    if let s = all(.sofa).first {
      let sofa = p[s], coffee = new(.coffeeTable).first ?? new(.ottoman).first
      let (seatX, seatY) = notch(sofa)
      var reachY = seatY + 0.9, halfCoffee = 0.4
      if let c = coffee {
        let t = p[c]
        tie(s, [c], [0.42, 0.38, 0.46].map { [Pose(seatX, seatY + $0 + t.d / 2, 0)] })
        reachY = seatY + 0.42 + t.d; halfCoffee = t.w / 2
      }
      let beside = Array((new(.sideTable) + new(.floorLamp)).prefix(3))
      tie(s, beside, (0..<(1 << beside.count)).map { mask in
        var edge = [sofa.w / 2 + 0.05, sofa.w / 2 + 0.05]
        return beside.enumerated().map { k, i in
          let side = mask >> k & 1, x = edge[side] + p[i].w / 2
          edge[side] += p[i].w + 0.05
          return Pose(side == 0 ? -x : x, -sofa.d / 2 + p[i].d / 2 + 0.03, 0)
        }
      })
      let chairs = Array(new(.armchair).prefix(2)), yc = seatY + 0.42 + (reachY - seatY - 0.42) / 2
      if let a = chairs.first {
        let c = p[a], far = max(sofa.w / 2, halfCoffee + 0.42) + c.d / 2
        var modes: [[Pose]] = []
        for e in [0.05, -0.15, 0.3, 0.6] {
          for dy in [0.0, 0.3, -0.2] {
            let left = Pose(-far - e, yc + dy, 1), right = Pose(far + e, yc + dy, 3)
            if chairs.count == 1 { modes += [[left], [right]] }
            else {
              modes.append([left, right])
              let step = (c.w + p[chairs[1]].w) / 4 + 0.08
              for q in [left, right] { var m = q, n = q; m.y += step; n.y -= step; modes.append([m, n]) }
            }
          }
        }
        if !hasTV {
          let y = reachY + 0.45 + c.d / 2
          if chairs.count == 1 { modes += [[Pose(seatX, y, 2)], [Pose(seatX - 0.5, y, 2)], [Pose(seatX + 0.5, y, 2)]] }
          else { let x = (c.w + p[chairs[1]].w) / 4 + 0.15; modes.append([Pose(seatX - x, y, 2), Pose(seatX + x, y, 2)]) }
        }
        tie(s, chairs, modes)
      }
    }
    // Bed: nightstands and a bench.
    for b in all(.bed) {
      let bed = p[b], n = Array(new(.nightstand).prefix(2))
      func at(_ i: Int, _ side: Double) -> Pose { Pose(side * (bed.w / 2 + 0.05 + p[i].w / 2), -bed.d / 2 + p[i].d / 2, 0) }
      if n.count == 2 { tie(b, n, [[at(n[0], -1), at(n[1], 1)]]) } else if let i = n.first { tie(b, n, [[at(i, -1)], [at(i, 1)]]) }
      if all(.sofa).isEmpty, let f = new(.bench, .ottoman).first { tie(b, [f], [[Pose(0, bed.d / 2 + 0.04 + p[f].d / 2, 0)]]) }
    }
    // Tables and their chairs.
    let tables = all(.diningTable)
    for (k, t) in tables.enumerated() {
      let seats = new(.chair), share = Array(seats.prefix(seats.count / (tables.count - k) + (seats.count % (tables.count - k) > 0 ? 1 : 0)))
      tie(t, share, seating(p[t], share.map { p[$0] }))
    }
    for t in all(.desk) {
      guard let c = (new(.officeChair) + (tables.isEmpty ? new(.chair) : [])).first else { break }
      let (x, y) = notch(p[t])
      tie(t, [c], [[Pose(x, y + p[c].d / 2 - 0.22, 2)]])
    }
    for t in all(.island) {
      let s = Array(new(.stool).prefix(max(1, Int(p[t].w / 0.55)))), n = Double(s.count)
      // Stools go on the far side from the work aisle.
      tie(t, s, [s.enumerated().map { k, i in Pose((Double(k) - (n - 1) / 2) * min(0.65, p[t].w / n), -(p[t].d / 2 + p[i].d / 2 - 0.15), 0) }])
    }
    if let t = all(.tvStand).first {
      let s = Array(new(.speaker).prefix(2)), x = { (i: Int) in p[t].w / 2 + 0.1 + p[i].w / 2 }
      if s.count == 2 { tie(t, s, [[Pose(-x(s[0]), 0, 0), Pose(x(s[1]), 0, 0)]]) } else if let i = s.first { tie(t, s, [[Pose(-x(i), 0, 0)], [Pose(x(i), 0, 0)]]) }
    }
    // Kitchen units stand in a row.
    let units = new(.fridge, .tallKitchen, .counter)
    if units.count > 1 {
      if splitKitchen {
        let cut = (units.count + 1) / 2, order = kitchenOrders(units, p)[0]
        for part in [Array(order.prefix(cut)), Array(order.dropFirst(cut))] where part.count > 1 { tie(part[0], Array(part.dropFirst()), runs([part], p)) }
      } else {
        let orders = kitchenOrders(units, p)
        tie(orders[0][0], Array(orders[0].dropFirst()), runs(orders, p))
      }
    }
    let tied = Set(groups.flatMap(\.children))
    // Anchors before the things that hang off them.
    return Structure(groups: groups, roots: p.indices.filter { p[$0].fixed == nil && !tied.contains($0) })
  }

  /// Middle of the open seat or desk edge, and how far forward it is. For an L-shape this is inside the notch.
  static func notch(_ p: Piece) -> (x: Double, y: Double) {
    guard p.parts.count > 1, let back = p.parts.filter({ $0.y0 < -p.d / 2 + 0.05 && $0.y1 < p.d / 2 - 0.2 }).max(by: { $0.w < $1.w }) else { return (0, p.d / 2) }
    let arms = p.parts.filter { $0.y1 > p.d / 2 - 0.1 }
    var lo = -p.w / 2, hi = p.w / 2
    for a in arms { if a.center.x > 0 { hi = min(hi, a.x0) } else { lo = max(lo, a.x1) } }
    return hi - lo > 0.6 ? ((lo + hi) / 2, p.parts.filter { $0.y1 < p.d / 2 - 0.1 }.map(\.y1).max() ?? back.y1) : (0, p.d / 2)
  }

  /// Seat positions round a table, tucked in by a third.
  static func seating(_ t: Piece, _ c: [Piece]) -> [[Pose]] {
    guard let s = c.first else { return [] }
    let n = c.count
    if abs(t.w - t.d) < 0.05 && t.parts.count == 1 && n != 1 && c.allSatisfy({ $0.w < 0.7 }) {
      let reach = t.d / 2 + s.d / 2 - s.d * 0.3
      let even = n == 2 || n == 4, step = 2 * Double.pi / Double(n)
      func ring(_ first: Double) -> [Pose] {
        (0..<n).map { k in
          let a = first + Double(k) * step, face = Geo.normalized(angle: a + .pi), q = Int((face / (.pi / 2)).rounded())
          return Pose(sin(a) * reach, cos(a) * reach, q & 3, face - Double(q) * .pi / 2)
        }
      }
      return even ? (n == 2 ? [ring(0), ring(.pi / 2)] : [ring(0)]) : [ring(0), ring(step / 2)]
    }
    // Sides: 0 front, 1 back, 2 left end, 3 right end.
    func fill(_ counts: [Int]) -> [Pose] {
      var out: [Pose] = [], i = 0
      for (side, m) in counts.enumerated() {
        let run = (0..<m).map { c[min(i + $0, n - 1)].w }, total = run.reduce(0, +), long = side < 2 ? t.w : t.d
        let space = m > 0 ? max(0.03, (long - total) / Double(m)) : 0
        var x = -(total + space * Double(m - 1)) / 2
        for k in 0..<m {
          let q = c[i], u = x + q.w / 2, v = (side < 2 ? t.d : t.w) / 2 + q.d / 2 - q.d * 0.3
          out.append(side == 0 ? Pose(u, v, 2) : side == 1 ? Pose(u, -v, 0) : side == 2 ? Pose(-v, u, 1) : Pose(v, u, 3))
          x += q.w + space; i += 1; _ = k
        }
      }
      return out
    }
    let wide = c.allSatisfy { $0.w < 0.7 }, perSide = max(1, Int(t.w / (wide ? 0.6 : s.w + 0.02)))
    var counts: [[Int]] = []
    for a in stride(from: min(n, perSide), through: 0, by: -1) {
      for b in 0...min(n - a, perSide) {
        let rest = n - a - b
        if rest > 2 || b > a { continue }
        if rest == 0 { counts.append([a, b, 0, 0]); if b == 0 { counts.append([0, a, 0, 0]) } }
        if rest == 1 { counts += [[a, b, 1, 0], [a, b, 0, 1]] }
        if rest == 2 && a == b { counts.append([a, b, 1, 1]) }
      }
    }
    // Balanced seating first; one-sided only helps in tight rooms.
    return counts.isEmpty ? [] : counts.sorted { abs($0[0] - $0[1]) < abs($1[0] - $1[1]) }.map(fill)
  }

  /// Cold things at one end, sink beside the dishwasher, worktop either side of the cooker.
  private static func kitchenOrders(_ u: [Int], _ p: [Piece]) -> [[Int]] {
    func pick(_ k: Piece.Unit) -> [Int] { u.filter { p[$0].unit == k } }
    let cold = pick(.cold), wet = pick(.wet), hot = pick(.hot), plain = pick(.plain)
    func at(_ i: Int) -> [Int] { i < plain.count ? [plain[i]] : [] }
    let rest = Array(plain.dropFirst(3))
    func row(_ parts: [Int]...) -> [Int] { parts.flatMap { $0 } }
    return [row(cold, at(1), wet, at(0), hot, at(2), rest), row(cold, at(1), hot, at(0), wet, at(2), rest), row(cold, wet, at(0), hot, at(1), at(2), rest),
            row(cold, Array(wet.prefix(1)), at(0), Array(wet.dropFirst()), hot, at(1), at(2), rest), row(cold, hot, at(0), wet, at(1), at(2), rest),
            row(cold, at(0), Array(wet.reversed()), at(1), hot, at(2), rest)]
  }

  /// Straight and L-shaped rows, given relative to the first unit of the first order.
  private static func runs(_ orders: [[Int]], _ p: [Piece]) -> [[Pose]] {
    let anchor = orders[0][0], kids = Array(orders[0].dropFirst())
    var out: [[Pose]] = []
    for o in orders {
      // An L turns at a plain cabinet, which fills the corner.
      var corners: [Int] = [o.count]
      if o.count > 2 { corners += (1..<(o.count - 1)).filter { p[o[$0]].unit == .plain } }
      for side in [1.0, -1.0] {
        for corner in corners {
          var at: [Int: Pose] = [:], x = 0.0, y = 0.0
          for (i, k) in o.enumerated() {
            let u = p[k]
            if i <= corner { at[k] = Pose(side * (x + u.w / 2), u.d / 2, 0); x += u.w; y = u.d + 0.02 }
            else { at[k] = Pose(side * (x - u.d / 2), y + u.w / 2, side > 0 ? 3 : 1); y += u.w }
          }
          guard let home = at[anchor] else { continue }
          out.append(kids.compactMap { k in at[k].map { home.relative($0) } })
        }
      }
    }
    return out.filter { $0.count == kids.count }
  }
}
