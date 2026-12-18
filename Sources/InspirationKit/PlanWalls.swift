import DesignCore
import Foundation

/// A straight wall on the straightened picture. `c` is the centreline position, `a..<b` its extent.
struct PlanWall {
  struct Gap {
    var from: Double, to: Double, kind: Opening.Kind, confidence: Double
    var hingeAtStart = true
    /// +1 when the door swings towards larger coordinates.
    var side = 1.0
  }
  var vertical: Bool, c: Double, a: Double, b: Double, t: Double
  var gaps: [Gap] = []
  var joinedA = false, joinedB = false
  var length: Double { b - a }
}

struct PlanRoom {
  var id: Int32, area: Double
  /// Inner wall faces.
  var x0: Double, y0: Double, x1: Double, y1: Double
}

/// Walls, openings and closed rooms found at one ink level and one minimum wall width.
struct WallFinder {
  var walls: [PlanWall] = []
  var rooms: [PlanRoom] = []
  /// Typical wall thickness.
  var T = 0.0
  private(set) var labels: [Int32] = [], gw = 0, gh = 0
  private static let cell = 3
  private let ink: Bitmap, soft: Bitmap
  let minWidth: Int

  /// `ink` holds the walls; `soft` also holds faint lines, used to tell doors and windows from gaps.
  init(ink: Bitmap, soft: Bitmap, minWidth k: Int, lineWidth: Int) {
    self.ink = ink; self.soft = soft; minWidth = k
    let mask = ink.opened(k), share = mask.inkShare
    // Walls never cover most of a page; a photograph or a tinted floor does.
    guard share > 0.0008, share < 0.4 else { return }
    let turned = mask.transposed(), thick = Self.thickness(mask, turned)
    let minRun = max(20, Int(1.5 * thick), Int(0.012 * Double(max(ink.w, ink.h))))
    var found = Self.bars(mask, minRun, vertical: false) + Self.bars(turned, minRun, vertical: true)
    guard found.count < 600 else { return }
    T = Self.weightedMedian(found)
    let low = max(0.25 * T, 1.5 * Double(lineWidth))
    found.removeAll { $0.t < low || $0.t > 2.8 * T || $0.length < 2 * $0.t }
    guard found.count > 2 else { return }
    T = Self.weightedMedian(found)
    let stubs = Self.stubs(mask, beside: found)
    walls = mergeCollinear(found, stubs)
    join(); closeEndGaps(); join()
    removeStrays()
    findRooms()
    nameOpenings()
  }

  /// Higher is a more convincing floor plan.
  var score: Double {
    let length = walls.reduce(0) { $0 + $1.length * ($1.joinedA && $1.joinedB ? 1 : 0.2) }
    let seen = walls.reduce(0) { $0 + $1.gaps.filter { $0.kind != .passage }.count }
    return length * (rooms.isEmpty ? 0.3 : 1 + 0.06 * Double(min(rooms.count, 8))) * (1 + 0.04 * Double(min(seen, 10)))
  }

  /// Share of wall length that is doors, windows and passages. Scribbles and photographs are mostly gaps.
  var openShare: Double {
    walls.reduce(0) { $0 + $1.gaps.reduce(0) { $0 + $1.to - $1.from } } / max(1, walls.reduce(0) { $0 + $1.length })
  }

  /// Share of walls running right beside another, closer than any room is wide.
  var crowding: Double {
    let close = walls.filter { w in
      walls.contains { $0.vertical == w.vertical && abs($0.c - w.c) > 0.5 && abs($0.c - w.c) < 4 * T && min($0.b, w.b) - max($0.a, w.a) > 0.5 * w.length }
    }
    return Double(close.count) / Double(max(1, walls.count))
  }

  /// Typical brightness along the centre of the walls, 0 black to 255 paper. Openings do not affect a median.
  func paleness(in g: GrayImage) -> Int {
    var v: [UInt8] = []
    for w in walls { for q in stride(from: max(0, w.a), to: w.b, by: 4) {
      let x = Int(w.vertical ? w.c : q), y = Int(w.vertical ? q : w.c)
      if x >= 0, y >= 0, x < g.w, y < g.h { v.append(g.p[y * g.w + x]) }
    } }
    return v.isEmpty ? 255 : Int(v.sorted()[v.count / 2])
  }

