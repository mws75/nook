import DesignCore
import Foundation
import simd
import Synchronization

/// Builds the part lists that Claude writes from photos. Accepts anything that passes `Recipe.problem`; the rest is skipped.
public enum RecipeBuilder {
  /// A built recipe at its own size, kept because dragging and resizing ask for it constantly.
  final class Made: Sendable {
    let model: Model, lo: V3, hi: V3, boxes: [(V3, V3)], tops: [(V3, V3)]
    init(_ m: Model, _ boxes: [(V3, V3)], _ tops: [(V3, V3)]) { model = m; (lo, hi) = m.bounds; self.boxes = boxes; self.tops = tops }
    func shape(_ size: V3) -> ItemShape {
      let k = size / simd_max(hi - lo, V3(repeating: 1e-6)), o = V3((lo.x + hi.x) / 2, lo.y, (lo.z + hi.z) / 2)
      func fit(_ b: (V3, V3)) -> LocalBox { LocalBox(min: Vec3((b.0 - o) * k), max: Vec3((b.1 - o) * k)) }
      return ItemShape(boxes: boxes.map(fit), surfaces: tops.map(fit))
    }
  }
  private static let kept = Mutex<[Recipe: Made]>([:])
  static func made(_ r: Recipe) -> Made {
    if let m = kept.withLock({ $0[r] }) { return m }
    if let f = r.mesh {
      // Not kept until the file is there, so it appears as soon as it arrives.
      guard let d = MeshFiles.data(f), let m = mesh(d) else { var m = Model(); m.add(Channel.body, .box([-0.2, 0, -0.2], [0.2, 0.4, 0.2])); return Made(m, [m.bounds], []) }
      kept.withLock { if $0.count > 60 { $0.removeAll() }; $0[r] = m }
      return m
    }
    let m = make(r)
    kept.withLock { if $0.count > 60 { $0.removeAll() }; $0[r] = m }
    return m
  }
  /// Width, height and depth in metres as described, before any stretching.
  public static func size(_ r: Recipe) -> Vec3 { let m = made(r); return Vec3(m.hi - m.lo) }
  public static func triangles(_ r: Recipe) -> Int { made(r).model.solids.values.reduce(0) { $0 + $1.i.count / 3 } }
  /// Where each part ended up, in centimetres, for telling the author.
  public static func extent(_ p: Recipe.Part) -> (lo: Vec3, hi: Vec3)? {
    guard Recipe.problem(p) == nil else { return nil }
    let b = pieces(p, 0.01).map(\.bounds); guard let f = b.first else { return nil }
    let all = b.reduce(f) { (simd_min($0.lo, $1.lo), simd_max($0.hi, $1.hi)) }
    return (Vec3(all.lo) * 100, Vec3(all.hi) * 100)
  }

  private static func make(_ r: Recipe) -> Made {
    var m = Model(), boxes: [(V3, V3)] = [], tops: [(V3, V3)] = [], left = Recipe.maxPieces
    let good = r.parts.prefix(Recipe.maxParts).filter { Recipe.problem($0) == nil }
    // Vertices closer than 0.05 mm are welded, so small things are built ten times larger.
    var reach = 0.0
    for p in good { reach = max(reach, abs(p.at).max(), (p.size ?? .zero).max(), (p.path ?? []).map { abs($0).max() }.max() ?? 0, (p.profile ?? []).map { max($0.x, $0.y) }.max() ?? 0, (p.sections ?? []).flatMap { $0.prefix(3) }.max() ?? 0) }
    let big: Float = reach < 60 ? 10 : 1
    for p in good {
      guard left > 0 else { break }
      left -= Recipe.pieces(p)
      for s in pieces(p, 0.01 * big) {
        var s = s; for k in s.p.indices { s.p[k] /= big }; if p.shape != .panel { for k in s.uv.indices { s.uv[k] /= big } }
        m.add(p.material, s)
        let b = s.bounds, e = b.hi - b.lo
        if e.max() > 0.015 { boxes.append(b) }
        if p.rest == true, e.x > 0.05, e.z > 0.05 { tops.append(([b.lo.x, b.hi.y, b.lo.z], b.hi)) }
      }
    }
    if m.order.isEmpty { m.add(Channel.body, .box([-0.2, 0, -0.2], [0.2, 0.4, 0.2])) }
    func volume(_ b: (V3, V3)) -> Float { let e = b.1 - b.0; return e.x * e.y * e.z }
    boxes.sort { volume($0) > volume($1) }; tops.sort { ($0.1.x - $0.0.x) * ($0.1.z - $0.0.z) > ($1.1.x - $1.0.x) * ($1.1.z - $1.0.z) }
    if boxes.isEmpty { let b = m.bounds; boxes = [b] }
    return Made(m, Array(boxes.prefix(24)), Array(tops.prefix(12)))
  }

