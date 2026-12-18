import DesignCore
import Foundation
import simd

/// One frame of a drag. Follows docs/research/02-sims-build-mode.md, sections 5.2 to 5.6.
struct Drag {
  let q: DragQuery, geo: PlanGeometry, items: [PlacedItem]
  var item: PlacedItem
  var guides: [SnapGuide] = []
  private let role: Role
  private let activeKeys: Set<String>

  /// "The centre moves along `u` until dot(u, centre) == c."
  struct Snap { var kind: SnapGuide.Kind, u: Vec2, c: Double, radius: Double, rank: Double, key: String, from: Vec2, to: Vec2 }

  init(q: DragQuery, geo: PlanGeometry, items: [PlacedItem]) {
    self.q = q; self.geo = geo; item = q.item; role = q.item.asset.role
    self.items = items.filter { $0.id != q.item.id }; activeKeys = Set(q.active.map(\.key))
  }

  mutating func run(_ shape: ShapeProvider) -> DragResult {
    let a = item.asset, isTV = role == .tv
    item.parent = nil
    if a.support == .wall && !(isTV && q.wall == nil && q.surfaceItem != nil) { onWall() }
    else if a.support == .ceiling { onCeiling() }
    else if !((a.support == .surface || isTV) && onSurface(shape)) { onFloor() }
    item.position = (item.position * 1000).rounded(.toNearestOrAwayFromZero) / 1000
    item.elevation = (item.elevation * 1000).rounded() / 1000
    item.rotation = Geo.normalized(angle: (item.rotation * 1800 / .pi).rounded() / 1800 * .pi)
    let checker = IssueChecker(geo: geo, items: [item] + items, shape: shape)
    return DragResult(item: item, guides: guides, distances: distances(), issues: (checker.pairs(0, with: 1..<(items.count + 1)) + checker.single(0)).sorted { $0.severity > $1.severity })
  }

  // MARK: Floor and rugs

  private mutating func onFloor() {
    item.elevation = 0
    let room = chooseRoom()
    var p = q.target
    if let room, !Geo.contains(room.poly, p) { p = distance(p, toPolygon: room.poly).1 }
    if q.snapping && q.autoRotate && item.asset.backToWall { faceRoom(p, room) }
    p = pushOut(p, room)
    if q.snapping || q.grid != nil { p = snap(p, floorSnaps(p, room), room) }
    item.position = p
  }

  /// The room the item stays in. Walls hold it until the pointer is 50 cm past them.
  private func chooseRoom() -> PlanGeometry.RoomShape? {
    let now = geo.room(at: q.target), before = geo.room(at: q.item.position)
    if let before, before.room.id != now?.room.id, distance(q.target, toPolygon: before.poly).0 < 0.5 { return before }
    if let now { return now }
    let near = geo.rooms.map { (distance(q.target, toPolygon: $0.poly).0, $0) }.min { $0.0 < $1.0 }
    return near.flatMap { $0.0 < 0.5 ? $0.1 : nil }
  }
  /// The side of a wall the room is on, if the wall bounds it on one side only.
  private func inner(_ w: PlanGeometry.WallBox, _ room: PlanGeometry.RoomShape?) -> WallSide? {
    guard let room else { return nil }
    let m = (w.seg.a + w.seg.b) / 2, d = w.seg.thickness / 2 + 0.03
    let a = Geo.contains(room.poly, m + w.seg.normal(.a) * d), b = Geo.contains(room.poly, m + w.seg.normal(.b) * d)
    return a == b ? nil : a ? .a : .b
  }

