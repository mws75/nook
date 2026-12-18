import DesignCore
import Foundation
import simd

// Low-poly building blocks. Hard furniture uses `box` (44 triangles, shaded as if rounded); upholstery uses `soft`.
extension Solid {
  /// Flat projection for the face whose normal is along `axis`, with u along the box's longer side.
  static func project(_ q: V3, axis: Int, positive: Bool, extent e: V3) -> V2 {
    let s: Float = positive ? 1 : -1, r: V2, size: V2
    switch axis {
    case 0: r = [-q.z * s, q.y]; size = [e.z, e.y]
    case 1: r = [q.x, -q.z * s]; size = [e.x, e.z]
    default: r = [q.x * s, q.y]; size = [e.x, e.y]
    }
    return size.y > size.x ? [r.y, -r.x] : r
  }

  /// Box with a small bevel.
  static func box(_ a: V3, _ b: V3, _ bevel: Float = 0.004) -> Solid {
    let lo = simd_min(a, b), hi = simd_max(simd_max(a, b), lo + 0.0005), e = hi - lo, c = (lo + hi) / 2, h = e / 2
    let r = min(bevel, e.min() * 0.3)
    var s = Solid()
    func at(_ axis: Int, _ g: SIMD3<Int>) -> V3 {
      var q = V3.zero
      for k in 0..<3 { q[k] = Float(g[k]) * (k == axis ? h[k] : h[k] - r) }
      return c + q
    }
    /// `faces[k]` is the face that corner k belongs to; it supplies the normal, so bevels shade round.
    func poly(_ q: [V3], _ faces: [(Int, Int)], uvAxis: (Int, Int)) {
      let o = UInt32(s.p.count)
      for (k, v) in q.enumerated() {
        var m = V3.zero; m[faces[k].0] = Float(faces[k].1)
        s.p.append(v); s.n.append(m); s.uv.append(project(v, axis: uvAxis.0, positive: uvAxis.1 > 0, extent: e))
      }
      let up = s.n[Int(o)] + s.n[Int(o) + 1] + s.n[Int(o) + 2]
      let flip = simd_dot(simd_cross(q[1] - q[0], q[2] - q[0]), up) < 0
      for k in 1..<(q.count - 1) { s.i += flip ? [o, o + UInt32(k) + 1, o + UInt32(k)] : [o, o + UInt32(k), o + UInt32(k) + 1] }
    }
    for x in 0..<3 {
      let y = (x + 1) % 3, z = (x + 2) % 3
      for sg in [-1, 1] {
        var g = SIMD3<Int>.zero; g[x] = sg
        poly([(-1, -1), (1, -1), (1, 1), (-1, 1)].map { (u: Int, v: Int) in g[y] = u; g[z] = v; return at(x, g) }, Array(repeating: (x, sg), count: 4), uvAxis: (x, sg))
        guard r > 1e-5 else { continue }
        for t in [-1, 1] { // edge between faces x and y, running along z
          var a = SIMD3<Int>.zero; a[x] = sg; a[y] = t; a[z] = -1
          var b = a; b[z] = 1
          poly([at(x, a), at(x, b), at(y, b), at(y, a)], [(x, sg), (x, sg), (y, t), (y, t)], uvAxis: (x, sg))
        }
      }
    }
    if r > 1e-5 {
      for x in [-1, 1] { for y in [-1, 1] { for z in [-1, 1] {
        let g = SIMD3(x, y, z)
        poly([at(0, g), at(1, g), at(2, g)], [(0, x), (1, y), (2, z)], uvAxis: (1, y))
      } } }
    }
    return s
  }
  static func box(x: ClosedRange<Float>, y: ClosedRange<Float>, z: ClosedRange<Float>, _ bevel: Float = 0.004) -> Solid {
    box([x.lowerBound, y.lowerBound, z.lowerBound], [x.upperBound, y.upperBound, z.upperBound], bevel)
  }

