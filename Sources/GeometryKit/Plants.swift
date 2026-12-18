import DesignCore
import Foundation
import simd

extension Solid {
  /// Two-sided leaf. Starts at the origin heading along +x, tilted up by `rise` radians and curling down by `droop` along its length.
  static func leaf(_ length: Float, _ width: Float, rise: Float, droop: Float, fold: Float = 0.25, segs: Int = 4, shape: (Float) -> Float = { sin(pow($0, 0.75) * .pi) }) -> Solid {
    var rows: [(V3, V3, Float)] = [], p = V3.zero
    for k in 0...segs {
      let t = Float(k) / Float(segs), a = rise - droop * t
      rows.append((p, V3(-sin(a), cos(a), 0), width / 2 * max(0.07, shape(t)))); p += V3(cos(a), sin(a), 0) * (length / Float(segs))
    }
    var s = Solid()
    for side in [Float(1), -1] {
      var q: [V3] = [], uv: [V2] = [], t: [UInt32] = []
      for (k, r) in rows.enumerated() {
        for e in [Float(-1), 0, 1] { q.append(r.0 + [0, 0, e * r.2] + r.1 * (abs(e) * r.2 * fold + side * 0.0006)); uv.append([Float(k) / Float(segs) * length, e * r.2]) }
      }
      for k in 0..<UInt32(segs) { for j in 0..<UInt32(2) {
        let a = k * 3 + j, b = a + 3
        t += side > 0 ? [a, a + 1, b + 1, a, b + 1, b] : [a, b + 1, a + 1, a, b, b + 1]
      } }
      s.append(.smooth(q, uv, t, crease: 60))
    }
    return s
  }
}

extension FurnitureBuilder {
  private static let golden: Float = 2.39996

  /// Pot of radius r and height h with soil just below the rim.
  private static func pot(_ m: inout Model, r: Float, h: Float, y: Float = 0, taper: Float = 0.74, rim: Bool = true, segs: Int = 28) {
    let t = max(0.006, r * 0.07)
    m.lathe(Channel.body, at: [0, y, 0], rim
      ? [[0, 0], [r * taper - 0.004, 0], [r * taper, 0.005], [r * 0.93, h * 0.8], [r, h * 0.8 + 0.003], [r, h - 0.004], [r - 0.004, h], [r - t, h], [r - t * 1.3, h * 0.86], [0, h * 0.86]]
      : [[0, 0], [r * taper * 0.8, 0], [r * taper, h * 0.04], [r * 0.95, h * 0.4], [r, h * 0.72], [r * 0.95, h - 0.004], [r * 0.93, h], [r * 0.93 - t, h], [r * 0.93 - t * 1.3, h * 0.86], [0, h * 0.86]], segs)
    m.lathe(Channel.soil, at: [0, y, 0], [[0, h * 0.8], [r * 0.88 - t, h * 0.8], [r * 0.86 - t, h * 0.89], [0, h * 0.92]], 16)
  }