  /// One part with its mirror images and copies. `k` turns recipe units into building units.
  private static func pieces(_ p: Recipe.Part, _ k: Float) -> [Solid] {
    var s = shape(p, k)
    guard !s.i.isEmpty else { return [] }
    if let t = p.turn { let a = V3(t) * .pi / 180; s = s.turned(x: a.x, y: a.y, z: a.z) }
    s = outward(s).moved(V3(p.at) * k)
    let step = V3(p.step ?? .zero) * k, spin = Float(p.spin ?? 0) * .pi / 180
    var out = (0..<max(1, p.copies ?? 1)).map { n -> Solid in let c = s.moved(step * Float(n)); return spin == 0 ? c : c.turned(y: spin * Float(n)) }
    if p.mirror?.contains("x") == true { out += out.map(\.mirrored) }
    if p.mirror?.contains("z") == true { out += out.map { $0.scaled([1, 1, -1]) } }
    return out
  }
  /// Profiles may be listed either way round; closed shapes must still face outwards.
  private static func outward(_ s: Solid) -> Solid {
    let c = (s.bounds.lo + s.bounds.hi) / 2; var v: Float = 0
    for t in stride(from: 0, to: s.i.count, by: 3) { v += simd_dot(s.p[Int(s.i[t])] - c, simd_cross(s.p[Int(s.i[t + 1])] - c, s.p[Int(s.i[t + 2])] - c)) }
    guard v < 0 else { return s }
    var f = s; for k in f.n.indices { f.n[k] = -f.n[k] }
    for t in stride(from: 0, to: f.i.count, by: 3) { f.i.swapAt(t + 1, t + 2) }
    return f
  }

