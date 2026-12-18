import DesignCore
import Foundation
import simd

// Stylised dolls: oversized heads, painted faces, hair in separate locks. Modelled in decimetres (about 2.8 tall) so that
// small features survive vertex welding, then fitted to size.

/// Head whose front can be painted on: features are thin patches that follow its surface.
private struct DollHead {
  var c: V3, r: V3, soft = false
  private func s(_ t: Float) -> Float { let u = clamp((0.15 - t) / 1.1, 0, 1); return u * u * (3 - 2 * u) }
  /// Half width and half depth at height `t`, from -1 at the chin to 1 on top. Full cheeks, small chin.
  func half(_ t: Float) -> V2 {
    let e = sqrt(max(0, 1 - t * t)), cheek = 0.05 * exp(-pow((t + 0.22) / 0.26, 2))
    return [r.x * e * (1 + cheek - (soft ? 0.12 : 0.31) * s(t)), r.z * e * (1 - 0.1 * s(t))]
  }
  func front(_ x: Float, _ y: Float, _ lift: Float = 0) -> V3 {
    let h = half(clamp(y / r.y, -0.999, 0.999)), u = clamp(x / max(h.x, 1e-4), -0.98, 0.98), n: Float = soft ? 0.016 : 0.03
    let nose = n * exp(-pow(x / 0.03, 2) - pow((y + 0.1) / (soft ? 0.03 : 0.042), 2))
    return c + [x, y, h.y * sqrt(1 - u * u) + nose + lift]
  }
  /// Point on the scalp. `a` is the angle from straight ahead.
  func scalp(_ a: Float, _ t: Float, _ off: Float) -> V3 { let h = half(t); return c + [(h.x + off) * sin(a), t * r.y + off * max(0, t), (h.y + off) * cos(a)] }

  var skin: Solid {
    let n = 44, m = 30; var rings: [[V3]] = []
    for j in 0...m {
      let t = -cos(Float(j) / Float(m) * .pi)
      rings.append((0..<n).map { k in // closer together across the face
        let v = Float(k) / Float(n) * 2 - 1, a = .pi * (0.55 * v + 0.45 * v * v * v), p = scalp(a, t, 0)
        return cos(a) > 0.2 ? front(p.x - c.x, t * r.y) : p
      })
    }
    return .loft(rings, capStart: false, capEnd: false, crease: 180)
  }
  /// Patch between two curves over x0...x1.
  func patch(_ x0: Float, _ x1: Float, _ nx: Int, _ ny: Int, lift: Float, bulge: Float = 0, _ lo: (Float) -> Float, _ hi: (Float) -> Float) -> Solid {
    var p: [V3] = [], uv: [V2] = [], t: [UInt32] = []
    for j in 0...ny { for i in 0...nx {
      let x = (x0 + x1) / 2 + (x1 - x0) / 2 * sin((Float(i) / Float(nx) - 0.5) * .pi), v = Float(j) / Float(ny), a = lo(x), b = max(hi(x), a), y = mix(a, b, v)
      p.append(front(x, y, lift + bulge * sin(v * .pi) * min(1, (b - a) / 0.02))); uv.append([x, y])
    } }
    let w = UInt32(nx + 1)
    for j in 0..<UInt32(ny) { for i in 0..<UInt32(nx) { let a = j * w + i; t += [a, a + 1, a + w + 1, a, a + w + 1, a + w] } }
    return .smooth(p, uv, t, crease: 180)
  }
  func disc(_ x: Float, _ y: Float, _ r: Float, lift: Float, lo: (Float) -> Float = { _ in -9 }, hi: (Float) -> Float = { _ in 9 }) -> Solid {
    patch(x - r, x + r, 14, 4, lift: lift) { u in max(lo(u), y - sqrt(max(0, r * r - (u - x) * (u - x)))) } _: { u in min(hi(u), y + sqrt(max(0, r * r - (u - x) * (u - x)))) }
  }
}

private struct DollMaker {
  var m = Model(), head: DollHead

  // MARK: Face