  /// Upholstered block with rounded edges. `puff` swells each pair of faces at their middle, like stuffing; the result still fills a...b.
  /// `cuts` subdivides the longest side, and the others in proportion, for shapes that are bent afterwards. `hide` leaves out a face nobody sees.
  static func soft(_ a: V3, _ b: V3, r: Float, n: Int = 2, cuts: Int = 1, puff: V3 = .zero, hide: (axis: Int, side: Float)? = nil) -> Solid {
    let lo = simd_min(a, b), hi = simd_max(simd_max(a, b), lo + 0.002), full = (hi - lo) / 2, c = (lo + hi) / 2
    let pf = simd_min(puff, full * 0.6), h = full - pf, r = min(r, h.min() * 0.999), puffed = pf.max() > 1e-5
    let most = puffed ? max(cuts, 2) : cuts
    let line = (0..<3).map { k -> [Float] in
      let core: Float = h[k] - r, cuts = max(1, Int((Float(most) * core / max(h.max() - r, 1e-4)).rounded()))
      var out: [Float] = []
      let round: [Float] = (0...n).map { (j: Int) -> Float in r * tan(Float(n - j) / Float(n) * .pi / 4) }
      for t in round { out.append(-core - t) }
      for j in 1..<max(1, cuts) { out.append(core * (2 * Float(j) / Float(cuts) - 1)) }
      for t in round.reversed() { out.append(core + t) }
      return out
    }
    var s = Solid()
    for x in 0..<3 {
      let y = (x + 1) % 3, z = (x + 2) % 3
      for sg in [Float(-1), 1] where hide?.axis != x || hide?.side != sg {
        let o = UInt32(s.p.count), row = UInt32(line[z].count)
        for u in line[y] { for v in line[z] {
          var q = V3.zero; q[x] = h[x] * sg; q[y] = u; q[z] = v
          let inner = simd_clamp(q, V3(repeating: r) - h, h - r), dir = unit(q - inner)
          q = inner + dir * r
          if puffed {
            let t = q / h, w = V3(repeating: 1) - t * t
            q += pf * t * V3(w.y * w.z, w.x * w.z, w.x * w.y)
          }
          s.p.append(c + q); s.n.append(dir); s.uv.append(project(c + q, axis: x, positive: sg > 0, extent: full))
        } }
        for j in 0..<UInt32(line[y].count - 1) { for k in 0..<(row - 1) {
          let a: UInt32 = o + j * row + k, b: UInt32 = a + row
          let quad: [UInt32] = sg > 0 ? [a, b, b + 1, a, b + 1, a + 1] : [a, b + 1, b, a, a + 1, b + 1]
          s.i += quad
        } }
      }
    }
    return puffed ? .smooth(s.p, s.uv, s.i, crease: 80) : s
  }

  /// Skin through a stack of equal-length rings. Rings run counter-clockwise seen from the far end of the stack.
  static func loft(_ rings: [[V3]], capStart: Bool = true, capEnd: Bool = true, crease: Float = 40) -> Solid {
    guard let n = rings.first?.count, n > 2, rings.count > 1 else { return Solid() }
    func lengths(_ r: [V3]) -> [Float] { (0..<n).reduce(into: [0]) { $0.append($0.last! + simd_distance(r[$1], r[($1 + 1) % n])) } }
    let u = rings.map(lengths).max { $0[n] < $1[n] }!
    var p: [V3] = [], uv: [V2] = [], t: [UInt32] = [], v: Float = 0
    for (k, r) in rings.enumerated() {
      if k > 0 { v += (0..<n).reduce(0) { $0 + simd_distance(r[$1], rings[k - 1][$1]) } / Float(n) }
      for j in 0...n { p.append(r[j % n]); uv.append([u[j], v]) }
    }
    if v > u[n] { uv = uv.map { [$0.y, -$0.x] } } // grain follows the length of legs and poles
    let w = UInt32(n + 1)
    for k in 0..<UInt32(rings.count - 1) { for j in 0..<UInt32(n) {
      let a = k * w + j, b = a + 1, c = b + w, d = a + w
      t += [a, b, c, a, c, d]
    } }
    for (on, ring, top) in [(capStart, rings[0], false), (capEnd, rings[rings.count - 1], true)] where on {
      let o = UInt32(p.count), m = (0..<n).reduce(V3.zero) { $0 + simd_cross(ring[$1], ring[($1 + 1) % n]) }
      let k = abs(m.y) >= max(abs(m.x), abs(m.z)) ? 1 : abs(m.x) > abs(m.z) ? 0 : 2
      let lo = ring.reduce(ring[0]) { simd_min($0, $1) }, hi = ring.reduce(ring[0]) { simd_max($0, $1) }
      p += ring; uv += ring.map { project($0, axis: k, positive: (m[k] > 0) == top, extent: hi - lo) }
      let flat = ring.map { Vec2(Double($0[(k + 1) % 3]), Double($0[(k + 2) % 3])) }
      let same = (m[k] > 0) == top
      for f in Triangulator.triangles(flat) { t += same ? [o + UInt32(f.0), o + UInt32(f.1), o + UInt32(f.2)] : [o + UInt32(f.0), o + UInt32(f.2), o + UInt32(f.1)] }
    }
    return .smooth(p, uv, t, crease: crease)
  }