  static func plant(_ s: Spec) -> Model {
    var m = Model(), g = SplitMix64(seed: 41); let r = min(s.w, s.d) / 2, kind = s["kind"]
    func rnd(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &g) }
    var leaves = Solid(), soil = Solid()
    switch s.type {
    case "plant_small":
      let pr = min(r * 0.62, s.h * 0.28), ph = min(s.h * 0.4, pr * 1.7); pot(&m, r: pr, h: ph, segs: 22)
      let y = ph * 0.9
      switch kind {
      case "snake": swords(&leaves, count: 9, spread: pr * 0.5, y: y, h: s.h - y, width: pr * 0.42, lean: 0.2, rnd)
      case "succulent":
        for k in 0..<26 { let t = Float(k) / 26, a = Float(k) * golden, l = mix(r * 0.5, r * 1.02, t)
          leaves.append(Solid.leaf(l, l * 0.42, rise: mix(1.35, 0.35, t), droop: -0.35, fold: 0.45, segs: 3) { $0 < 0.6 ? mix(0.55, 1, $0 / 0.6) : sqrt(max(0, 1 - pow(($0 - 0.6) / 0.4, 2))) }.turned(y: a).moved(0, y + mix(0.03, 0, t), 0)) }
      default:
        for k in 0..<17 {
          let t = Float(k) / 16, a = Float(k) * golden, top = mix(s.h - y - 0.012, (s.h - y) * 0.3, t), out = mix(r * 0.12, r * 0.78, sqrt(t)), tip = V3(out * cos(a), y + top, -out * sin(a))
          leaves.append(.tube([[0, y - 0.01, 0], tip * [0.45, 1, 0.45] - [0, top * 0.35, 0], tip], 0.0016, 4))
          let size = rnd(0.2, 0.27) * r * 2
          leaves.append(Solid.leaf(size, size, rise: 0.3, droop: 0.5, fold: -0.1, segs: 4) { sqrt(max(0, 1 - pow(2 * $0 - 1, 2))) }.moved(-size * 0.35, 0, 0).turned(y: a).moved(tip))
        }
      }
    case "plant_medium":
      let stand = s["stand"] == "yes" ? s.h * 0.19 : 0, pr = min(r * 0.56, s.h * 0.2), ph = pr * 1.55
      pot(&m, r: pr, h: ph, y: stand * 0.72, taper: 0.8, rim: false)
      if stand > 0 {
        for k in 0..<4 { let a = (Float(k) + 0.5) * .pi / 2, u = V2(cos(a), sin(a)) * (pr + 0.012); m.add(Channel.legs, .leg([u.x, stand * 0.72 + ph * 0.42, u.y], [u.x, 0, u.y], 0.0115, 0.0105, 8)) }
        for a in [Float(0.25), 0.75] { let u = V3(cos(a * .pi), 0, sin(a * .pi)) * (pr + 0.01); m.add(Channel.legs, .tube([u + [0, stand * 0.64, 0], -u + [0, stand * 0.64, 0]], 0.0085, 6)) }
      }
      let y = stand * 0.72 + ph * 0.88, tall = s.h - y
      switch kind {
      case "snake": swords(&leaves, count: 15, spread: pr * 0.55, y: y, h: tall, width: pr * 0.34, lean: 0.16, rnd)
      case "palm": fronds(&leaves, &soil, y: y, h: tall, r: r, count: 10, rnd)
      default:
        for k in 0..<19 {
          let t = Float(k) / 18, a = Float(k) * golden, top = mix(tall * 0.94, tall * 0.2, pow(t, 1.15)), out = mix(r * 0.1, r * 0.66, pow(t, 0.6)), tip = V3(out * cos(a), y + top, -out * sin(a))
          soilOrStem(&leaves, from: [0, y - 0.01, 0], to: tip)
          let l = mix(0.5, 0.78, t) * r * rnd(0.92, 1.1)
          leaves.append(monstera(l).turned(z: mix(0.55, -0.1, t)).turned(y: a).moved(tip))
        }
      }
    case "plant_hanging":
      let pr = r * 0.62, ph = pr * 1.05, py = s.h * 0.48
      m.lathe(Channel.body, at: [0, py, 0], [[0, 0], [pr * 0.35, 0.002], [pr * 0.78, ph * 0.25], [pr * 0.98, ph * 0.62], [pr, ph], [pr * 0.92, ph], [pr * 0.9, ph * 0.85], [0, ph * 0.85]], 26)
      m.lathe(Channel.soil, at: [0, py, 0], [[0, ph * 0.8], [pr * 0.88, ph * 0.8], [pr * 0.84, ph * 0.9], [0, ph * 0.93]], 16)
      for k in 0..<3 { let a = Float(k) / 3 * 2 * .pi + 0.4; m.add(Channel.hardware, .tube([[pr * 0.97 * cos(a), py + ph * 0.9, pr * 0.97 * sin(a)], [0, s.h - 0.045, 0]], 0.0028, 5)) }
      m.add(Channel.hardware, Solid.torus(0.016, 0.0035, 12, 5).turned(x: .pi / 2).moved(0, s.h - 0.02, 0)); m.add(Channel.hardware, .cylinder(0.008, y0: s.h - 0.055, y1: s.h - 0.035, 8))
      for k in 0..<13 {
        let a = Float(k) * golden, drop = py * rnd(0.35, 1.0) * (k % 4 == 0 ? 1 : 0.86), out = r * rnd(0.72, 0.86), n = 6
        let path = (0...n).map { j -> V3 in let t = Float(j) / Float(n); let q = pr * 0.5 + (out - pr * 0.5) * min(1, t * 2.4); return [q * cos(a + t * 0.35), py + ph * 0.9 + 0.05 * sin(min(1, t * 3) * .pi) - drop * 0.98 * pow(max(0, t - 0.18) / 0.82, 1.1) - (t > 0.18 ? ph * 0.15 * t : 0), -q * sin(a + t * 0.35)] }
        leaves.append(.tube(path, 0.0017, 4))
        for (j, p) in path.enumerated() where j > 0 { let l = r * rnd(0.26, 0.36); leaves.append(Solid.leaf(l, l * 0.8, rise: -0.5, droop: 0.7, fold: 0.15, segs: 3, shape: heart).turned(y: a + (j % 2 == 0 ? 0.9 : -0.9)).moved(p)) }
      }
      for k in 0..<16 { let a = Float(k) * golden + 0.3, l = r * rnd(0.3, 0.42), q = pr * rnd(0.05, 0.75); leaves.append(Solid.leaf(l, l * 0.8, rise: rnd(0.3, 0.9), droop: 0.9, fold: 0.15, segs: 3, shape: heart).turned(y: a).moved(q * cos(a), py + ph * 0.95 + rnd(0.0, 0.05), -q * sin(a))) }
    default: // tree
      let pr = min(r * 0.44, 0.2), ph = min(pr * 1.7, s.h * 0.2); pot(&m, r: pr, h: ph, taper: 0.82, rim: false)
      let y = ph * 0.9, tall = s.h - y
      switch kind {
      case "palm": fronds(&leaves, &soil, y: y, h: tall, r: r, count: 10, rnd)
      case "olive":
        let crown = V3(0, y + tall * 0.7, 0), cr = V3(r * 0.9, tall * 0.3, r * 0.9)
        soil.append(.tube([[0, y - 0.02, 0], [0.015, y + tall * 0.2, 0.01], [-0.012, y + tall * 0.42, 0], [0, crown.y, 0]], 8) { t in V2(repeating: mix(0.017, 0.008, t)) })
        for k in 0..<22 {
          let v = 1 - 2 * (Float(k) + 0.5) / 22, a = Float(k) * golden, q = sqrt(1 - v * v), dir = V3(q * cos(a), v, -q * sin(a)), tip = crown + dir * cr * rnd(0.72, 0.9)
          let start = V3(0, mix(y + tall * 0.42, crown.y + cr.y * 0.4, (v + 1) / 2), 0)
          if k % 2 == 0 { soil.append(.tube([start, mix3(start, tip, 0.6) + [0, 0.02, 0], tip], 0.0042, 4)) }
          for j in 0..<6 {
            let t = 0.45 + Float(j) * 0.11, p = mix3(start, tip, t), l = rnd(0.075, 0.1)
            leaves.append(Solid.leaf(l, l * 0.34, rise: rnd(-0.1, 0.9), droop: 0.3, fold: 0.2, segs: 2).turned(y: a + (j % 2 == 0 ? 1 : -1) * rnd(0.5, 1.2)).moved(p))
          }
        }
      default:
        soil.append(.tube([[0, y - 0.02, 0], [0.02, y + tall * 0.25, 0], [-0.01, y + tall * 0.55, 0.012], [0, y + tall * 0.86, 0]], 8) { t in V2(repeating: mix(0.019, 0.009, t)) })
        soil.append(.tube([[-0.005, y + tall * 0.42, 0.01], [r * 0.28, y + tall * 0.58, -r * 0.16], [r * 0.34, y + tall * 0.75, -r * 0.2]], 6) { t in V2(repeating: mix(0.01, 0.006, t)) })
        for k in 0..<46 {
          let t = Float(k) / 45, a = Float(k) * golden, side = k % 3 == 0, base = side ? V3(r * 0.32, y + tall * mix(0.82, 0.56, t), -r * 0.18) : V3(0, y + tall * mix(0.9, 0.34, t), 0)
          let l = (side ? 0.52 : 0.74) * r * mix(0.72, 1.05, sin(t * .pi)) * rnd(0.92, 1.08)
          leaves.append(Solid.leaf(l, l * 0.62, rise: mix(1.1, 0.1, t), droop: 0.85, fold: 0.2, segs: 4) { u in u < 0.62 ? mix(0.28, 1, sin(u / 0.62 * .pi / 2)) : sqrt(max(0, 1 - pow((u - 0.62) / 0.385, 2))) }.turned(y: a).moved(base))
        }
      }
    }
    // Foliage is random, so it is stretched to reach the stated size while the pot keeps its shape.
    let lo = leaves.bounds.lo.y
    m.add(Channel.soil, soil)
    m.add(Channel.leaves, leaves.fitted([-s.w / 2, s.type == "plant_hanging" ? 0 : lo, -s.d / 2], [s.w / 2, s.type == "plant_hanging" ? max(leaves.bounds.hi.y, 0.01) : s.h, s.d / 2]).bent(crease: 60) { $0 }) // thin folded leaves need fresh normals after an uneven stretch
    return m
  }
  private static func mix3(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
  private static func heart(_ t: Float) -> Float { t < 0.3 ? sqrt(max(0, 1 - pow((0.3 - t) / 0.33, 2))) : pow(max(0, (1 - t) / 0.7), 0.8) }
  private static func soilOrStem(_ s: inout Solid, from a: V3, to b: V3) {
    s.append(.tube([a, [mix(a.x, b.x, 0.3), mix(a.y, b.y, 0.6), mix(a.z, b.z, 0.3)], b], 0.0042, 5))
  }
  /// Broad leaf with the split edge of a monstera.
  private static func monstera(_ l: Float) -> Solid {
    let n = 9
    return Solid.leaf(l, l * 0.95, rise: 0.15, droop: 0.95, fold: 0.12, segs: n) { t in
      let k = Int((t * Float(n)).rounded())
      return heart(t) * (k > 2 && k < n - 1 && k % 2 == 1 ? 0.62 : 1)
    }
  }
  private static func swords(_ out: inout Solid, count: Int, spread: Float, y: Float, h: Float, width: Float, lean: Float, _ rnd: (Float, Float) -> Float) {
    for k in 0..<count {
      let t = Float(k) / Float(count), a = Float(k) * golden, l = h * mix(1.0, 0.5, t) * (k == 0 ? 1 : rnd(0.9, 1.05)), q = spread * sqrt(t)
      out.append(Solid.leaf(l, width, rise: .pi / 2 - lean * (0.3 + t), droop: lean * 0.6, fold: 0.35, segs: 5) { u in u < 0.45 ? mix(0.62, 1, u / 0.45) : pow(max(0, (1 - u) / 0.55), 0.62) }.turned(y: a).moved(q * cos(a), y - 0.01, -q * sin(a)))
    }
  }
  /// Arching stems with paired leaflets.
  private static func fronds(_ out: inout Solid, _ stems: inout Solid, y: Float, h: Float, r: Float, count: Int, _ rnd: (Float, Float) -> Float) {
    for k in 0..<count {
      let t = Float(k) / Float(count - 1), a = Float(k) * golden, reach = r * mix(0.35, 1, t), top = h * mix(1, 0.6, t), n = 7
      let path = (0...n).map { j -> V3 in let u = Float(j) / Float(n); return [0.012 + reach * pow(u, 1.5), y + top * (sin(u * .pi * mix(0.5, 0.62, t))), 0] }
      out.append(Solid.tube(path, 4) { u in V2(repeating: mix(0.0045, 0.0015, u)) }.turned(y: a))
      for j in 2...n { for side in [Float(-1), 1] {
        let u = Float(j) / Float(n), l = r * 0.42 * sin(mix(0.35, 0.92, u) * .pi) + 0.03
        let d = path[j] - path[j - 1], tilt = atan2(d.y, d.x)
        out.append(Solid.leaf(l, l * 0.17, rise: 0.15, droop: 0.8, fold: 0.3, segs: 2).turned(y: side * mix(1.25, 0.5, u)).turned(z: tilt * 0.6).moved(path[j]).turned(y: a))
        if j < n { let p = (path[j] + path[j + 1]) / 2; out.append(Solid.leaf(l, l * 0.17, rise: 0.15, droop: 0.8, fold: 0.3, segs: 2).turned(y: side * mix(1.2, 0.5, u)).turned(z: tilt * 0.6).moved(p).turned(y: a)) }
      } }
    }
  }
}