  mutating func face() {
    let h = head, soft = h.soft; m.add(Channel.skin, h.skin)
    for q in [Float(-1), 1] {
      // v runs from the inner corner (-1) to the outer (1).
      let ex: Float = soft ? 0.15 : 0.163, ey: Float = soft ? 0.0 : -0.005, w: Float = soft ? 0.082 : 0.112, tilt: Float = soft ? 0 : 0.019
      let v = { (x: Float) -> Float in (q * x - ex) / w }, arc = { (v: Float, e: Float) -> Float in pow(max(0, 1 - v * v), e) }
      let up = { (x: Float) -> Float in let u = v(x); return ey + tilt * u + (soft ? 0.105 * arc(u, 0.5) : 0.088 * arc(u, 0.62) * (1 + 0.12 * u)) }
      let lo = { (x: Float) -> Float in let u = v(x); return ey + tilt * u - (soft ? 0.09 * arc(u, 0.5) : 0.058 * arc(u, 0.75)) }
      func span(_ a: Float, _ b: Float) -> (Float, Float) { let p = q * (ex + a * w), r = q * (ex + b * w); return (min(p, r), max(p, r)) }
      let (x0, x1) = span(-1, 1)
      if !soft {
        let (a, b) = span(-1.02, 1.02)
        m.add(Channel.makeup, h.patch(a, b, 18, 3, lift: 0.003) { up($0) - 0.01 } _: { x in let u = v(x); return up(x) + 0.062 * arc(clamp(u / 1.02, -1, 1), 0.7) * (0.8 + 0.25 * u) })
      }
      m.add(Channel.eyeWhite, h.patch(x0, x1, 18, 5, lift: 0.005, lo, up))
      let ix = q * (ex - 0.004), iy = ey + (soft ? 0.004 : 0.012), ir: Float = soft ? 0.086 : 0.077, top = { (x: Float) -> Float in up(x) - 0.002 }
      m.add(Channel.lashes, h.disc(ix, iy, ir, lift: 0.009, lo: lo, hi: top)); m.add(Channel.eyes, h.disc(ix, iy - 0.003, ir * 0.87, lift: 0.013, lo: lo, hi: top)); m.add(Channel.lashes, h.disc(ix, iy + 0.004, ir * 0.5, lift: 0.017, lo: lo, hi: top))
      m.add(Channel.eyeWhite, h.disc(ix - 0.022, iy + 0.026, 0.0175, lift: 0.021, hi: top)); m.add(Channel.eyeWhite, h.disc(ix + 0.024, iy - 0.022, 0.0095, lift: 0.021, lo: lo))
      // Lash line, thicker outwards, ending in a flick.
      let end: Float = soft ? 1.0 : 1.24, (l0, l1) = span(-1, end)
      let low = { (x: Float) -> Float in let u = v(x); return u <= 1 ? up(x) - 0.007 : ey + tilt + (u - 1) * 0.15 }
      let high = { (x: Float) -> Float in let u = v(x); return u <= 1 ? up(x) + 0.008 + 0.011 * (u + 1) / 2 : mix(ey + tilt + 0.02, ey + tilt + (end - 1) * 0.15, (u - 1) / max(0.01, end - 1)) }
      m.add(Channel.lashes, h.patch(l0, l1, 24, 2, lift: 0.024, low, high))
      for (u, l, lean) in soft ? [(Float(0.35), Float(0.04), Float(0.5)), (0.65, 0.045, 0.8), (0.88, 0.045, 1.1)] : [(-0.1, 0.034, 0.1), (0.22, 0.042, 0.35), (0.5, 0.05, 0.6), (0.76, 0.054, 0.85), (0.96, 0.05, 1.05)] {
        let bx = ex + u * w, by = up(q * bx) + 0.006, d: Float = 0.013, p = [V2(bx - d, by), V2(bx + d, by - 0.004), V2(bx + l * sin(lean), by + l * cos(lean))].map { h.front(q * $0.x, $0.y, 0.026) }
        m.add(Channel.lashes, .smooth(q > 0 ? p : [p[1], p[0], p[2]], [[0, 0], [0.01, 0], [0, 0.01]], [0, 1, 2], crease: 180))
      }
      if !soft { let (a, b) = span(0.0, 1.0); m.add(Channel.lashes, h.patch(a, b, 12, 1, lift: 0.01) { lo($0) - 0.0075 } _: { lo($0) + 0.001 }) }
      // Brow.
      let (b0, b1) = span(soft ? -0.6 : -0.85, soft ? 0.7 : 1.12), by: Float = ey + (soft ? 0.17 : 0.163)
      let brow = { (x: Float) -> Float in let u = v(x); return soft ? by - 0.035 * u * u : by + 0.004 * u - 0.026 * (u - 0.2) * (u - 0.2) }
      m.add(Channel.hair, h.patch(b0, b1, 12, 1, lift: 0.005) { brow($0) - 0.009 * (1.1 - 0.75 * max(0, v($0))) } _: { brow($0) + 0.009 * (1.1 - 0.75 * max(0, v($0))) })
      if soft { m.add(Channel.makeup, h.disc(q * 0.235, -0.125, 0.045, lift: 0.004)) }
    }
    if soft {
      let smile = { (x: Float) -> Float in -0.185 + 0.035 * pow(x / 0.065, 2) }
      m.add(Channel.lashes, h.patch(-0.065, 0.065, 14, 1, lift: 0.005) { smile($0) - 0.006 } _: { smile($0) + 0.005 })
    } else {
      let y: Float = -0.208, w: Float = 0.078, u = { (x: Float) -> Float in clamp(x / w, -1, 1) }, line = { (x: Float) -> Float in y + 0.02 * u(x) * u(x) }
      m.add(Channel.makeup, h.patch(-w, w, 18, 4, lift: 0.003, bulge: 0.02, line) { x in let a = abs(u(x)); return line(x) + 0.036 * (1 - pow(a, 1.5)) - 0.011 * exp(-pow(a / 0.2, 2)) })
      m.add(Channel.makeup, h.patch(-w * 0.94, w * 0.94, 18, 4, lift: 0.003, bulge: 0.028, { x in line(x) - 0.046 * pow(max(0, 1 - pow(u(x) / 0.94, 2)), 0.7) }, line))
      m.add(Channel.lashes, h.patch(-w, w, 14, 1, lift: 0.009) { line($0) - 0.0028 * (1.2 - abs(u($0))) } _: { line($0) + 0.0028 * (1.2 - abs(u($0))) })
      m.add(Channel.eyeWhite, h.disc(-0.02, y - 0.02, 0.006, lift: 0.034))
    }
    for q in [Float(-1), 1] {
      m.add(Channel.skin, Solid.ball([0.03, 0.062, 0.045], 12).moved(h.c + [q * h.r.x * 0.99, -0.04, -0.02]))
      if !soft { m.add(Channel.accent, Solid.torus(0.058, 0.011, 18, 6).turned(x: .pi / 2, y: 0.5 * q).moved(h.c + [q * (h.r.x * 1.02), -0.17, 0.0])) }
    }
  }