  // MARK: Bars

  /// Width that 90% of wall ink stays under.
  private static func thickness(_ m: Bitmap, _ turned: Bitmap) -> Double {
    let across = m.runLengths(of: 1), down = turned.runLengths(of: 1)
    var hist = [Int](repeating: 0, count: 400), n = 0
    for y in stride(from: 0, to: m.h, by: 2) { for x in stride(from: 0, to: m.w, by: 2) where m.p[y * m.w + x] == 1 {
      hist[min(399, Int(min(across[y * m.w + x], down[x * m.h + y])))] += 1; n += 1
    } }
    func percentile(_ f: Double) -> Double { var s = 0; for (i, v) in hist.enumerated() { s += v; if Double(s) >= f * Double(n) { return Double(i) } }; return 0 }
    return min(percentile(0.9), 3 * percentile(0.5))
  }

  /// Groups of long horizontal runs on neighbouring rows. Vertical bars come from the transposed mask.
  private static func bars(_ m: Bitmap, _ minRun: Int, vertical: Bool) -> [PlanWall] {
    struct Run { var y, x0, x1: Int }
    var runs: [Run] = [], parent: [Int] = [], above = 0..<0
    func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
    for y in 0..<m.h {
      let first = runs.count
      var x = 0
      while x < m.w {
        if m.p[y * m.w + x] == 0 { x += 1; continue }
        var e = x
        while e < m.w, m.p[y * m.w + e] == 1 { e += 1 }
        if e - x >= minRun {
          let n = runs.count
          runs.append(Run(y: y, x0: x, x1: e)); parent.append(n)
          for i in above where min(runs[i].x1, e) - max(runs[i].x0, x) > minRun / 2 { parent[root(i)] = root(n) }
        }
        x = e
      }
      above = first..<runs.count
    }
    let groups = Dictionary(grouping: runs.indices, by: root)
    return groups.keys.sorted().flatMap { key -> [PlanWall] in
      guard let g = groups[key] else { return [] }
      let x0 = g.map { runs[$0].x0 }.min() ?? 0, x1 = g.map { runs[$0].x1 }.max() ?? 0
      var count = [Int](repeating: 0, count: x1 - x0), sum = count
      for i in g { for x in runs[i].x0..<runs[i].x1 { count[x - x0] += 1; sum[x - x0] += runs[i].y } }
      var out: [PlanWall] = []
      /// Medians ignore a block or stub that touches the wall. Ends that are much thinner are a wall of their own.
      func fit(_ part: Range<Int>) {
        guard part.count >= minRun else { return }
        let t = Double(count[part].sorted()[part.count / 2])
        let centres = part.filter { count[$0] > 0 }.map { Double(sum[$0]) / Double(count[$0]) }.sorted()
        guard t > 0, !centres.isEmpty else { return }
        var lo = part.lowerBound, hi = part.upperBound
        while lo < hi, Double(count[lo]) < 0.55 * t { lo += 1 }
        while hi > lo, Double(count[hi - 1]) < 0.55 * t { hi -= 1 }
        out.append(PlanWall(vertical: vertical, c: centres[centres.count / 2] + 0.5, a: Double(x0 + lo), b: Double(x0 + hi), t: t))
        if lo > part.lowerBound { fit(part.lowerBound..<lo) }
        if hi < part.upperBound { fit(hi..<part.upperBound) }
      }
      fit(0..<count.count)
      return out
    }
  }