  private mutating func faceRoom(_ p: Vec2, _ room: PlanGeometry.RoomShape?) {
    let hd = item.asset.size.z / 2
    var best: (Double, Double)?
    for w in geo.walls {
      let c = Geo.closest(on: w.seg.a, w.seg.b, to: p)
      guard c.t > 0.001, c.t < 0.999, inner(w, room) != nil || room == nil || Geo.contains(room!.poly, c.point + (p - c.point) * 0.5) else { continue }
      let n = w.seg.normal(inner(w, room) ?? w.seg.side(of: p)), angle = Geo.angle(facing: n)
      let held = cos(angle - item.rotation) > 0.999
      let d = simd_dot(p - c.point, n) - w.seg.thickness / 2
      guard d < max(0.4, hd + 0.15) + (held ? 0.12 : 0) else { continue }
      let score = d - (held ? 0.1 : 0)
      if best.map({ score < $0.0 }) ?? true { best = (score, angle) }
    }
    if let best { item.rotation = best.1 }
  }

  private func foot(_ p: Vec2) -> Footprint { var i = item; i.position = p; return i.footprint }

  /// Slides the footprint out of walls, one wall at a time, staying in the room.
  private func pushOut(_ start: Vec2, _ room: PlanGeometry.RoomShape?) -> Vec2 {
    var p = start
    let near = geo.walls.filter { simd_distance($0.foot.center, p) < $0.foot.radius + foot(p).radius + 1 }
    for _ in 0..<12 {
      let f = foot(p)
      var deepest = (1e-7, Vec2.zero)
      for w in near where w.foot.penetration(f) > 1e-7 {
        let side = inner(w, room) ?? w.seg.side(of: p), n = w.seg.normal(side), d = w.seg.direction, along = simd_dot(p - w.foot.center, d)
        let out = n * (w.foot.half.y + f.extent(n) - simd_dot(p - w.foot.center, n))
        let round = d * ((along < 0 ? -1 : 1) * (w.foot.half.x + f.extent(d)) - along)
        // Going round a wall's end is right only at free ends and inside corners.
        let move = simd_length(round) < simd_length(out) && (room.map { Geo.contains($0.poly, p + round) } ?? true) ? round : out
        if simd_length(move) > deepest.0 { deepest = (simd_length(move), move) }
      }
      if deepest.1 == .zero { break }
      p += deepest.1
    }
    return p
  }

  // MARK: Snapping