  // MARK: Hair

  /// Lowest point of the hair at each angle: high over the face, down to the nape.
  private func hairline(_ a: Float) -> Float {
    let b = abs(atan2(sin(a), cos(a))), k: [V2] = [[0, 0.6], [0.5, 0.56], [0.95, 0.3], [1.25, -0.02], [1.6, -0.2], [2.1, -0.6], [.pi, -0.72]]
    for j in 1..<k.count where b <= k[j].x { let u = (b - k[j - 1].x) / (k[j].x - k[j - 1].x); return mix(k[j - 1].y, k[j].y, u * u * (3 - 2 * u)) }
    return -0.72
  }
  private mutating func cap(_ thick: Float) {
    let n = 72, rows = 10, part: Float = 0.1; var rings: [[V3]] = []
    for j in -1...rows {
      rings.append((0..<n).map { k in
        let a = Float(k) / Float(n) * 2 * .pi, v = Float(max(j, 0)) / Float(rows), t = mix(hairline(a), 1, 1 - pow(1 - v, 1.5)), q = head.scalp(a, t, 0)
        let valley = exp(-pow((q.x - head.c.x - part) / 0.022, 2)) * (cos(a) > -0.2 ? 1 : 0)
        return head.scalp(a, t, j < 0 ? -0.012 : thick * (j == 0 ? 0.55 : 1) * (1 - 0.55 * valley) + 0.007 * cos(a * 18))
      })
    }
    m.add(Channel.hair, .loft(rings, capStart: false, capEnd: true, crease: 70))
  }
  /// One lock: a flattened tube that swells and then tapers to a point.
  private mutating func lock(_ p: [V3], out: V3, wide: Float, thick: Float, blunt: Bool = false) {
    m.add(Channel.hair, Solid.tube(p, 7, up: out, crease: 48) { t in let s = min(1, 0.45 + t * 3) * (blunt ? 1 - 0.45 * pow(t, 8) : max(0.08, 1 - pow(t, 3) * 0.95)); return [thick * s, wide * s] })
  }
  /// Hair hanging free from the head, ending at height `end`. `wave` is the size of the curls.
  private mutating func falling(end: Float, wave: Float, flare: Float, blunt: Bool) {
    let n = 18
    for k in 0..<n {
      let a = mix(1.2, 2 * .pi - 1.2, Float(k) / Float(n - 1)), side = abs(sin(a)), back = max(0, -cos(a)), ph = Float(k) * 2.1, e = end + (blunt ? 0 : 0.1 * sin(Float(k) * 1.7)), y0 = head.c.y - 0.22 * head.r.y
      var p = [Float(0.8), 0.5, 0.15].map { head.scalp(a, max($0, hairline(a) + 0.04), 0.05) }
      let steps = 9
      for j in 0...steps {
        let s = Float(j) / Float(steps), y = mix(y0, e, s), settle = min(1, s * 2.2)
        let rx = head.r.x + 0.06 + flare * s * side - (blunt ? 0.07 * pow(s, 3) : 0), rz = head.r.z + 0.05 - (blunt ? 0.06 * pow(s, 3) : settle * 0.13 * back), w = wave * min(1, s * 3)
        p.append([head.c.x + rx * sin(a) + w * cos(s * 9 + ph) * 0.6, y, head.c.z + rz * cos(a) + w * sin(s * 9 + ph)])
      }
      lock(p, out: [sin(a), 0, cos(a)], wide: 0.105, thick: 0.052, blunt: blunt)
    }
  }
  /// Strands swept from the parting across the forehead, down to `end` beside the face.
  private mutating func fringe(end: Float) {
    for q in [Float(-1), 1] { for k in 0..<3 {
      let f = Float(k), from: Float = 0.28 + 0.02 * f, s = q > 0 ? Float(0.9) : 1
      var p: [V3] = []; for j in 0...5 { let u = Float(j) / 5, a = q * mix(from * (q > 0 ? 1.1 : -0.6), 1.08 + 0.1 * f, u); p.append(head.scalp(a, mix(0.86 + 0.03 * f, max(0.2 - 0.05 * f, hairline(a) - 0.06), u * u * s + u * (1 - s)), 0.052 + 0.02 * sin(u * .pi))) }
      if k == 0 { let l = p.last!; p += [[l.x + q * 0.035, mix(l.y, end, 0.4), l.z + 0.02], [l.x + q * 0.03, mix(l.y, end, 0.75), l.z + 0.045], [l.x - q * 0.01, end, l.z + 0.05]] }
      lock(p, out: unit([q * 0.7, 0.6, 0.6]), wide: 0.062, thick: 0.026)
    } }
  }
  /// Gathered hair from a tie at `b`, rising towards `d` and then falling `length`.
  private mutating func tail(_ b: V3, _ d: V3, length: Float, full: Float, wave: Float) {
    m.add(Channel.accent, Solid.torus(0.075, 0.03, 20, 8).turned(simd_quatf(from: [0, 1, 0], to: unit(d))).moved(b))
    let n = 10
    for k in 0..<n {
      let a = Float(k) / Float(n) * 2 * .pi, o = V3(cos(a), 0, sin(a)), ph = Float(k) * 1.9; var p = [b - d * 0.02]
      // Up and over like a fountain, then down.
      for j in 1...6 { let u = Float(j) / 6; p.append(b + d * (0.24 * sin(u * .pi * 0.55)) + [0, 0.11 * sin(u * .pi * 0.95) - 0.1 * u * u * u, 0] + o * (full * (1 - cos(u * .pi / 2)) * 1.05)) }
      let crest = p.last!
      for j in 1...7 { let u = Float(j) / 7, w = wave * u; p.append(crest - o * (full * 0.55 * u * u) + [w * sin(u * 8 + ph), -length * pow(u, 1.15), w * cos(u * 8 + ph)]) }
      lock(p, out: o, wide: 0.085, thick: 0.05)
    }
    m.add(Channel.hair, Solid.ball([full * 0.8, 0.13, full * 0.8], 18).moved(b + d * 0.2 + [0, 0.04, 0]))
  }
  mutating func hair(_ style: String) {
    let c = head.c, r = head.r
    switch style {
    case "ponytail": cap(0.035); fringe(end: c.y - 0.36); tail(c + [0, r.y + 0.0, -0.17], unit([0, 0.8, -0.75]), length: 1.25, full: 0.17, wave: 0.035)
    case "pigtails": cap(0.035); fringe(end: c.y - 0.3); for q in [Float(-1), 1] { tail(c + [q * r.x * 0.8, r.y * 0.66, -0.08], unit([q, 0.62, -0.1]), length: head.soft ? 0.72 : 1.0, full: 0.13, wave: 0.03) }
    case "buns":
      cap(0.035); fringe(end: c.y - 0.42)
      for q in [Float(-1), 1] {
        let b = c + [q * r.x * 0.66, r.y * 0.98, -0.06]; m.add(Channel.hair, Solid.ball([0.165, 0.15, 0.165], 18).moved(b)); m.add(Channel.accent, Solid.torus(0.115, 0.03, 22, 8).turned(z: -q * 0.45).moved(b - [q * 0.055, 0.105, 0]))
        m.add(Channel.hair, .tube((0...30).map { let s = Float($0) / 30, a = s * 4.2 * .pi, w = 0.155 * cos(s * 1.35); return b + [w * cos(a), -0.03 + 0.17 * sin(s * 1.35), w * sin(a)] }, 7) { t in V2(repeating: 0.034 * (1 - 0.4 * t)) })
      }
    case "curls":
      cap(0.05); let n = 115
      for k in 0..<n {
        let t = 1 - (Float(k) + 0.5) / Float(n) * 1.75, a = Float(k) * 2.39996
        guard t > hairline(a) + 0.02 else { continue }
        m.add(Channel.hair, Solid.ball(V3(repeating: 0.094 + 0.014 * sin(Float(k) * 2.7)), 10).moved(head.scalp(a, t, 0.13 + 0.05 * cos(Float(k) * 1.3))))
      }
    case "bob": cap(0.05); falling(end: c.y - r.y - 0.06, wave: 0, flare: 0.02, blunt: true); fringe(end: c.y - 0.35)
    case "straight": cap(0.05); falling(end: 1.12, wave: 0.004, flare: 0.04, blunt: true); fringe(end: c.y - 0.62)
    default: cap(0.05); falling(end: head.soft ? c.y - 0.95 : 1.18, wave: 0.045, flare: 0.14, blunt: false); fringe(end: c.y - 0.55)
    }
  }