  /// Corner blocks and stubs too short to be walls by themselves, found by looking further along known walls.
  private static func stubs(_ m: Bitmap, beside walls: [PlanWall]) -> [PlanWall] {
    var out: [PlanWall] = []
    for w in walls where !out.contains(where: { $0.vertical == w.vertical && abs($0.c - w.c) < 3 }) {
      let line = walls.filter { $0.vertical == w.vertical && abs($0.c - w.c) < 3 }, band = Int(w.c - w.t * 0.4)...Int(w.c + w.t * 0.4)
      func solid(_ q: Int) -> Bool { band.allSatisfy { w.vertical ? m[$0, q] : m[q, $0] } }
      var q = 0
      let end = w.vertical ? m.h : m.w
      while q < end {
        guard solid(q) else { q += 1; continue }
        var e = q
        while e < end, solid(e) { e += 1 }
        let s = PlanWall(vertical: w.vertical, c: w.c, a: Double(q), b: Double(e), t: w.t)
        if s.length > 0.4 * w.t, !line.contains(where: { $0.a < s.b && $0.b > s.a }) { out.append(s) }
        q = e
      }
    }
    return out
  }

  private static func weightedMedian(_ w: [PlanWall]) -> Double {
    let s = w.sorted { $0.t < $1.t }, half = s.reduce(0) { $0 + $1.length } / 2
    var n = 0.0
    for x in s { n += x.length; if n >= half { return x.t } }
    return 0
  }

  // MARK: Openings

  /// Joins bars on the same line. The space between them becomes a door, window or passage.
  private func mergeCollinear(_ all: [PlanWall], _ stubs: [PlanWall]) -> [PlanWall] {
    /// A short piece counts beside a plain gap only when it sticks out of another wall.
    func anchored(_ s: PlanWall) -> Bool {
      all.contains { $0.vertical != s.vertical && $0.a <= s.c && $0.b >= s.c && $0.c > s.a - $0.t && $0.c < s.b + $0.t && s.length > 1.3 * $0.t }
    }
    var out: [PlanWall] = []
    for v in [false, true] {
      let pieces = all.filter { $0.vertical == v }.map { ($0, false) } + stubs.filter { $0.vertical == v }.map { ($0, true) }
      var left = pieces.sorted { ($0.0.a, $0.0.c) < ($1.0.a, $1.0.c) }
      while !left.isEmpty {
        var (cur, isStub) = left.removeFirst()
        var i = 0
        while i < left.count {
          let (n, nextIsStub) = left[i], gap = n.a - cur.b
          let between = cur.b + 0.5 * T..<max(cur.b + 0.5 * T, n.a - 0.5 * T)
          let blocked = all.contains { $0.vertical != v && between.contains($0.c) && $0.a <= cur.c && $0.b >= cur.c }
          guard abs(n.c - cur.c) < max(3, 0.4 * min(n.t, cur.t)), gap > -2, gap < 30 * T, !blocked else { i += 1; continue }
          if gap > 1.5 * min(n.t, cur.t) {
            if let g = classify(v, cur.c, min(n.t, cur.t), cur.b, n.a) {
              let limit = g.kind == .window ? 30.0 : g.kind == .door ? 16.0 : 10.0
              guard g.to - g.from < limit * T, g.kind != .passage || (!isStub || anchored(cur)) && (!nextIsStub || anchored(n)) else { i += 1; continue }
              // A single line across a room is more likely a worktop edge than a window.
              guard g.kind != .window || g.confidence > 0.8 || gap < 14 * T && (!isStub || anchored(cur)) && (!nextIsStub || anchored(n)) else { i += 1; continue }
              cur.gaps.append(g)
            }
          }
          let l0 = cur.length, l1 = n.length
          cur.c = (cur.c * l0 + n.c * l1) / (l0 + l1); cur.t = (cur.t * l0 + n.t * l1) / (l0 + l1)
          cur.b = n.b
          isStub = isStub && nextIsStub
          left.remove(at: i); i = 0
        }
        if !isStub { out.append(cur) }
      }
    }
    return out
  }

