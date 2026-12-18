import Foundation
import simd

extension FurnitureBuilder {
  struct Bed {
    var top: Float, frame: Float, leg: Float = 0.12, head: Float = 0.08, headboard: Bool
    /// Beds too low for a headboard lie flat with pillows on top, so the pillow height is part of the total.
    init(_ s: Spec) {
      top = clamp(s.h - 0.14, 0.24, 0.56); frame = top - 0.2; headboard = s.h > top + 0.18
      if s["headboard"] == "padded" { head = 0.11 }
      if !headboard { head = 0.02 }
    }
  }

  static func bed(_ s: Spec) -> Model {
    var m = Model(); let b = Bed(s), x = s.w / 2, z0 = -s.d / 2, z1 = s.d / 2, style = s["headboard"], padded = style == "padded", soft: Float = padded ? 0.035 : 0.006
    // Frame rails with the mattress set into them.
    let rail: (V3, V3) -> Solid = { padded ? .soft($0, $1, r: soft, n: 1) : .box($0, $1, 0.006) }
    let zf = z0 + (b.headboard ? b.head * 0.6 : 0)
    m.add(Channel.body, rail([-x, b.leg, zf], [x, b.frame + 0.02, z1]))
    // Headboard.
    if b.headboard {
      let y0: Float = b.leg * 0.5
      switch style {
      case "padded":
        m.add(Channel.body, .soft([-x, y0, z0], [x, s.h, z0 + 0.06], r: 0.026, n: 1))
        let n = max(3, Int((s.w / 0.26).rounded()))
        for k in 0..<n {
          let a = mix(-x + 0.012, x - 0.012, Float(k) / Float(n)), c = mix(-x + 0.012, x - 0.012, Float(k + 1) / Float(n))
          m.add(Channel.body, .soft([a, b.top - 0.12, z0 + 0.03], [c, s.h - 0.012, z0 + b.head], r: 0.035, n: 1, puff: [0, 0, 0.014], hide: (2, -1)))
        }
      case "slats":
        for k in [Float(-1), 1] { m.add(Channel.body, .box([k * x, 0, z0], [k * (x - 0.055), s.h, z0 + 0.05], 0.006)) }
        for y in [s.h - 0.085, b.top - 0.02] { m.add(Channel.body, .box([-x + 0.05, y, z0 + 0.006], [x - 0.05, y + 0.06, z0 + 0.044], 0.006)) }
        let n = max(2, Int((s.w / 0.11).rounded()))
        for k in 1..<n { let p = mix(-x + 0.02, x - 0.02, Float(k) / Float(n)); m.add(Channel.body, .box([p - 0.014, b.top + 0.03, z0 + 0.014], [p + 0.014, s.h - 0.08, z0 + 0.036], 0.004)) }
      case "arch":
        let side = min(s.h - 0.18, max(b.top + 0.1, s.h - x * 0.62)), n = 18
        let o: [V2] = [[-x, y0], [x, y0]] + (0...n).map { let a = Float($0) / Float(n) * .pi; return V2(x * cos(a), side + (s.h - side) * sin(a)) }
        m.add(Channel.body, .plate(o, z0: z0, z1: z0 + 0.06, bevel: 0.02))
      default:
        m.add(Channel.body, .box([-x, y0, z0], [x, s.h, z0 + 0.04], 0.008))
        m.add(Channel.body, .box([-x, s.h - 0.06, z0 + 0.03], [x, s.h, z0 + 0.058], 0.006)); m.add(Channel.body, .box([-x, b.top - 0.1, z0 + 0.03], [-x + 0.07, s.h - 0.055, z0 + 0.058], 0.006)); m.add(Channel.body, .box([x - 0.07, b.top - 0.1, z0 + 0.03], [x, s.h - 0.055, z0 + 0.058], 0.006))
      }
    }
    for p in [V2(-x + 0.07, z0 + 0.12), V2(x - 0.07, z0 + 0.12), V2(-x + 0.07, z1 - 0.08), V2(x - 0.07, z1 - 0.08)] {
      m.add(Channel.body, padded ? .leg([p.x, b.leg + 0.01, p.y], [p.x * 1.02, 0, p.y], 0.026, 0.017) : .box([p.x - 0.028, 0, p.y - 0.028], [p.x + 0.028, b.leg + 0.01, p.y + 0.028], 0.005))
    }
    let inset: Float = padded ? 0.045 : 0.03, mx = x - inset, mz0 = z0 + b.head + 0.005, mz1 = z1 - inset
    bedding(&m, x0: -mx, x1: mx, z0: mz0, z1: mz1, y0: b.frame - 0.03, top: b.top, limit: s.h, blanket: s["blanket"] == "yes", drape: inset - 0.004)
    return m
  }