  // MARK: Clothes

  /// Turned shape with `n` pleats that deepen where `amp` grows. Profile entries are radius, height, pleat depth.
  mutating func pleated(_ c: String, _ q: [V3], _ n: Int, flat: Float = 0.8, _ segs: Int? = nil) {
    let k = segs ?? n * 4
    let rings = q.map { e in (0..<k).map { j -> V3 in let a = Float(j) / Float(k) * 2 * .pi, r = e.x + e.z * cos(a * Float(n)); return [r * cos(a), e.y, -r * sin(a) * flat] } }
    m.add(c, .loft(rings.reversed(), capStart: false, capEnd: false, crease: 75))
  }
  mutating func turned(_ c: String, _ q: [V2], flat: Float = 0.76) { m.add(c, Solid.lathe(q, 28, crease: 50).scaled([1, 1, flat])) }
  mutating func limb(_ c: String, _ p: [V3], _ r: [Float], _ segs: Int = 12) {
    let n = Float(r.count - 1); m.add(c, Solid.tube(p, segs, crease: 70) { t in let u = t * n, k = min(Int(u), r.count - 2); return V2(repeating: mix(r[k], r[k + 1], u - Float(k))) })
  }
  static let hipArm: [V3] = [[0.17, 1.795, 0], [0.235, 1.75, 0], [0.315, 1.63, 0], [0.385, 1.52, 0.0], [0.36, 1.45, 0.03], [0.27, 1.38, 0.07], [0.2, 1.335, 0.1]]
  static let freeArm: [V3] = [[-0.17, 1.795, 0], [-0.23, 1.75, 0], [-0.285, 1.63, 0.0], [-0.33, 1.5, 0.01], [-0.36, 1.38, 0.03], [-0.385, 1.25, 0.05]]
  static func leg(_ q: Float) -> [V3] { [[q * 0.088, 1.27, 0], [q * 0.095, 1.05, 0.005], [q * 0.102, 0.85, 0.01], [q * 0.108, 0.68, 0.012], [q * 0.114, 0.5, 0], [q * 0.12, 0.33, -0.012], [q * 0.124, 0.16, -0.015]] }