  /// Looks between two wall ends for the lines of a window or the quarter circle of a door. Nil when the space is solid wall.
  private func classify(_ v: Bool, _ c: Double, _ t: Double, _ from: Double, _ to: Double) -> PlanWall.Gap? {
    func ink(_ along: Double, _ across: Double) -> Bool { v ? soft[Int(across), Int(along)] : soft[Int(along), Int(across)] }
    /// Solid across the whole thickness, so still wall.
    func solid(_ q: Double) -> Bool { stride(from: c - t * 0.4, through: c + t * 0.4, by: 1).allSatisfy { v ? self.ink[Int($0), Int(q)] : self.ink[Int(q), Int($0)] } }
    var g0 = from, g1 = to
    while g0 < to - 4, solid(g0 + 3) { g0 += 1 }
    while g1 > g0 + 4, solid(g1 - 3) { g1 -= 1 }
    let gap = g1 - g0
    guard gap > 1.2 * t || gap > 0.9 * (to - from) else { return nil }

    // Share of the gap crossed by each line parallel to the wall.
    let margin = min(4, gap * 0.1)
    var lines = 0, best = 0.0, previous = false
    for z in stride(from: c - t / 2 - 2, through: c + t / 2 + 2, by: 1) {
      var hit = 0, n = 0
      for q in stride(from: g0 + margin, to: g1 - margin, by: 1) { n += 1; if ink(q, z) || ink(q, z + 1) { hit += 1 } }
      let f = Double(hit) / Double(max(1, n))
      best = max(best, f)
      if f > 0.85, !previous { lines += 1 }
      previous = f > 0.85
    }

    func arc(_ hinge: Double, _ dir: Double, _ side: Double, _ radius: Double) -> Double {
      let reach = max(3, 0.035 * radius)
      var top = 0.0
      for base in [0, t / 2, -t / 2] {
        var hit = 0, n = 0
        for a in stride(from: 10.0, through: 80, by: 2) {
          n += 1
          let ca = cos(a * .pi / 180), sa = sin(a * .pi / 180)
          for r in stride(from: radius - reach, through: radius + reach, by: 1) where ink(hinge + dir * r * ca, c + side * (base + r * sa)) { hit += 1; break }
        }
        top = max(top, Double(hit) / Double(n))
      }
      return top
    }
    /// Share of the open door leaf that is drawn.
    func leaf(_ hinge: Double, _ side: Double, _ length: Double) -> Double {
      (-4...4).map { d in
        var hit = 0, n = 0
        for r in stride(from: t / 2 + 2, to: length * 0.9, by: 1) { n += 1; if ink(hinge + Double(d), c + side * r) || ink(hinge + Double(d) + 1, c + side * r) { hit += 1 } }
        return Double(hit) / Double(max(1, n))
      }.max() ?? 0
    }
    var door = (score: 0.0, start: true, side: 1.0)
    // Nothing wider than a fifth of the page is a door.
    for side in [1.0, -1.0] where gap < 0.2 * Double(min(soft.w, soft.h)) {
      for start in [true, false] {
        var s = arc(start ? g0 : g1, start ? 1 : -1, side, gap)
        // Busy furniture can imitate a curve, but seldom a curve with a leaf.
        if s < 0.93, s > 0.6, leaf(start ? g0 : g1, side, gap) < 0.7 { s = 0 }
        if s > door.score { door = (s, start, side) }
      }
      let pair = min(arc(g0, 1, side, gap / 2), arc(g1, -1, side, gap / 2))
      if pair > door.score { door = (pair, true, side) }
    }
    if door.score > (best > 0.8 ? 0.88 : 0.72) {
      return .init(from: g0, to: g1, kind: .door, confidence: min(0.95, door.score), hingeAtStart: door.start, side: door.side)
    }
    if best > 0.8 { return .init(from: g0, to: g1, kind: .window, confidence: lines > 1 ? 0.9 : 0.55) }
    return .init(from: g0, to: g1, kind: .passage, confidence: 0.45)
  }

  /// A window line inside the home is far more likely to be a sliding door.
  private mutating func nameOpenings() {
    for i in walls.indices { for j in walls[i].gaps.indices where walls[i].gaps[j].kind == .window {
      let g = walls[i].gaps[j], m = (g.from + g.to) / 2, d = walls[i].t / 2 + 8
      let sides = [-d, d].map { walls[i].vertical ? room(at: walls[i].c + $0, m) : room(at: m, walls[i].c + $0) }
      if let a = sides[0], let b = sides[1], a != b { walls[i].gaps[j].kind = .slidingDoor; walls[i].gaps[j].confidence = min(0.6, g.confidence) }
    } }
  }

  // MARK: Joining