  /// Mattress, duvet with a folded-back edge, pillows against z0, and an optional throw over the foot.
  static func bedding(_ m: inout Model, x0: Float, x1: Float, z0: Float, z1: Float, y0: Float, top: Float, limit: Float, blanket: Bool, drape: Float, rows: Int = 2, fine: Bool = true) {
    let w = x1 - x0, d = z1 - z0, cx = (x0 + x1) / 2
    m.add(Channel.linen, .soft([x0, y0, z0], [x1, top, z1 - 0.004], r: 0.045, n: 1))
    // The duvet wraps over the sides and foot; a little waviness keeps it from looking like a slab.
    let start = z0 + min(0.62, d * 0.32), low = top - min(0.2, (top - y0) * 0.8)
    let duvet = Solid.soft([x0 - drape, low, start], [x1 + drape, top + 0.05, z1 + drape], r: 0.05, n: fine ? 2 : 1, cuts: fine ? 9 : 4, puff: [0, 0.022, 0], hide: (1, -1)).bent(crease: 90) { p in
      guard p.y > low + 0.01 else { return p }
      let u = (p.x - cx) / w, v = (p.z - start) / d
      let wave = sin(u * 9 + v * 4) * cos(v * 11 - u * 3) * 0.007 + sin(u * 21 + 1) * sin(v * 17) * 0.003
      let inner = min(1, min(0.5 - abs(u), v + 0.02) * 6 + 0.25)
      return [p.x, min(p.y + wave * max(0, inner), top + 0.056), p.z]
    }
    m.add(Channel.bedding, duvet)
    let fold = Solid.soft([x0 - drape - 0.003, top - 0.1, start - 0.1], [x1 + drape + 0.003, top + 0.066, start + 0.17], r: 0.04, n: fine ? 2 : 1, cuts: 4, puff: [0, 0.012, 0.004], hide: (1, -1))
    m.add(Channel.linen, fold)
    // Pillows lean in rows against the headboard.
    let wide = w > 1.25, n = wide ? 2 : 1, pw = min(wide ? w / 2 - 0.03 : 0.66, 0.86), flat = limit - top < 0.26, tall = flat ? 0.45 : min(0.45, limit - top + 0.07)
    for r in 0..<(flat ? 1 : rows) {
      for k in 0..<n {
        let px = wide ? cx + (Float(k) - 0.5) * (pw + 0.02) : cx, back = r == 0, lean: Float = flat ? -.pi / 2 : back ? -0.42 : -0.78
        let q = Solid.pillow(w: pw * (back ? 1 : 0.94), h: tall * (back ? 1 : 0.92), d: flat ? limit - top + 0.008 : 0.17, n: fine ? 6 : 5, pinch: 0.045).turned(x: lean, y: (Float(k) - 0.5) * 0.06), e = q.bounds
        m.add(Channel.linen, q.moved(px, top + 0.004 - e.lo.y - 0.012, z0 - e.lo.z + (back ? 0 : 0.15)))
      }
    }
    if blanket {
      let a = mix(start, z1, 0.56), b = mix(start, z1, 0.86)
      m.add(Channel.accent, Solid.soft([x0 - drape - 0.008, low + 0.015, a], [x1 + drape + 0.008, top + 0.064, b], r: 0.045, n: 2, cuts: 6, puff: [0, 0.018, 0.004], hide: (1, -1)).bent(crease: 90) { p in
        [p.x, p.y, p.z + 0.012 * sin(p.x * 7)] })
    }
  }

  struct Bunk { var upper: Float, lower: Float; init(_ s: Spec) { lower = min(0.42, s.h * 0.25); upper = s.h - 0.3 } }
  static func bunkBed(_ s: Spec) -> Model {
    var m = Model(); let b = Bunk(s), x = s.w / 2, z = s.d / 2, t: Float = 0.06
    for sx in [Float(-1), 1] { for sz in [Float(-1), 1] { m.add(Channel.body, .box([sx * x, 0, sz * z], [sx * (x - t), s.h, sz * (z - t)], 0.006)) } }
    for (k, top) in [b.lower, b.upper].enumerated() {
      let y0 = top - 0.24, y1 = top - 0.09
      for q in [Float(-1), 1] {
        m.add(Channel.body, .box([q * (x - 0.008), y0, -z + t], [q * (x - 0.036), y1, z - t], 0.004)); m.add(Channel.body, .box([-x + t, y0, q * (z - 0.008)], [x - t, y1, q * (z - 0.036)], 0.004))
      }
      m.add(Channel.body, .box([-x + 0.036, y0 + 0.02, -z + 0.036], [x - 0.036, y0 + 0.04, z - 0.036], 0))
      bedding(&m, x0: -x + 0.045, x1: x - 0.045, z0: -z + 0.05, z1: z - 0.05, y0: y0 + 0.04, top: top, limit: top + 0.24, blanket: false, drape: -0.006, rows: 1, fine: false)
      // Head and foot rails; the upper bunk also gets guard rails.
      for q in [Float(-1), 1] {
        for y in k == 0 ? [top + 0.12, top + 0.28] : [top + 0.1, s.h - 0.07] { m.add(Channel.body, .box([-x + t, y, q * (z - 0.02)], [x - t, y + 0.06, q * (z - 0.042)], 0.005)) }
      }
      if k == 1 {
        for q in [Float(-1), 1] { for y in [top + 0.1, s.h - 0.07] {
          m.add(Channel.body, .box([q * (x - 0.02), y, -z + t], [q * (x - 0.042), y + 0.06, q > 0 ? z - 0.55 : z - t], 0.005))
        } }
        m.add(Channel.body, .box([x - 0.02, b.upper - 0.1, z - 0.55], [x - 0.05, s.h, z - 0.5], 0.005))
      }
    }
    for zz in [z - 0.5, z - 0.09] { m.add(Channel.body, .box([x - 0.012, 0, zz - 0.0], [x + 0.02, b.upper + 0.05, zz + 0.035], 0.005)) }
    let n = max(3, Int(b.upper / 0.27))
    for k in 1...n { let y = b.upper * Float(k) / Float(n + 1) + 0.04; m.add(Channel.body, .box([x - 0.008, y, z - 0.47], [x + 0.016, y + 0.035, z - 0.08], 0.005)) }
    return s["side"] == "left" ? mirrored(m) : m
  }