  static func ring(_ rx: Float, _ rz: Float? = nil, y: Float, _ segs: Int = 20) -> [V3] {
    (0..<segs).map { let a = Float($0) / Float(segs) * 2 * .pi; return [rx * cos(a), y, -(rz ?? rx) * sin(a)] }
  }
  /// Spins a (radius, height) profile. List it from the bottom, up the outside, and back down the inside for hollow shapes.
  static func lathe(_ profile: [V2], _ segs: Int = 20, crease: Float = 40) -> Solid {
    loft(profile.map { ring(max($0.x, 0), y: $0.y, segs) }, capStart: false, capEnd: false, crease: crease)
  }
  /// Adds a point on the smooth curve between each pair, so turned shapes look round in outline too.
  static func curvy(_ q: [V2]) -> [V2] {
    guard q.count > 2 else { return q }
    return q.indices.dropLast().flatMap { k -> [V2] in
      let a = q[max(k - 1, 0)], b = q[k], c = q[k + 1], d = q[min(k + 2, q.count - 1)]
      return [b, (b + c) * 0.5625 - (a + d) * 0.0625]
    } + [q[q.count - 1]]
  }
  /// Upright cylinder or cone with softened rims.
  static func cylinder(_ r0: Float, _ r1: Float? = nil, y0: Float, y1: Float, _ segs: Int = 20, bevel: Float = 0.003) -> Solid {
    let t = r1 ?? r0, b = min(bevel, min(max(r0, t) * 0.4, (y1 - y0) * 0.3))
    return lathe([[0, y0], [max(0, r0 - b), y0], [r0, y0 + b], [t, y1 - b], [max(0, t - b), y1], [0, y1]], segs)
  }
  /// Horizontal ring with its centre line at radius `r`.
  static func torus(_ r: Float, _ thick: Float, y: Float = 0, _ segs: Int = 24, _ sides: Int = 8) -> Solid {
    lathe((0...sides).map { let a = Float($0) / Float(sides) * 2 * .pi; return [r - thick * cos(a), y - thick * sin(a)] }, segs, crease: 180)
  }
  static func ball(_ r: V3, _ segs: Int = 14) -> Solid {
    let m = max(4, segs / 2)
    return lathe((0...m).map { let a = Float($0) / Float(m) * .pi; return [sin(a), -cos(a)] }, segs, crease: 180).scaled(r)
  }

  /// Tube along a path. `r` gives the two section radii at a path position 0...1.
  static func tube(_ path: [V3], _ segs: Int = 8, up: V3 = [0, 0, 1], crease: Float = 50, r: (Float) -> V2) -> Solid {
    guard path.count > 1 else { return Solid() }
    var rings: [[V3]] = [], e = up
    for k in path.indices {
      let t = unit(path[min(k + 1, path.count - 1)] - path[max(k - 1, 0)])
      e = unit(e - t * simd_dot(e, t), abs(t.x) < 0.9 ? unit(simd_cross(t, [1, 0, 0])) : [0, 1, 0])
      let f = simd_cross(t, e), s = r(Float(k) / Float(path.count - 1))
      rings.append((0..<segs).map { let a = (Float($0) + 0.5) / Float(segs) * 2 * .pi; return path[k] + e * (cos(a) * s.x) + f * (sin(a) * s.y) })
    }
    return loft(rings, crease: crease)
  }
  static func tube(_ path: [V3], _ radius: Float, _ segs: Int = 8) -> Solid { tube(path, segs) { _ in [radius, radius] } }
  /// Round leg from top to foot.
  static func leg(_ top: V3, _ foot: V3, _ r0: Float, _ r1: Float, _ segs: Int = 10) -> Solid { tube([foot, top], segs) { t in V2(repeating: mix(r1, r0, t)) } }