  private static func shape(_ p: Recipe.Part, _ k: Float) -> Solid {
    let size = V3(p.size ?? .zero) * k, h = size / 2, round = p.round.map { max(0, Float($0)) * k }
    switch p.shape {
    case .box:
      if let t = p.taper, p.crown == nil, p.bend == nil { return tapered(size, V2(t), round ?? 0.4 * k) }
      if p.bend != nil || p.crown != nil { return bent(.soft(-h, h, r: min(round ?? 0.3 * k, size.min() * 0.45), n: 2, cuts: cuts(size)), size, p) }
      let r = round ?? 0.3 * k
      return r > 1.2 * k ? .soft(-h, h, r: min(r, size.min() * 0.49), n: 4) : .box(-h, h, r)
    case .soft:
      let r = min(round ?? size.min() * 0.3, size.min() * 0.49), puff = Float(p.puff ?? 0) * k
      let plain = p.bend == nil && p.crown == nil && p.taper == nil, spacing = p.tuft.map { simd_max(V2($0) * k, V2(repeating: size.max() / 24)) }
      let fine = spacing.map { min(64, Int(size.max() / $0.min() * 7)) }
      var s = Solid.soft(-h, h, r: r, n: 3, cuts: fine ?? (plain ? puff > 0 ? 5 : 1 : cuts(size)), puff: simd_min(V3(repeating: max(0, puff)), h * 0.6))
      if let spacing { s = tufted(s, size, spacing, Float(p.tuftDepth ?? 2) * k, p.tuftStyle ?? "diamond", r) }
      return bent(s, size, p)
    case .cylinder:
      let t = p.taper.map { Float(($0.x + $0.y) / 2) } ?? 1, n = sides(p, size.x, k), b = min(round ?? 0.3 * k, size.min() * 0.45), top = max(t, 0.001)
      var q = [V2(0, -h.y)]
      let steps = b > 0.8 * k ? 4 : 1
      for j in 0...steps { let a = Float(j) / Float(steps) * .pi / 2; q.append([1 - b / max(h.x, 1e-5) * (1 - sin(a)), -h.y + b * (1 - cos(a))]) }
      for j in 0...steps { let a = Float(j) / Float(steps) * .pi / 2; q.append([top - b / max(h.x, 1e-5) * (1 - cos(a)), h.y - b * (1 - sin(a))]) }
      q.append([0, h.y])
      return Solid.lathe(q.map { [max(0, $0.x), $0.y] }, n, crease: n < 10 ? 20 : 40).scaled([h.x, 1, h.z])
    case .ball: return .ball(h, size.max() < 5 * k ? 12 : 24)
    case .lathe: return lathe(p, k)
    case .tube: return tube(p, k)
    case .extrude:
      var o = (p.outline ?? []).map { V2($0) * k }
      if p.smooth == true { o = rounded(o) }
      o = o.enumerated().filter { $0.offset == 0 || simd_distance($0.element, o[$0.offset - 1]) > 0.02 * k }.map(\.element)
      if o.count > 3, simd_distance(o[0], o[o.count - 1]) < 0.02 * k { o.removeLast() }
      guard o.count > 2 else { return Solid() }
      let d = Float(p.depth ?? 1) * k / 2, b = min(round ?? 0.2 * k, d * 0.9)
      switch p.plane {
      case "top": return .slab(o, y0: -d, y1: d, bevel: b)
      case "side": return Solid.plate(o, z0: -d, z1: d, bevel: b).turned(y: -.pi / 2) // outline x runs towards the front
      default: return .plate(o, z0: -d, z1: d, bevel: b)
      }
    case .loft: return loft(p, k)
    case .panel:
      // A thin board whose front carries one whole picture, upright and unstretched.
      var s = Solid.box([-h.x, -h.y, min(-h.z, -0.05 * k)], [h.x, h.y, max(h.z, 0.05 * k)], 0)
      for j in s.uv.indices { s.uv[j] = s.n[j].z > 0.5 ? [s.p[j].x / size.x + 0.5, s.p[j].y / size.y + 0.5] : [0.002, 0.002] }
      return bent(s, size, p)
    case .foliage: return foliage(p, size, k)
    }
  }
  private static func sides(_ p: Recipe.Part, _ width: Float, _ k: Float) -> Int { if let s = p.sides { return min(64, max(3, s)) }; return width > 25 * k ? 40 : width > 6 * k ? 28 : 16 }
  private static func cuts(_ s: V3) -> Int { min(40, Int(14 * max(1, s.max() / max(s.x, 1e-4)))) }

  private static func tapered(_ s: V3, _ t: V2, _ r: Float) -> Solid {
    let b = min(r, s.min() * 0.45)
    func ring(_ u: Float, _ y: Float, _ inset: Float) -> [V3] {
      let w = max(0.002, s.x * mix(1, t.x, u) - inset * 2), d = max(0.002, s.z * mix(1, t.y, u) - inset * 2)
      return Solid.roundRect(w, d, r: max(b, 0.001), 3).map { [$0.x, y, $0.y] }
    }
    return .loft([ring(0, -s.y / 2, b), ring(0, -s.y / 2 + b, 0), ring(1, s.y / 2 - b, 0), ring(1, s.y / 2, b)], crease: 50)
  }
  private static func bent(_ s: Solid, _ size: V3, _ p: Recipe.Part) -> Solid {
    var s = s
    if p.taper != nil || p.crown != nil {
      let t = V2(p.taper ?? [1, 1]), crown = Float(p.crown ?? 0) * 0.01 * (size.y / max(1e-6, Float(p.size?.y ?? 1) * 0.01))
      s = s.bent { q in
        let up = clamp(q.y / size.y + 0.5, 0, 1), x = clamp(q.x / size.x * 2, -1, 1)
        return [q.x * mix(1, t.x, up), q.y + crown * up * up * cos(x * .pi / 2), q.z * mix(1, t.y, up)]
      }
    }
    guard let d = p.bend, abs(d) > 0.5 else { return s }
    let a = Float(min(340, max(-340, d))) * .pi / 180, r = size.x / a
    return s.bent { q in let f = q.x / r; return [(r - q.z) * sin(f), q.y, r - (r - q.z) * cos(f)] }
  }