  mutating func figure() {
    turned(Channel.skin, Solid.curvy([[0.11, 1.17], [0.172, 1.24], [0.178, 1.3], [0.142, 1.4], [0.116, 1.485], [0.132, 1.59], [0.152, 1.69], [0.162, 1.77], [0.13, 1.84], [0.066, 1.875], [0.056, 1.92], [0.056, 2.04]]))
    for q in [Float(-1), 1] { limb(Channel.skin, Self.leg(q), [0.094, 0.086, 0.07, 0.056, 0.06, 0.05, 0.038]) }
    for a in [Self.hipArm, Self.freeArm] { m.add(Channel.skin, Solid.ball([0.052, 0.05, 0.05], 12).moved(a[0] + [a[0].x > 0 ? 0.01 : -0.01, -0.01, 0])); limb(Channel.skin, a, [0.046, 0.045, 0.04, 0.037, 0.036, 0.031, 0.026], 10) }
    m.add(Channel.skin, Solid.ball([0.05, 0.034, 0.032], 10).turned(z: 0.5).moved(0.175, 1.318, 0.112)); m.add(Channel.skin, Solid.ball([0.032, 0.056, 0.034], 10).moved(-0.392, 1.2, 0.056))
    m.add(Channel.accent, Solid.torus(0.074, 0.0085, 24, 6).scaled([1, 1, 0.85]).turned(x: 0.22).moved(0, 1.885, 0.012)); m.add(Channel.accent, Solid.ball([0.018, 0.02, 0.012], 8).moved(0, 1.862, 0.08))
  }
  mutating func shoes(boot: Float) {
    for q in [Float(-1), 1] {
      let x = q * 0.126, a = Channel.accent, o = Solid.ellipse(0.17, 0.35, 24).map { V2($0.x * (1 + 0.12 * $0.y / 0.17), $0.y) }
      let turn = { (s: Solid) -> Solid in s.turned(y: q * 0.16).moved(x, 0, 0.045) }
      m.add(a, turn(.slab(o, y0: 0, y1: 0.052, bevel: 0.01))); m.add(Channel.eyeWhite, turn(.slab(o.map { $0 * 0.965 }, y0: 0.05, y1: 0.068, bevel: 0.002))); m.add(a, turn(.slab(o, y0: 0.066, y1: 0.1, bevel: 0.01)))
      m.add(a, turn(Solid.ball([0.074, 0.075, 0.115], 16).moved(0, 0.105, 0.05))); m.add(a, turn(Solid.ball([0.066, 0.085, 0.07], 14).moved(0, 0.12, -0.07)))
      let top = Self.leg(q).filter { $0.y < boot }, p = ([V3(x, boot, 0)] + top.map { $0 }), shaft = p.count > 1 ? p : [V3(x, boot, -0.012), V3(x, 0.16, -0.015)]
      var s = shaft; s[0] = [mix(q * 0.088, q * 0.124, (1.27 - boot) / 1.11), boot, 0]
      limb(a, s, boot > 0.6 ? [0.083, 0.076, 0.068, 0.058, 0.062] : [0.073, 0.062], 14)
      m.add(a, Solid.torus(boot > 0.6 ? 0.082 : 0.072, 0.015, 22, 7).moved(s[0]))
      for k in 0..<3 { m.add(Channel.eyeWhite, turn(Solid.box([-0.034, 0, 0], [0.034, 0.011, 0.008], 0.002).turned(x: -0.75).moved(0, 0.185 - Float(k) * 0.026, 0.062 + Float(k) * 0.032))) }
    }
  }
  mutating func handbag() {
    let p = V3(-0.4, 0.86, 0.06); m.add(Channel.accent, .soft(p + [-0.05, 0, -0.13], p + [0.05, 0.19, 0.13], r: 0.035, n: 3)); m.add(Channel.eyeWhite, Solid.ball([0.014, 0.022, 0.022], 10).moved(p + [-0.05, 0.12, 0]))
    m.add(Channel.accent, .tube((0...12).map { let a = Float($0) / 12 * .pi; return p + [0, 0.17 + 0.17 * sin(a), 0.085 * cos(a)] }, 0.012, 7))
  }
  mutating func sleeves(_ c: String, _ r: Float, cuff: String?) {
    for a in [Self.hipArm, Self.freeArm] {
      limb(c, Array(a.dropLast()), [r * 1.02, r * 1.08, r, r, r * 1.05, r * 0.9], 12); m.add(c, Solid.ball(V3(repeating: r * 1.05), 12).moved(a[0] + [a[0].x > 0 ? 0.012 : -0.012, -0.012, 0]))
      if let cuff { let e = a[a.count - 2], d = unit(a[a.count - 1] - e); m.add(cuff, Solid.torus(r * 0.74, 0.02, 16, 7).turned(simd_quatf(from: [0, 1, 0], to: d)).moved(e)) }
    }
  }
  mutating func bow(_ c: String, _ p: V3, _ k: Float) {
    for q in [Float(-1), 1] { m.add(c, Solid.ball([0.07 * k, 0.045 * k, 0.026 * k], 12).turned(z: q * 0.35).moved(p + [q * 0.062 * k, 0.012 * k, 0])) }; m.add(c, Solid.ball([0.022 * k, 0.026 * k, 0.026 * k], 10).moved(p + [0, 0, 0.01 * k]))
  }
  mutating func outfit(_ style: String) {
    let b = Channel.body, s = Channel.second, a = Channel.accent
    switch style {
    case "street":
      // Crop top, open bomber jacket, high-waisted flares.
      turned(a, Solid.curvy([[0.135, 1.56], [0.148, 1.6], [0.168, 1.7], [0.172, 1.775], [0.15, 1.81]])); turned(s, Solid.curvy([[0.1, 1.15], [0.19, 1.22], [0.196, 1.3], [0.158, 1.4], [0.133, 1.485], [0.134, 1.52]]) + [[0.12, 1.52]]); turned(a, [[0.137, 1.475], [0.147, 1.48], [0.147, 1.51], [0.137, 1.515]])
      for q in [Float(-1), 1] { limb(s, Self.leg(q), [0.108, 0.1, 0.088, 0.08, 0.095, 0.122, 0.16], 18) }
      let rings = [V2(0.2, 1.5), [0.225, 1.53], [0.225, 1.64], [0.222, 1.74], [0.2, 1.81], [0.14, 1.86]].map { e -> [V3] in
        let g: Float = 0.62, n = 22, arc = (0...n).map { mix(g, 2 * .pi - g, Float($0) / Float(n)) }, at = { (r: Float, u: Float) -> V3 in [r * sin(u), e.y, r * cos(u) * 0.82] }
        return arc.map { at(e.x, $0) } + arc.reversed().map { at(e.x - 0.03, $0) }
      }
      m.add(b, .loft(rings, crease: 60)); sleeves(b, 0.075, cuff: s)
      m.add(s, .tube((0...16).map { let u = mix(Float(0.6), 2 * .pi - 0.6, Float($0) / 16); return [0.165 * sin(u), 1.865, 0.145 * cos(u)] }, 10) { t in V2(repeating: 0.048 * (0.75 + 0.25 * sin(t * .pi))) }); shoes(boot: 0.26)
    case "skirt":
      turned(b, Solid.curvy([[0.135, 1.5], [0.158, 1.52], [0.165, 1.6], [0.176, 1.7], [0.18, 1.78], [0.145, 1.85], [0.09, 1.88]])); turned(s, [[0.1, 1.865], [0.112, 1.87], [0.108, 1.9], [0.088, 1.9]]); sleeves(b, 0.068, cuff: s); bow(s, [0, 1.8, 0.135], 0.8)
      turned(a, [[0.13, 1.44], [0.14, 1.445], [0.138, 1.495], [0.126, 1.5]]); pleated(s, [[0.134, 1.47, 0], [0.18, 1.36, 0.01], [0.3, 1.1, 0.02], [0.296, 1.09, 0.02], [0.17, 1.35, 0.01], [0.11, 1.46, 0]], 20); shoes(boot: 0.86)
    case "gown":
      turned(b, Solid.curvy([[0.2, 1.1], [0.198, 1.22], [0.19, 1.3], [0.155, 1.4], [0.13, 1.485], [0.146, 1.59], [0.17, 1.69], [0.176, 1.76]]) + [[0.15, 1.765]])
      pleated(b, [[0.198, 1.14, 0], [0.2, 0.9, 0.0], [0.215, 0.65, 0.004], [0.28, 0.4, 0.014], [0.4, 0.17, 0.028], [0.5, 0.0, 0.04], [0.48, 0.0, 0.04], [0.2, 0.4, 0.01], [0.1, 0.9, 0]], 16, flat: 0.86)
      pleated(s, [[0.2, 0.74, 0.004], [0.262, 0.6, 0.016], [0.36, 0.42, 0.03], [0.345, 0.41, 0.03], [0.22, 0.6, 0.01], [0.19, 0.72, 0]], 14, flat: 0.86)
      turned(a, [[0.13, 1.455], [0.143, 1.46], [0.143, 1.5], [0.13, 1.505]]); bow(s, [0.16, 1.46, 0.07], 1.2)
      for p in [Self.hipArm, Self.freeArm] { limb(a, Array(p.suffix(4)), [0.046, 0.045, 0.04, 0.034], 12) }
      m.add(a, Solid.ball([0.054, 0.038, 0.036], 10).turned(z: 0.5).moved(0.175, 1.318, 0.112)); m.add(a, Solid.ball([0.036, 0.06, 0.038], 10).moved(-0.392, 1.2, 0.056))
      for q in [Float(-1), 1] { m.add(s, Solid.ball([0.075, 0.07, 0.07], 14).moved(q * 0.225, 1.72, 0)) }
    default:
      // Party dress: fitted bodice, three tiers of ruffles, puff sleeves.
      turned(b, Solid.curvy([[0.126, 1.44], [0.13, 1.49], [0.146, 1.59], [0.17, 1.69], [0.176, 1.765]]) + [[0.15, 1.77]])
      pleated(s, [[0.2, 1.22, 0.01], [0.4, 0.99, 0.03], [0.39, 0.98, 0.03], [0.18, 1.2, 0.01]], 18); pleated(b, [[0.16, 1.34, 0.004], [0.36, 1.11, 0.028], [0.35, 1.1, 0.028], [0.15, 1.31, 0.004]], 18); pleated(s, [[0.124, 1.47, 0], [0.18, 1.39, 0.01], [0.3, 1.23, 0.024], [0.29, 1.22, 0.024], [0.14, 1.4, 0.004], [0.11, 1.46, 0]], 18)
      turned(a, [[0.126, 1.45], [0.141, 1.455], [0.141, 1.5], [0.128, 1.505]]); bow(a, [0, 1.478, 0.118], 1.15)
      for q in [Float(-1), 1] { m.add(s, Solid.ball([0.088, 0.08, 0.082], 16).moved(q * 0.225, 1.755, 0)); m.add(b, Solid.torus(0.05, 0.014, 16, 6).turned(z: q * 0.6).moved(q * 0.262, 1.69, 0)); bow(a, [q * 0.07, 1.77, 0.125], 0.0001 + 0.45) }
      shoes(boot: 0.3)
    }
  }
}