  /// Horizontal slab with any outline (x, z), in either direction.
  static func slab(_ o: [V2], y0: Float, y1: Float, bevel: Float = 0.004, crease: Float = 35) -> Solid {
    let turn = o.indices.reduce(Float(0)) { let a = o[$1], b = o[($1 + 1) % o.count]; return $0 + a.x * b.y - a.y * b.x }
    let o = turn > 0 ? Array(o.reversed()) : o
    let b = min(bevel, (y1 - y0) * 0.49)
    func at(_ q: [V2], _ y: Float) -> [V3] { q.map { [$0.x, y, $0.y] } }
    if b < 1e-5 { return loft([at(o, y0), at(o, y1)], crease: crease) }
    let n = b > 0.02 ? 4 : b > 0.006 ? 2 : 1
    let steps = (0...n).map { (k: Int) -> V2 in let a = Float(k) / Float(n) * .pi / 2; return [1 - sin(a), 1 - cos(a)] }
    let low = steps.map { at(inset(o, b * $0.x), y0 + b * $0.y) }, high = steps.reversed().map { at(inset(o, b * $0.x), y1 - b * $0.y) }
    return loft(low + high, crease: max(crease, 50))
  }
  /// Upright plate with any outline (x, y), in either direction.
  static func plate(_ o: [V2], z0: Float, z1: Float, bevel: Float = 0.004, crease: Float = 35) -> Solid {
    slab(o.map { [$0.x, -$0.y] }, y0: z0, y1: z1, bevel: bevel, crease: crease).turned(x: .pi / 2)
  }
  static func inset(_ o: [V2], _ d: Float) -> [V2] {
    o.indices.map { k in
      let a = o[(k + o.count - 1) % o.count], b = o[k], c = o[(k + 1) % o.count]
      let u = simd_normalize(b - a), v = simd_normalize(c - b)
      let m = V2(u.y, -u.x) + V2(v.y, -v.x) // inward for outlines that are counter-clockwise from above (z points down the page)
      let l = simd_length_squared(m)
      return l < 1e-6 || !l.isFinite ? b : b + m * (2 * d / l)
    }
  }
  /// Rounded rectangle centred on the origin, in the order `slab` expects.
  static func roundRect(_ w: Float, _ d: Float, r: Float, _ n: Int = 4) -> [V2] {
    let r = min(r, min(w, d) / 2 * 0.999), x = w / 2 - r, z = d / 2 - r
    if r < 1e-4 { return [[w / 2, -d / 2], [-w / 2, -d / 2], [-w / 2, d / 2], [w / 2, d / 2]] }
    return [(x, -z, Float(0)), (-x, -z, 1), (-x, z, 2), (x, z, 3)].flatMap { c in
      (0...n).map { let a = (c.2 + Float($0) / Float(n)) * .pi / 2; return V2(c.0 + r * cos(a), c.1 - r * sin(a)) }
    }
  }
  static func ellipse(_ w: Float, _ d: Float, _ segs: Int = 32) -> [V2] {
    (0..<segs).map { let a = Float($0) / Float(segs) * 2 * .pi; return [w / 2 * cos(a), -d / 2 * sin(a)] }
  }

  /// Throw pillow standing in the xy plane: plump middle, pinched corners, slightly hollow sides.
  static func pillow(w: Float, h: Float, d: Float, n: Int = 9, pinch: Float = 0.07) -> Solid {
    var p: [V3] = [], uv: [V2] = [], t: [UInt32] = []
    for side in [Float(1), -1] {
      let o = UInt32(p.count), m = UInt32(n + 1)
      for j in 0...n { for k in 0...n {
        // Sine spacing puts more vertices near the seam, where the curve is tight.
        let u = sin((Float(k) / Float(n) - 0.5) * .pi), v = sin((Float(j) / Float(n) - 0.5) * .pi)
        let x = w / 2 * u * (1 - pinch * (1 - v * v)), y = h / 2 * v * (1 - pinch * (1 - u * u))
        p.append([x, y, side * d / 2 * pow(max(0, (1 - u * u) * (1 - v * v)), 0.42)]); uv.append([x * side, y])
      } }
      for j in 0..<UInt32(n) { for k in 0..<UInt32(n) {
        let a = o + j * m + k
        t += side > 0 ? [a, a + 1, a + m + 1, a, a + m + 1, a + m] : [a, a + m + 1, a + 1, a, a + m, a + m + 1]
      } }
    }
    return .smooth(p, uv, t, crease: 75)
  }
}