  private func reaches(_ p: PlanWall, _ c: Double) -> Bool { c > p.a - max(0.6 * T, p.t * 0.6) && c < p.b + max(0.6 * T, p.t * 0.6) }
  private func touching(_ s: PlanWall, _ p: PlanWall) -> Bool { s.vertical != p.vertical && reaches(p, s.c) && reaches(s, p.c) }

  /// Moves wall ends onto the centreline of the wall they meet.
  private mutating func join() {
    for i in walls.indices {
      func target(_ end: Double) -> Double? {
        walls.filter { $0.vertical != walls[i].vertical && reaches($0, walls[i].c) && abs($0.c - end) < $0.t / 2 + max(5, 0.8 * T) }
          .map(\.c).min { abs($0 - end) < abs($1 - end) }
      }
      let a = target(walls[i].a), b = target(walls[i].b)
      if let a, b == nil || a < b! { walls[i].a = a }
      if let b, a == nil || a! < b { walls[i].b = b }
      walls[i].joinedA = a != nil; walls[i].joinedB = b != nil
    }
  }

  /// A door or window right beside a corner leaves only one wall end. Extends it when the opening is clearly drawn.
  private mutating func closeEndGaps() {
    for i in walls.indices { for atEnd in [false, true] {
      let w = walls[i], dir = atEnd ? 1.0 : -1.0
      var end = atEnd ? w.b : w.a
      // Past a wall it already meets, start from that wall's far face.
      if atEnd ? w.joinedB : w.joinedA, let p = walls.first(where: { $0.vertical != w.vertical && $0.c == end && reaches($0, w.c) }) { end += dir * (p.t / 2 + 1) }
      let ahead = walls.filter { $0.vertical != w.vertical && $0.a <= w.c + T && $0.b >= w.c - T && ($0.c - end) * dir > 0 }
      guard let p = ahead.min(by: { abs($0.c - end) < abs($1.c - end) }) else { continue }
      let face = p.c - dir * p.t / 2, gap = (face - end) * dir
      guard gap > 1.5 * w.t, gap < 25 * T else { continue }
      guard let g = classify(w.vertical, w.c, w.t, min(end, face), max(end, face)), g.to - g.from > w.t, g.kind == .window ? g.confidence > 0.8 : g.kind == .door && gap < 16 * T else { continue }
      walls[i].gaps.append(g)
      if atEnd { walls[i].b = p.c } else { walls[i].a = p.c }
    } }
  }

  /// Drops door leaves, short stubs and groups that are not part of the home: lettering, scale bars, page borders.
  private mutating func removeStrays() {
    let doors = walls.flatMap { w in w.gaps.filter { $0.kind == .door }.map { (w, $0) } }
    walls.removeAll { s in
      !(s.joinedA && s.joinedB) && doors.contains { w, g in
        guard w.vertical != s.vertical, abs(s.length - (g.to - g.from)) < 0.35 * (g.to - g.from) else { return false }
        let near = min(abs(s.a - w.c), abs(s.b - w.c)) < w.t + T
        return near && min(abs(s.c - g.from), abs(s.c - g.to)) < 1.2 * T
      }
    }
    walls.removeAll { !$0.joinedA && !$0.joinedB && $0.length < 8 * T || !($0.joinedA && $0.joinedB) && $0.length < 3 * $0.t }

    var group = Array(walls.indices)
    func root(_ i: Int) -> Int { var i = i; while group[i] != i { i = group[i] }; return i }
    for i in walls.indices { for j in walls.indices where j > i && touching(walls[i], walls[j]) { group[root(j)] = root(i) } }
    let parts = Dictionary(grouping: walls.indices, by: root).values.map { ids -> (ids: [Int], length: Double, box: (Double, Double, Double, Double)) in
      let xs = ids.flatMap { walls[$0].vertical ? [walls[$0].c] : [walls[$0].a, walls[$0].b] }, ys = ids.flatMap { walls[$0].vertical ? [walls[$0].a, walls[$0].b] : [walls[$0].c] }
      return (ids, ids.reduce(0) { $0 + walls[$1].length }, (xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0))
    }
    let solid = parts.filter { p in
      p.ids.count > 2 && !(p.ids.count <= 4 && parts.contains { q in
        q.ids.count > 4 && q.box.0 > p.box.0 && q.box.1 > p.box.1 && q.box.2 < p.box.2 && q.box.3 < p.box.3
      })
    }
    let longest = solid.map(\.length).max() ?? 0
    let keep = Set(solid.filter { $0.length > 0.2 * longest }.flatMap(\.ids))
    walls = walls.indices.filter(keep.contains).map { walls[$0] }
  }