  static func daybed(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, top: Float = min(0.46, s.h * 0.55), t: Float = 0.04
    func panel(_ turn: Bool, _ half: Float, _ place: (Solid) -> Solid) {
      m.add(Channel.body, place(.box([-half, s.h - 0.06, -t / 2], [half, s.h, t / 2], 0.008))); m.add(Channel.body, place(.box([-half, 0.16, -t / 2], [half, 0.24, t / 2], 0.006)))
      for k in [Float(-1), 1] { m.add(Channel.body, place(.box([k * half, 0, -t / 2 - 0.003], [k * (half - 0.05), s.h - 0.004, t / 2 + 0.003], 0.006))) }
      let n = max(2, Int((half * 2 / 0.12).rounded()))
      for j in 1..<n { let p = mix(-half + 0.03, half - 0.03, Float(j) / Float(n)); m.add(Channel.body, place(.box([p - 0.011, 0.23, -0.009], [p + 0.011, s.h - 0.055, 0.009], 0.003))) }
    }
    panel(false, x - t) { $0.moved(0, 0, -z + t / 2 + 0.003) }
    for k in [Float(-1), 1] { panel(true, z - 0.002) { $0.turned(y: .pi / 2).moved(k * (x - t / 2 - 0.003), 0, 0) } }
    m.add(Channel.body, .box([-x + t, 0.16, z - 0.035], [x - t, 0.29, z - 0.008], 0.006))
    m.add(Channel.bedding, .soft([-x + t + 0.01, 0.2, -z + t + 0.01], [x - t - 0.01, top, z - 0.01], r: 0.05, n: 3, puff: [0, 0.02, 0.004]))
    let n = 3, h = min(0.4, s.h - top + 0.02), w = (s.w - 2 * t) / Float(n)
    for k in 0..<n {
      let q = Solid.soft([-w / 2 + 0.012, 0, -0.07], [w / 2 - 0.012, h, 0.07], r: 0.05, puff: [0.01, 0.02, 0.045]).turned(x: -0.16), e = q.bounds
      m.add(Channel.bedding, q.moved(-x + t + w * (Float(k) + 0.5), top - e.lo.y - 0.012, -z + t - e.lo.z + 0.005))
    }
    if s["pillows"] == "yes" {
      for (k, a) in [(Float(-1), Float(0.4)), (1, 0.38), (0.22, 0.34)] {
        let h = min(a, s.h - top)
        m.add(Channel.accent, Solid.pillow(w: a, h: h, d: 0.14, n: 7).turned(x: -0.3, y: -k * 0.4).moved(k * (x - 0.3), top + h * 0.47, -z + 0.33))
      }
    }
    return m
  }

  static func crib(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, t: Float = 0.045, low: Float = 0.2, rail = s.h - 0.05
    for sx in [Float(-1), 1] { for sz in [Float(-1), 1] { m.add(Channel.body, .box([sx * x, 0, sz * z], [sx * (x - t), s.h, sz * (z - t)], 0.008)) } }
    for q in [Float(-1), 1] {
      for (a, b) in [(low, low + 0.05), (rail - 0.02, rail + 0.03)] {
        m.add(Channel.body, .box([-x + t, a, q * (z - 0.008)], [x - t, b, q * (z - 0.036)], 0.007)); m.add(Channel.body, .box([q * (x - 0.008), a, -z + t], [q * (x - 0.036), b, z - t], 0.007))
      }
      for (half, side) in [(x - t, false), (z - t, true)] {
        let n = max(2, Int((half * 2 / 0.085).rounded()))
        for k in 1..<n { let p = mix(-half, half, Float(k) / Float(n)), c = q * ((side ? x : z) - 0.022)
          let o = side ? V3(c, 0, p) : V3(p, 0, c)
          m.add(Channel.body, .box(o + [-0.0075, low + 0.045, -0.0075], o + [0.0075, rail - 0.015, 0.0075], 0.003)) }
      }
    }
    m.add(Channel.linen, .soft([-x + 0.045, low + 0.04, -z + 0.045], [x - 0.045, low + 0.17, z - 0.045], r: 0.035, puff: [0, 0.01, 0]))
    return m
  }
}