extension FurnitureBuilder {
  static func fashionDoll(_ s: Spec) -> Model {
    var d = DollMaker(head: DollHead(c: [0, 2.31, 0.015], r: [0.355, 0.385, 0.335]))
    d.figure(); d.outfit(s["outfit"]); if s["outfit"] != "gown" { d.handbag() }
    // The head is built to the body's scale, then enlarged from the neck.
    var top = DollMaker(head: d.head); top.face(); top.hair(s["hair"]); let neck = V3(0, 1.97, 0)
    d.m.add(top.m) { $0.moved(-neck).scaled(V3(repeating: 1.16)).moved(neck) }
    return finish(d.m, s)
  }
  /// Soft rag doll, sitting with its legs out in front.
  static func doll(_ s: Spec) -> Model {
    var d = DollMaker(head: DollHead(c: [0, 1.07, 0.02], r: [0.42, 0.41, 0.36], soft: true))
    d.turned(Channel.body, Solid.curvy([[0, 0], [0.34, 0], [0.4, 0.03], [0.36, 0.22], [0.27, 0.5], [0.2, 0.72], [0.15, 0.84], [0.1, 0.9]]), flat: 0.85)
    d.pleated(Channel.second, [[0.3, 0.22, 0], [0.46, 0.06, 0.02], [0.49, 0.0, 0.028], [0.44, 0.0, 0.02], [0.28, 0.12, 0]], 18, flat: 0.88)
    d.pleated(Channel.second, [[0.12, 0.9, 0], [0.25, 0.82, 0.02], [0.24, 0.8, 0.02], [0.1, 0.85, 0]], 14, flat: 0.9); d.bow(Channel.accent, [0, 0.8, 0.22], 1.4)
    for k in 0..<3 { d.m.add(Channel.accent, Solid.ball([0.022, 0.022, 0.014], 8).moved(0, 0.62 - 0.13 * Float(k), 0.2 + 0.035 * Float(k))) }
    for q in [Float(-1), 1] {
      d.limb(Channel.skin, [[q * 0.16, 0.12, 0.2], [q * 0.2, 0.12, 0.45], [q * 0.235, 0.115, 0.66]], [0.088, 0.084, 0.078], 14); d.limb(Channel.second, [[q * 0.214, 0.118, 0.53], [q * 0.238, 0.115, 0.68]], [0.09, 0.086], 14)
      d.m.add(Channel.accent, Solid.soft([-0.1, 0, 0], [0.1, 0.27, 0.15], r: 0.07, n: 4).turned(y: q * 0.12).moved(q * 0.245, 0, 0.66)); d.m.add(Channel.accent, Solid.torus(0.088, 0.014, 18, 6).turned(x: .pi / 2).moved(q * 0.228, 0.117, 0.62))
      d.m.add(Channel.body, Solid.ball([0.12, 0.11, 0.11], 14).moved(q * 0.2, 0.74, 0.01)); d.limb(Channel.skin, [[q * 0.22, 0.72, 0.02], [q * 0.34, 0.55, 0.09], [q * 0.37, 0.4, 0.2], [q * 0.33, 0.31, 0.3]], [0.062, 0.06, 0.058, 0.05], 12); d.m.add(Channel.skin, Solid.ball([0.068, 0.066, 0.068], 12).moved(q * 0.322, 0.295, 0.32))
    }
    // A short, squat body under a big head.
    var body = Model(); body.add(d.m) { $0.scaled([1, 0.8, 1]) }; d.m = body
    d.face(); d.hair(s["hair"]); if s["hair"] != "pigtails" && s["hair"] != "buns" { d.bow(Channel.accent, d.head.scalp(0.75, 0.72, 0.12), 1.7) }
    return finish(d.m, s)
  }
  private static func finish(_ m: Model, _ s: Spec) -> Model {
    var r = Model(); r.add(m) { q in var q = q; q.uv = q.uv.map { $0 * 0.1 }; return q } // patterns at real scale
    return r.fitted(s)
  }
}