  // MARK: Rooms

  func room(at x: Double, _ y: Double) -> Int32? {
    let gx = Int(x) / Self.cell, gy = Int(y) / Self.cell
    guard x >= 0, y >= 0, gx < gw, gy < gh else { return nil }
    let id = labels[gy * gw + gx]
    return rooms.contains { $0.id == id } ? id : nil
  }

  /// Flood fills the space between walls with every opening closed. Areas reaching the page edge are outside.
  private mutating func findRooms() {
    let cell = Self.cell
    gw = soft.w / cell + 1; gh = soft.h / cell + 1
    labels = [Int32](repeating: 0, count: gw * gh)
    guard !walls.isEmpty else { return }
    for w in walls {
      let r = max(w.t / 2, Double(cell)), along = (max(0, Int(w.a - r) / cell), Int(w.b + r) / cell), across = (max(0, Int(w.c - r) / cell), Int(w.c + r) / cell)
      let (x, y) = w.vertical ? (across, along) : (along, across)
      guard x.0 < gw, y.0 < gh else { continue }
      for j in y.0...max(y.0, min(gh - 1, y.1)) { for i in x.0...max(x.0, min(gw - 1, x.1)) { labels[j * gw + i] = -1 } }
    }
    var id: Int32 = 0
    for start in labels.indices where labels[start] == 0 {
      id += 1; labels[start] = id
      var stack = [start], n = 0, box = (gw, gh, 0, 0)
      while let q = stack.popLast() {
        let x = q % gw, y = q / gw
        n += 1; box = (min(box.0, x), min(box.1, y), max(box.2, x), max(box.3, y))
        if x > 0, labels[q - 1] == 0 { labels[q - 1] = id; stack.append(q - 1) }
        if x < gw - 1, labels[q + 1] == 0 { labels[q + 1] = id; stack.append(q + 1) }
        if y > 0, labels[q - gw] == 0 { labels[q - gw] = id; stack.append(q - gw) }
        if y < gh - 1, labels[q + gw] == 0 { labels[q + gw] = id; stack.append(q + gw) }
      }
      let area = Double(n * cell * cell)
      guard box.0 > 0, box.1 > 0, box.2 < gw - 1, box.3 < gh - 1, area > 25 * T * T else { continue }
      let (cx0, cy0, cx1, cy1) = (box.0 * cell, box.1 * cell, (box.2 + 1) * cell, (box.3 + 1) * cell)
      rooms.append(PlanRoom(id: id, area: area, x0: face(cx0, vertical: true, 1), y0: face(cy0, vertical: false, 1),
                            x1: face(cx1, vertical: true, -1), y1: face(cy1, vertical: false, -1)))
    }
  }

  /// The grid is coarse, so room edges are read from the nearest wall face.
  private func face(_ p: Int, vertical: Bool, _ sign: Double) -> Double {
    let faces = walls.filter { $0.vertical == vertical }.map { $0.c + sign * $0.t / 2 }
    guard let best = faces.min(by: { abs($0 - Double(p)) < abs($1 - Double(p)) }), abs(best - Double(p)) < Double(4 * Self.cell) else { return Double(p) }
    return best
  }

  func confidence(_ w: PlanWall) -> Double {
    let middle = (w.a + w.b) / 2, d = w.t / 2 + 8
    let enclosed = [-d, d].contains { (w.vertical ? room(at: w.c + $0, middle) : room(at: middle, w.c + $0)) != nil }
    return 0.3 + (w.joinedA ? 0.2 : 0) + (w.joinedB ? 0.2 : 0) + (enclosed ? 0.25 : 0)
  }
}