  private func radius(_ points: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, points * q.metresPerPoint)) }

  /// Best candidate, then the best one on an independent axis.
  private mutating func snap(_ p: Vec2, _ all: [Snap], _ room: PlanGeometry.RoomShape?) -> Vec2 {
    func score(_ s: Snap) -> Double? {
      let held = activeKeys.contains(s.key), r = s.radius * (held ? 1.5 : 1), d = abs(simd_dot(s.u, p) - s.c)
      return d <= r ? d / r + 0.1 * s.rank - (held ? 0.05 : 0) : nil
    }
    let ranked = all.compactMap { s in score(s).map { (s, $0) } }.sorted { ($0.1, $0.0.key) < ($1.1, $1.0.key) }.map(\.0)
    var chosen: [Snap] = []
    if let a = ranked.first { chosen = [a]; if let b = ranked.first(where: { abs(simd_dot($0.u, a.u)) < 0.5 }) { chosen.append(b) } }
    if let g = q.grid, g > 0, chosen.count < 2, let room {
      let e = room.poly.indices.map { (room.poly[$0], room.poly[($0 + 1) % room.poly.count]) }.max { simd_distance($0.0, $0.1) < simd_distance($1.0, $1.1) }
      if let e {
        let u = simd_normalize(e.1 - e.0)
        for axis in [u, Vec2(-u.y, u.x)] where chosen.count < 2 && chosen.allSatisfy({ abs(simd_dot($0.u, axis)) < 0.5 }) {
          let o = simd_dot(e.0, axis)
          chosen.append(Snap(kind: .grid, u: axis, c: o + ((simd_dot(p, axis) - o) / g).rounded() * g, radius: g, rank: 7, key: "grid:\(chosen.count)", from: p, to: p))
        }
      }
    }
    var r = p
    if chosen.count == 1 { r += chosen[0].u * (chosen[0].c - simd_dot(chosen[0].u, p)) }
    if chosen.count == 2 {
      let (a, b) = (chosen[0], chosen[1]), det = Geo.cross(a.u, b.u)
      r = Vec2(a.c * b.u.y - b.c * a.u.y, a.u.x * b.c - b.u.x * a.c) / det
    }
    r = pushOut(r, room)
    let walls = chosen.filter { $0.kind == .wall }.count
    for s in chosen where abs(simd_dot(s.u, r) - s.c) < 0.002 && s.kind != .grid {
      let shift = r - s.u * simd_dot(r - s.from, s.u) - s.from
      let slides = s.kind == .wall
      guides.append(SnapGuide(kind: slides && walls == 2 ? .corner : s.kind, from: slides ? s.from + shift - (s.to - s.from) / 2 : s.from, to: slides ? s.from + shift + (s.to - s.from) / 2 : s.to, key: s.key))
    }
    return r
  }

  private func floorSnaps(_ p: Vec2, _ room: PlanGeometry.RoomShape?) -> [Snap] {
    guard q.snapping else { return [] }
    let f = foot(p), ax = f.axes, calm = q.pointerSpeed <= 1200, isRug = role == .rug
    let rWall = radius(12, 0.03, 0.15), rCorner = radius(14, 0.03, 0.18), rEdge = radius(10, 0.02, 0.10), rAlign = radius(8, 0.02, 0.08), rGap = radius(6, 0.02, 0.05)
    var out: [Snap] = []
    func square(_ u: Vec2) -> Bool { max(abs(simd_dot(u, ax.right)), abs(simd_dot(u, ax.front))) > 0.99985 }

    // 1 and 2: walls, and corners as two walls at once.
    var wallSnaps: [Snap] = []
    for w in geo.walls {
      let side = inner(w, room) ?? w.seg.side(of: p), n = w.seg.normal(side), d = w.seg.direction, e = f.extent(n), along = simd_dot(p - w.foot.center, d)
      guard square(n), abs(along) < w.foot.half.x + f.extent(d) - 0.02, simd_dot(p - w.seg.a, n) > 0 else { continue }
      let c = simd_dot(w.seg.a, n) + w.seg.thickness / 2 + e, at = p - n * e
      wallSnaps.append(Snap(kind: .wall, u: n, c: c, radius: rWall, rank: 0, key: "wall:\(w.seg.id)", from: at, to: at + d * f.extent(d) * 2))
    }
    for i in wallSnaps.indices where wallSnaps.contains(where: { abs(simd_dot($0.u, wallSnaps[i].u)) < 0.5 && abs(simd_dot($0.u, p) - $0.c) < rCorner }) { wallSnaps[i].radius = rCorner }
    out += wallSnaps

    // 4: middle of a wall or window the item stands against.
    if calm {
      for w in geo.walls {
        let side = inner(w, room) ?? w.seg.side(of: p), n = w.seg.normal(side), d = w.seg.direction
        let gap = simd_dot(p - w.seg.a, n) - w.seg.thickness / 2 - f.extent(n)
        guard square(n), gap > -0.05, gap < 0.5, let face = geo.face(w.seg.id, side) else { continue }
        let s = simd_dot(p - face.origin, face.dir)
        let spots = geo.free(face, depth: 0.05, y0: 0, y1: 0.05).filter { $0.contains(s) }.map { ("mid", ($0.lowerBound + $0.upperBound) / 2) }
          + geo.openings(face).filter { $0.opening.kind == .window }.map { ("window:\($0.opening.id)", $0.at) }
        for (name, at) in spots {
          let m = face.origin + face.dir * at
          out.append(Snap(kind: .center, u: d, c: simd_dot(m, d), radius: rAlign, rank: 3, key: "center:\(w.seg.id):\(name)", from: m + n * face.offset, to: m + n * (face.offset + gap + 2 * f.extent(n) + 0.3)))
        }
      }
    }

    let peers = items.filter { $0.asset.support == .floor && simd_distance($0.position, p) < 3 + f.radius && (room == nil || Geo.contains(room!.poly, $0.position)) }
    // Neighbours in the same row, per axis, for equal spacing.
    var rows: [[(lo: Double, hi: Double, item: PlacedItem)]] = [[], []]
    for o in peers {
      let of = o.footprint, oax = of.axes, r = o.asset.role
      guard abs(simd_dot(oax.right, ax.right)) > 0.99985 || abs(simd_dot(oax.right, ax.front)) > 0.99985 else { continue }
      for (k, u) in [oax.right, oax.front].enumerated() {
        let v = k == 0 ? oax.front : oax.right, e = f.extent(u), oe = of.extent(u), oc = simd_dot(of.center, u), off = simd_dot(p - of.center, v), reach = f.extent(v) + of.extent(v)
        let mine = simd_dot(p, u)
        if isRug {
          if calm && r != .chair { out.append(Snap(kind: .center, u: u, c: oc, radius: rAlign, rank: 3, key: "center:\(o.id):\(k)", from: of.center, to: p)) }
          continue
        }
        // 3: side by side.
        if abs(off) < reach - 0.02 {
          let s: Double = mine < oc ? -1 : 1, c = oc + s * (oe + e), m = of.center + u * s * oe
          out.append(Snap(kind: .edge, u: u, c: c, radius: rEdge, rank: 2, key: "edge:\(o.id):\(k):\(s)", from: m - v * of.extent(v), to: m + v * of.extent(v)))
          if abs(simd_dot(u, ax.right)) > 0.5 { rows[0].append((oc - oe, oc + oe, o)) } else { rows[1].append((oc - oe, oc + oe, o)) }
        }
        guard calm else { continue }
        // 4: centred on what it faces. 5: lined up with it.
        let faces = k == 0 && abs(off) < 3 + reach && (simd_dot(p - of.center, oax.front) > 0 || simd_dot(of.center - p, ax.front) > 0)
        let line = { (c: Double) in (of.center + u * (c - oc), p + u * (c - mine)) }
        out.append(Snap(kind: faces ? .center : .align, u: u, c: oc, radius: rAlign, rank: faces ? 3 : 4, key: "center:\(o.id):\(k)", from: line(oc).0, to: line(oc).1))
        for s in [-1.0, 1] {
          let edge = oc + s * oe
          out.append(Snap(kind: .align, u: u, c: edge - s * e, radius: rAlign, rank: 4, key: "align:\(o.id):\(k):\(s)", from: line(edge).0, to: line(edge).1))
        }
        // 7: a comfortable reach from sofa to coffee table.
        let pair = (role == .coffeeTable && r == .sofa && k == 1 && simd_dot(p - of.center, oax.front) > 0) || (role == .sofa && r == .coffeeTable && abs(simd_dot(u, ax.front)) > 0.5)
        if pair && abs(off) < reach {
          let s: Double = mine < oc ? -1 : 1, c = oc + s * (oe + e + 0.45)
          out.append(Snap(kind: .gap, u: u, c: c, radius: rGap, rank: 6, key: "gap:\(o.id)", from: of.center + u * s * oe, to: of.center + u * s * (oe + 0.45)))
        }
      }
    }
    // 6: equal spacing.
    if calm && !isRug {
      for (k, u) in [ax.right, ax.front].enumerated() {
        let e = f.extent(u), mine = simd_dot(p, u)
        let row = rows[k].map { r -> (lo: Double, hi: Double, item: PlacedItem) in let c = simd_dot(r.item.position, u), h = (r.hi - r.lo) / 2; return (c - h, c + h, r.item) }.sorted { ($0.lo, $0.item.id.uuidString) < ($1.lo, $1.item.id.uuidString) }
        let left = row.filter { ($0.lo + $0.hi) / 2 < mine }, right = row.filter { ($0.lo + $0.hi) / 2 >= mine }
        func add(_ c: Double, _ key: String, _ a: PlacedItem, _ b: PlacedItem) { out.append(Snap(kind: .spacing, u: u, c: c, radius: rAlign, rank: 5, key: "space:\(k):\(key)", from: a.position, to: b.position)) }
        if let l = left.last, let r = right.first, r.lo - l.hi > 2 * e { add((l.hi + r.lo) / 2, "mid:\(l.item.id)", l.item, r.item) }
        if left.count > 1 { let b = left[left.count - 1], a = left[left.count - 2], g = b.lo - a.hi; if g > 0.02 && g < 2 { add(b.hi + g + e, "after:\(b.item.id)", a.item, b.item) } }
        if right.count > 1 { let a = right[0], b = right[1], g = b.lo - a.hi; if g > 0.02 && g < 2 { add(a.lo - g - e, "before:\(a.item.id)", a.item, b.item) } }
      }
    }
    return out
  }

  // MARK: On furniture

  private mutating func onSurface(_ shape: ShapeProvider) -> Bool {
    guard let id = q.surfaceItem, let host = items.first(where: { $0.id == id }), host.asset.role != .rug else { return false }
    var depth = 0, up = host.parent
    while let u = up, depth < 4 { depth += 1; up = items.first { $0.id == u }?.parent }
    guard depth < 4 else { return false }
    let s = shape(host.asset), p = Geo.rotate(q.target - host.position, -host.rotation)
    var top: LocalBox?
    for t in s.surfaces where p.x > t.min.x - 0.05 && p.x < t.max.x + 0.05 && p.y > t.min.z - 0.05 && p.y < t.max.z + 0.05 {
      let better = q.elevation.map { e in top.map { abs(host.elevation + t.max.y - e) < abs(host.elevation + $0.max.y - e) } ?? true } ?? (t.max.y > top?.max.y ?? -1)
      if better { top = t }
    }
    guard let top else { return false }
    if q.autoRotate && q.snapping && q.item.parent != id { item.rotation = host.rotation }
    let f = Footprint(center: p, half: [item.asset.size.x / 2, item.asset.size.z / 2], rotation: item.rotation - host.rotation)
    let e = Vec2(f.extent([1, 0]), f.extent([0, 1])), lo = Vec2(top.min.x, top.min.z), hi = Vec2(top.max.x, top.max.z), mid = (lo + hi) / 2
    var r = p
    for k in 0..<2 {
      let span = hi[k] - lo[k]
      // Keep it on the top; something larger than the top sits centred and must still be 60% supported.
      r[k] = span >= 2 * e[k] ? min(hi[k] - e[k], max(lo[k] + e[k], p[k])) : mid[k]
      if q.snapping && span > 2 * e[k], abs(r[k] - mid[k]) < radius(8, 0.02, 0.08) * (activeKeys.contains("on:\(id):\(k)") ? 1.5 : 1) {
        r[k] = mid[k]
        var a = mid, b = mid; a[1 - k] = lo[1 - k]; b[1 - k] = hi[1 - k]
        guides.append(SnapGuide(kind: .center, from: host.position + Geo.rotate(a, host.rotation), to: host.position + Geo.rotate(b, host.rotation), key: "on:\(id):\(k)"))
      }
    }
    let held = simd_min(hi, r + e) - simd_max(lo, r - e)
    guard held.x > 0, held.y > 0, held.x * held.y >= 0.6 * 4 * e.x * e.y else { guides = []; return false }
    item.position = host.position + Geo.rotate(r, host.rotation)
    item.elevation = host.elevation + top.max.y
    item.parent = id
    return true
  }

  // MARK: On walls

  private mutating func onWall() {
    let a = item.asset
    guard let w = q.wall ?? geo.nearestFace(to: q.target), let face = geo.face(w.id, w.side) else {
      item.position = q.target; item.elevation = q.elevation ?? item.elevation; return
    }
    let half = a.size.x / 2, n = face.normal
    item.rotation = Geo.angle(facing: n)
    let y = wallHeight(face, at: simd_dot(q.target - face.origin, face.dir))
    item.elevation = y
    let curtains = role == .curtains
    let free = geo.free(face, depth: a.size.z, y0: y, y1: y + a.size.y, ignoringWindows: curtains).map { ($0.lowerBound + 0.02)...max($0.lowerBound + 0.02, $0.upperBound - 0.02) }
    var s = simd_dot(q.target - face.origin, face.dir)
    if q.snapping {
      var c: [(at: Double, rank: Double, key: String, kind: SnapGuide.Kind)] = []
      for (o, at) in geo.openings(face) where o.kind == .window { c.append((at, curtains ? 0 : 3, "center:\(o.id)", .center)) }
      for r in free where r.contains(s) { c.append(((r.lowerBound + r.upperBound) / 2, 3, "mid:\(w.id)", .center)) }
      for o in items where simd_distance(o.position, q.target) < 4 + o.footprint.radius {
        let rel = o.position - face.origin, at = simd_dot(rel, face.dir), gap = simd_dot(rel, n) - face.offset - o.footprint.extent(n)
        guard gap > -0.05, gap < 0.5 else { continue }
        if o.asset.support == .floor { c.append((at, 3, "center:\(o.id)", .center)) }
        else if o.asset.support == .wall {
          let e = o.asset.size.x / 2 + half
          c += [(at, 4, "align:\(o.id)", .align), (at - e - 0.05, 2, "frame:\(o.id):-1", .gap), (at + e + 0.05, 2, "frame:\(o.id):1", .gap)]
        }
      }
      let best = c.compactMap { k -> (Double, Int)? in
        let i = c.firstIndex { $0.key == k.key }!, held = activeKeys.contains(k.key), r = (curtains && k.rank == 0 ? 0.4 : radius(8, 0.02, 0.08)) * (held ? 1.5 : 1), d = abs(k.at - s)
        return d <= r ? (d / r + 0.1 * k.rank - (held ? 0.05 : 0), i) : nil
      }.min { $0 < $1 }
      if let b = best {
        s = c[b.1].at
        let m = face.origin + face.dir * s + n * face.offset
        guides.append(SnapGuide(kind: c[b.1].kind, from: m, to: m + n * 0.6, key: c[b.1].key))
      }
    }
    // Nearest stretch of wall that has room for it.
    let fits = free.filter { $0.upperBound - $0.lowerBound >= 2 * half - 1e-9 }.map { min($0.upperBound - half, max($0.lowerBound + half, s)) }
    let wanted = s
    s = fits.min { abs($0 - wanted) < abs($1 - wanted) } ?? min(face.length - half, max(half, s))
    if abs(s - wanted) > 0.002 { guides.removeAll { $0.kind != .align || $0.from != $0.to } }
    item.position = face.origin + face.dir * s + n * (face.offset + 0.002 + a.size.z / 2)
  }

  /// Art hangs with its centre at eye level, or a hand's width above the furniture below.
  private mutating func wallHeight(_ face: PlanGeometry.Face, at s: Double) -> Double {
    let h = item.asset.size.y, limit = max(0, face.height - h)
    var y = q.elevation ?? item.elevation
    guard q.snapping, role != .curtains, q.elevation != nil else { return min(limit, max(0, y)) }
    var c: [(Double, String)] = [(item.asset.category == .decor ? 1.45 - h / 2 : item.asset.mountHeight, "height:eye")]
    for o in items {
      let rel = o.position - face.origin, at = simd_dot(rel, face.dir), gap = simd_dot(rel, face.normal) - face.offset - o.footprint.extent(face.normal)
      guard gap > -0.05, gap < 0.5, abs(at - s) < 3 else { continue }
      if o.asset.support == .wall { c += [(o.elevation + o.asset.size.y / 2 - h / 2, "height:c:\(o.id)"), (o.elevation + o.asset.size.y - h, "height:t:\(o.id)")] }
      else if o.asset.support == .floor, abs(at - s) < o.footprint.extent(face.dir) { c.append((o.elevation + o.asset.size.y + 0.2, "height:above:\(o.id)")) }
    }
    let wanted = y
    if let b = c.filter({ abs($0.0 - wanted) < radius(8, 0.02, 0.08) * (activeKeys.contains($0.1) ? 1.5 : 1) }).min(by: { abs($0.0 - wanted) < abs($1.0 - wanted) }) {
      y = b.0
      guides.append(SnapGuide(kind: .align, from: q.target, to: q.target, key: b.1))
    }
    return min(limit, max(0, y))
  }

  // MARK: On the ceiling

  private mutating func onCeiling() {
    var p = q.target
    let room = chooseRoom()
    if let room, !Geo.contains(room.poly, p) { p = distance(p, toPolygon: room.poly).1 }
    p = pushOut(p, room)
    if q.snapping {
      let r = radius(8, 0.02, 0.08) * 1.5
      var c: [Snap] = []
      func center(_ m: Vec2, _ u: Vec2, _ v: Vec2, _ rank: Double, _ key: String) {
        c += [Snap(kind: .center, u: u, c: simd_dot(m, u), radius: r, rank: rank, key: key + ":0", from: m, to: p), Snap(kind: .center, u: v, c: simd_dot(m, v), radius: r, rank: rank, key: key + ":1", from: m, to: p)]
      }
      for o in items where o.asset.support == .floor && o.asset.role.isTable { let x = o.footprint.axes; center(o.position, x.right, x.front, 3, "center:\(o.id)") }
      if let room {
        let e = room.poly[1] - room.poly[0], u = simd_normalize(e)
        center(Geo.centroid(room.poly), u, [-u.y, u.x], 4, "room:\(room.room.id)")
      }
      p = snap(p, c, room)
    }
    item.position = p
    item.elevation = max(0, geo.ceiling(at: p) - item.asset.size.y)
  }

  // MARK: Distances

  /// Clear distance on each side to the nearest wall or item.
  private func distances() -> [DistanceLabel] {
    if item.parent != nil || item.asset.support == .ceiling { return [] }
    let f = item.footprint, wallItem = item.asset.support == .wall
    var best = [(Double, Double)?](repeating: nil, count: 4) // (distance, offset along the side)
    let dirs: [(Vec2, Vec2, Double, Double)] = [([1, 0], [0, 1], f.half.x, f.half.y), ([-1, 0], [0, 1], f.half.x, f.half.y), ([0, 1], [1, 0], f.half.y, f.half.x), ([0, -1], [1, 0], f.half.y, f.half.x)]
    func probe(_ poly: [Vec2]) {
      let local = poly.map { Geo.rotate($0 - f.center, -f.rotation) }
      for (k, d) in dirs.enumerated() where !(wallItem && k > 1) {
        let p = clip(clip(local, d.1, d.3 - 0.002), -d.1, d.3 - 0.002)
        guard let lo = p.map({ simd_dot($0, d.0) }).min(), lo > d.2 - 0.01, p.count > 2 else { continue }
        let gap = max(0, lo - d.2)
        if best[k].map({ gap < $0.0 }) ?? true {
          let at = p.filter { simd_dot($0, d.0) < lo + 0.01 }.map { simd_dot($0, d.1) }, a = at.min() ?? 0, b = at.max() ?? 0
          best[k] = (gap, min(b, max(a, 0)))
        }
      }
    }
    for w in geo.walls { probe(w.foot.corners) }
    for o in items where o.parent == nil && o.asset.support != .ceiling && o.asset.role != .rug && role != .rug {
      let overlapsVertically = o.elevation < item.elevation + item.asset.size.y && item.elevation < o.elevation + o.asset.size.y
      if overlapsVertically && simd_distance(o.position, f.center) < 8 { probe(o.footprint.corners) }
    }
    return dirs.indices.compactMap { k in
      guard let b = best[k], b.0 > 0.005, b.0 < 8 else { return nil }
      let from = dirs[k].0 * dirs[k].2 + dirs[k].1 * b.1
      return DistanceLabel(from: f.center + Geo.rotate(from, f.rotation), to: f.center + Geo.rotate(from + dirs[k].0 * b.0, f.rotation), metres: b.0)
    }
  }
}