  /// Deep buttoning on the front, or on top of flat pieces: folds run between the buttons and the stuffing swells in between.
  private static func tufted(_ s: Solid, _ size: V3, _ gap: V2, _ deep: Float, _ style: String, _ r: Float) -> Solid {
    let axis = size.z <= size.y ? 2 : 1, long = axis == 2 ? 1 : 2, half = size[axis] / 2
    func dent(_ a: Float, _ b: Float) -> Float {
      switch style {
      case "channels": return 1 - pow(abs(cos(a / gap.x * .pi)), 0.55)
      case "grid": return 1 - pow(abs(cos(a / gap.x * .pi) * cos(b / gap.y * .pi)), 0.5)
      default:
        let u = a / gap.x + b / gap.y, v = a / gap.x - b / gap.y, f = abs(sin(u * .pi) * sin(v * .pi))
        let near = simd_length(V2(u - u.rounded(), v - v.rounded()))
        return (1 - pow(f, 0.42)) * 0.6 + 0.4 * exp(-pow(near / 0.16, 2))
      }
    }
    var out = s.bent(crease: 80) { q in
      let t = clamp((q[axis] / half - 0.35) / 0.3, 0, 1), a = q.x, b = q[long]
      let edge = min(1, max(0, min(size.x / 2 - abs(a), size[long] / 2 - abs(b)) / max(r, 1e-4)))
      var v = q; v[axis] -= deep * t * edge * dent(a, b); return v
    }
    guard style != "channels" else { return out }
    let nx = Int(size.x / gap.x) + 2, ny = Int(size[long] / gap.y * 2) + 2, top = s.bounds.hi[axis], button = min(gap.min() * 0.16, deep * 0.9)
    for i in -nx...nx { for j in -ny...ny {
      var a = Float(i) * gap.x / 2, b = Float(j) * gap.y / 2
      if style == "grid" { a = (Float(i) + 0.5) * gap.x; b = (Float(j) + 0.5) * gap.y } else if (i + j) % 2 != 0 { continue }
      guard abs(a) < size.x / 2 - r * 1.1, abs(b) < size[long] / 2 - r * 1.1 else { continue }
      var c = V3.zero; c.x = a; c[long] = b; c[axis] = top - deep * 0.92
      var e = V3(repeating: button); e[axis] *= 0.55
      out.append(Solid.ball(e, 10).moved(c))
    } }
    return out
  }

  private static func lathe(_ p: Recipe.Part, _ k: Float) -> Solid {
    var q = (p.profile ?? []).map { V2(max(0, Float($0.x)), Float($0.y)) * k }
    if q[0].y > q[q.count - 1].y { q.reverse() }
    if p.smooth ?? true { q = curvy2(q) }
    let wall = max(0.05, Float(p.wall ?? 0.4)) * k, base = q[0].y
    if p.open == "top" || p.open == "both" {
      let inner = q.indices.map { j -> V2 in
        let t = q[min(j + 1, q.count - 1)] - q[max(j - 1, 0)], n = simd_length(t) > 1e-6 ? simd_normalize(V2(-t.y, t.x)) : V2(-1, 0)
        let v = q[j] + n * wall
        return [max(0, v.x), p.open == "top" ? max(base + wall, v.y) : j == 0 ? q[0].y : j == q.count - 1 ? q[j].y : v.y]
      }
      q = p.open == "top" ? [[0, base]] + q + inner.reversed() + [[0, base + wall]] : q + inner.reversed() + [q[0]]
    } else {
      if q[0].x > 1e-5 { q.insert([0, q[0].y], at: 0) }
      if q[q.count - 1].x > 1e-5 { q.append([0, q[q.count - 1].y]) }
    }
    let widest = q.map(\.x).max() ?? 0, n = sides(p, widest * 2, k)
    guard let ribs = p.ribs, ribs > 2 else { return .lathe(q, n, crease: n < 10 ? 20 : 45) }
    let count = min(ribs, 90), around = min(360, count * 4), deep = Float(p.ribDepth ?? 0.3) * k
    return .loft(q.map { v in (0..<around).map { j in
      let a = Float(j) / Float(around) * 2 * .pi, r = max(0, v.x + deep * min(1, v.x / max(widest * 0.3, 1e-5)) * (cos(a * Float(count)) - 1) / 2)
      return [r * cos(a), v.y, -r * sin(a)]
    } }, capStart: false, capEnd: false, crease: 60)
  }
  /// Rounds a profile but keeps deliberate corners: sharp turns and short steps stay as drawn.
  private static func curvy2(_ q: [V2]) -> [V2] {
    guard q.count > 2 else { return q }
    func sharp(_ j: Int) -> Bool { guard j > 0, j < q.count - 1 else { return true }; return simd_dot(unit2(q[j] - q[j - 1]), unit2(q[j + 1] - q[j])) < 0.5 }
    var out: [V2] = []
    for j in 0..<(q.count - 1) {
      let b = q[j], c = q[j + 1], a = sharp(j) ? b * 2 - c : q[j - 1], d = sharp(j + 1) ? c * 2 - b : q[j + 2]
      out.append(b); if sharp(j) && sharp(j + 1) { continue }
      for s in 1..<4 { out.append(spline(a, b, c, d, Float(s) / 4)) }
    }
    return out + [q[q.count - 1]]
  }
  /// Smooths an outline without bulging at its corners.
  private static func rounded(_ q: [V2]) -> [V2] {
    let n = q.count
    func sharp(_ j: Int) -> Bool { simd_dot(unit2(q[j] - q[(j + n - 1) % n]), unit2(q[(j + 1) % n] - q[j])) < 0.5 }
    return q.indices.flatMap { j -> [V2] in
      let b = q[j], c = q[(j + 1) % n], a = sharp(j) ? b * 2 - c : q[(j + n - 1) % n], d = sharp((j + 1) % n) ? c * 2 - b : q[(j + 2) % n]
      if sharp(j) && sharp((j + 1) % n) && n > 6 { return [b] }
      return (0..<4).map { spline(a, b, c, d, Float($0) / 4) }
    }
  }
  private static func unit2(_ v: V2) -> V2 { let l = simd_length(v); return l > 1e-9 ? v / l : [0, 1] }
  private static func spline<T: SIMD>(_ a: T, _ b: T, _ c: T, _ d: T, _ t: Float) -> T where T.Scalar == Float {
    let t2 = t * t, t3 = t2 * t, x: T = b * 2, y: T = (c - a) * t
    let z: T = (a * 2 - b * 5 + c * 4 - d) * t2, w: T = (b * 3 - a - c * 3 + d) * t3
    return (x + y + z + w) * 0.5
  }
  private static func curve(_ q: [V3], closed: Bool, _ n: Int) -> [V3] {
    guard q.count > 2 else { return q }
    let m = q.count, at = { (j: Int) -> V3 in closed ? q[(j + m) % m] : j < 0 ? q[0] * 2 - q[1] : j >= m ? q[m - 1] * 2 - q[m - 2] : q[j] }
    var out: [V3] = []
    for j in 0..<(closed ? m : m - 1) { for s in 0..<n { out.append(spline(at(j - 1), at(j), at(j + 1), at(j + 2), Float(s) / Float(n))) } }
    return closed ? out : out + [q[m - 1]]
  }
  private static func tube(_ p: Recipe.Part, _ k: Float) -> Solid {
    var q = (p.path ?? []).map { V3($0) * k }
    let loop = p.closed == true && q.count > 2
    if p.smooth ?? true { q = curve(q, closed: loop, q.count > 24 ? 2 : q.count > 8 ? 4 : 7) }
    q = q.enumerated().filter { $0.offset == 0 || simd_distance($0.element, q[$0.offset - 1]) > 1e-5 }.map(\.element)
    guard q.count > 1 else { return Solid() }
    if loop { q += [q[0], q[1]] } // the ends overlap, so the seam is hidden
    let r = (p.radius ?? [1]).map { max(0.02, Float($0)) * k }, flat = min(1, max(0.03, Float(p.flat ?? 1)))
    let lo = q.reduce(q[0]) { simd_min($0, $1) }, hi = q.reduce(q[0]) { simd_max($0, $1) }, e = hi - lo
    // Flattened tubes are wide across the plane they curve in.
    let up: V3 = e.x <= e.y && e.x <= e.z ? [1, 0, 0] : e.z <= e.y ? [0, 0, 1] : [0, 1, 0], wide = r.max() ?? k
    return .tube(q, wide > 3 * k ? 20 : wide > 0.8 * k ? 12 : 8, up: up) { t in
      let u = loop ? 0 : t * Float(r.count - 1), j = min(Int(u), max(0, r.count - 2)), v = r.count == 1 ? r[0] : mix(r[j], r[j + 1], u - Float(j))
      return [v, v * flat]
    }
  }
  private static func loft(_ p: Recipe.Part, _ k: Float) -> Solid {
    var s = (p.sections ?? []).map { v -> SIMD8<Float> in
      let f = v.map(Float.init); return [f[0] * k, max(0.02, f[1]) * k, max(0.02, f[2]) * k, (f.count > 3 ? f[3] : 0) * k, (f.count > 4 ? f[4] : 0) * k, f.count > 5 ? min(1, max(0, f[5])) : 1, 0, 0]
    }
    if s[0][0] > s[s.count - 1][0] { s.reverse() }
    if p.smooth ?? true, s.count > 2 {
      let q = s; s = []
      for j in 0..<(q.count - 1) { for n in 0..<5 { s.append(spline(j > 0 ? q[j - 1] : q[0], q[j], q[j + 1], j + 2 < q.count ? q[j + 2] : q[q.count - 1], Float(n) / 5)) } }
      s.append(q[q.count - 1])
    }
    let n = 32
    let rings = s.map { (v: SIMD8<Float>) -> [V3] in
      let soft: Float = min(1, max(0, v[5])), hard: Float = 1 - soft, e: Float = 2 / (2 + 14 * hard * hard)
      let w: Float = max(0.0002, v[1] / 2), d: Float = max(0.0002, v[2] / 2)
      return (0..<n).map { (j: Int) -> V3 in
        let a: Float = (Float(j) + 0.5) / Float(n) * 2 * .pi, c: Float = cos(a), z: Float = sin(a)
        let x: Float = w * copysign(pow(abs(c), e), c), y: Float = d * copysign(pow(abs(z), e), z)
        return V3(v[3] + x, v[0], v[4] - y)
      }
    }
    return .loft(rings, crease: 45)
  }
  private static func foliage(_ p: Recipe.Part, _ size: V3, _ k: Float) -> Solid {
    let n = min(260, max(3, p.count ?? 60)), l = V2(p.leaf ?? [12, 5]) * k; var s = Solid()
    for j in 0..<n {
      let t = (Float(j) + 0.5) / Float(n), y = 1 - 1.75 * t, a = Float(j) * 2.39996, w = sqrt(max(0, 1 - y * y)), vary = 0.5 + 0.5 * sin(Float(j) * 12.9898)
      let dir = V3(w * cos(a), y, -w * sin(a)), long = l.x * (0.75 + 0.45 * vary)
      let root = dir * simd_max(size / 2 - V3(repeating: long * 0.6), size * 0.08) * (0.55 + 0.45 * vary)
      s.append(Solid.leaf(long, l.y * (0.8 + 0.3 * vary), rise: asin(max(-0.6, y)) * 0.8 + 0.25, droop: 0.9, segs: 3).turned(y: a).moved(root))
    }
    return s
  }
}
extension V2 { init(_ v: Vec2) { self.init(Float(v.x), Float(v.y)) } }
