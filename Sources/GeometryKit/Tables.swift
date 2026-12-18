import Foundation
import simd

extension FurnitureBuilder {
  /// Thickness of a table's top board.
  static func topThickness(_ s: Spec) -> Float { s.type.hasPrefix("dining_table") ? 0.036 : s.type.hasPrefix("desk") ? 0.028 : 0.03 }

  private static func topOutline(_ s: Spec) -> [V2] {
    let r: Float = switch s["corners"] { case "round": min(s.w, s.d) * 0.32; case "square": 0.004; default: 0.035 }
    return Solid.roundRect(s.w, s.d, r: r, r > 0.1 ? 8 : 4)
  }

  static func tableLegs(_ m: inout Model, _ style: String, w: Float, d: Float, y: Float, channel: String = Channel.legs, thick: Float = 0.025, round: Bool = false) {
    let k: Float = round ? 0.17 : 0
    let x = w / 2 - w * k - thick - 0.025, z = d / 2 - d * k - thick - 0.025
    switch style {
    case "square":
      let t = thick * 0.85
      for p in [V2(-x, -z), V2(x, -z), V2(-x, z), V2(x, z)] { m.add(channel, .box([p.x - t, 0, p.y - t], [p.x + t, y, p.y + t], 0.003)) }
      for s in [Float(-1), 1] {
        m.add(channel, .box([-x + t, y - 0.035, s * z - 0.01], [x - t, y, s * z + 0.01], 0.002)); m.add(channel, .box([s * x - 0.01, y - 0.035, -z + t], [s * x + 0.01, y, z - t], 0.002))
      }
    case "hairpin":
      for sx in [Float(-1), 1] { for sz in [Float(-1), 1] {
        let foot = V3(sx * (x + 0.012), 0.006, sz * (z + 0.012)), a = V3(sx * (x - 0.085), y - 0.004, sz * z), b = V3(sx * x, y - 0.004, sz * (z - 0.085))
        let spread = unit(a - b) * 0.009
        m.add(channel, .tube([a, foot + spread + [0, 0.012, 0], foot, foot - spread + [0, 0.012, 0], b], 0.0062, 6))
        m.add(channel, .box([sx * x - 0.055 - sx * 0.04, y - 0.004, sz * z - 0.055 - sz * 0.04], [sx * x + 0.055 - sx * 0.04, y, sz * z + 0.055 - sz * 0.04], 0))
      } }
    case "panel":
      let t = max(0.018, thick * 0.8), px = w / 2 - w * max(k, 0.09) - t
      for s in [Float(-1), 1] {
        // Tapered trestle end with an opening would cost triangles for little; a shaped board reads well.
        let half = d / 2 - d * k - 0.04, foot = half, neck = half * 0.8
        m.add(channel, Solid.plate([[-foot, 0], [foot, 0], [neck, y], [-neck, y]], z0: -t, z1: t, bevel: 0.006).turned(y: .pi / 2).moved(s * px, 0, 0))
      }
      m.add(channel, .box([-px, y * 0.3, -0.016], [px, y * 0.3 + min(0.11, y * 0.2), 0.016], 0.004))
    default:
      for sx in [Float(-1), 1] { for sz in [Float(-1), 1] {
        let out: Float = min(0.05, y * 0.09)
        m.add(channel, .leg([sx * (x - out), y, sz * (z - out * 0.6)], [sx * (x + 0.012), 0, sz * (z + 0.012)], thick, thick * 0.58, 10))
      } }
    }
  }

  static func table(_ s: Spec) -> Model {
    var m = Model(); let t = topThickness(s), y = s.h - t, round = s["corners"] == "round", dining = s.type.hasPrefix("dining_table"), legs = s["legs"]
    m.add(Channel.body, .slab(topOutline(s), y0: y, y1: s.h, bevel: 0.007, crease: 30))
    tableLegs(&m, legs, w: s.w, d: s.d, y: y + 0.002, thick: dining ? 0.034 : min(0.024, s.w * 0.04), round: round)
    if dining, legs == "tapered" || legs == "square" {
      let k: Float = round ? 0.17 : 0, x = s.w / 2 - s.w * k - 0.085, z = s.d / 2 - s.d * k - 0.08
      for q in [Float(-1), 1] {
        m.add(Channel.legs, .box([-x, y - 0.07, q * z - 0.011], [x, y, q * z + 0.011], 0.002)); m.add(Channel.legs, .box([q * x - 0.011, y - 0.07, -z], [q * x + 0.011, y, z], 0.002))
      }
    }
    if s["shelf"] == "yes", legs != "panel" {
      let k: Float = round ? 0.17 : 0.03, ys = shelfHeight(s), w = s.w * (1 - 2 * k) - 0.09, d = s.d * (1 - 2 * k) - 0.07
      m.add(Channel.body, .slab(Solid.roundRect(w, d, r: 0.02), y0: ys - 0.018, y1: ys, bevel: 0.005))
    }
    return m
  }
  static func shelfHeight(_ s: Spec) -> Float { s.type == "coffee_table_rect" ? s.h * 0.36 : s.h * 0.28 }

  static func roundTable(_ s: Spec) -> Model {
    var m = Model(); let t = topThickness(s), y = s.h - t, r = min(s.w, s.d) / 2, stretch = V3(s.w / (2 * r), 1, s.d / (2 * r)), base = s["base"]
    func add(_ c: String, _ q: Solid) { m.add(c, q.scaled(stretch)) }
    add(Channel.body, .slab(Solid.ellipse(2 * r, 2 * r, 44), y0: y, y1: s.h, bevel: 0.009))
    switch base {
    case "drum":
      add(Channel.legs, Solid.lathe([[0, 0], [r * 0.6, 0], [r * 0.6, y], [0, y]], 72).bent { p in
        let a = atan2(p.z, p.x), k = 1 - 0.028 * (1 - abs(cos(a * 12))); return [p.x * k, p.y, p.z * k] })
    case "tulip":
      add(Channel.legs, .lathe([[0, 0], [r * 0.5, 0], [r * 0.51, 0.008], [r * 0.44, 0.026], [r * 0.2, 0.06], [0.05, 0.16], [0.034, y * 0.45], [0.04, y * 0.75], [0.085, y - 0.05], [r * 0.34, y], [0, y]], 32, crease: 60))
    case "pedestal":
      if s.h < 0.6 {
        add(Channel.legs, .lathe([[0, 0], [r * 0.56, 0], [r * 0.56, 0.02], [r * 0.5, 0.032], [r * 0.2, 0.05], [r * 0.16, y * 0.5], [r * 0.24, y - 0.02], [r * 0.4, y], [0, y]], 28, crease: 50))
      } else {
        // Turned column on four curved feet.
        add(Channel.legs, .lathe([[0, 0.1], [0.045, 0.1], [0.062, 0.13], [0.062, 0.24], [0.05, 0.28], [0.046, 0.36], [0.046, y - 0.08], [0.1, y - 0.035], [0.1, y], [0, y]], 20, crease: 45))
        for k in 0..<4 {
          let a = (Float(k) + 0.5) * .pi / 2, u = V3(cos(a), 0, sin(a)), e = r * 0.56
          add(Channel.legs, .tube([u * 0.03 + [0, 0.2, 0], u * (e * 0.35) + [0, 0.17, 0], u * (e * 0.7) + [0, 0.085, 0], u * (e * 0.93) + [0, 0.03, 0], u * e + [0, 0.022, 0]], 8, up: [0, 1, 0]) { t in [mix(0.04, 0.02, t), mix(0.024, 0.022, t)] })
        }
      }
    default:
      let n = s.h < 0.6 ? 3 : 4, hip = r * 0.52, foot = r * 0.76, thick: Float = s.h < 0.6 ? 0.021 : 0.028
      for k in 0..<n {
        let a = (Float(k) + 0.5) / Float(n) * 2 * .pi
        add(Channel.legs, .leg([hip * cos(a), y + 0.002, hip * sin(a)], [foot * cos(a), 0, foot * sin(a)], thick, thick * 0.6, 12))
      }
      if n == 4 { add(Channel.legs, .lathe([[0, y - 0.06], [hip + 0.02, y - 0.06], [hip + 0.02, y], [0, y]], 28)) }
    }
    return m
  }

  /// Where the hanging drawer unit sits: x range, or nil.
  static func deskDrawers(_ s: Spec) -> ClosedRange<Float>? {
    guard s.type == "desk", s["drawers"] != "no" else { return nil }
    let w = min(0.4, s.w * 0.28), x = s.w / 2 - 0.05
    return s["drawers"] == "left" ? (-x)...(-x + w) : (x - w)...x
  }
  static func desk(_ s: Spec) -> Model {
    var m = Model(); let t = topThickness(s), y = s.h - t, z = s.d / 2
    m.add(Channel.body, .slab(topOutline(s), y0: y, y1: s.h, bevel: 0.006, crease: 30))
    if let r = deskDrawers(s) {
      let y0: Float = 0.13, zf = z - 0.06
      m.add(Channel.body, .box([r.lowerBound, y0, -z + 0.04], [r.upperBound, y + 0.002, zf]))
      let n = 3, h = (y - y0 - 0.006) / Float(n)
      for k in 0..<n {
        let a = y0 + 0.004 + Float(k) * h
        m.front(r.lowerBound + 0.004, r.upperBound - 0.004, a, a + h - 0.005, z: zf, style: "flat")
        m.handle("bar", x: (r.lowerBound + r.upperBound) / 2, y: a + h * 0.62, z: zf + 0.018, upright: false)
      }
      let cx = (r.lowerBound + r.upperBound) / 2
      var feet = Model(); feet.legs("tapered", w: r.upperBound - r.lowerBound, d: s.d - 0.1, y: y0, inset: 0.045, r: 0.018, splay: 0.015); m.add(feet) { $0.moved(cx, 0, -0.01) }
      // The far end stands on its own legs.
      var far = Model(); tableLegs(&far, s["legs"], w: s.w, d: s.d, y: y + 0.002, thick: 0.023)
      for c in far.order { m.add(c, far.solids[c]!.keeping { cx > 0 ? $0.x < 0 : $0.x > 0 }) }
    } else { tableLegs(&m, s["legs"], w: s.w, d: s.d, y: y + 0.002, thick: 0.023) }
    if s.type == "desk_compact" {
      let x = s.w / 2 - 0.11, n = 2
      m.add(Channel.body, .box([-x, y - 0.1, -z + 0.06], [x, y + 0.002, z - 0.05], 0.003))
      for k in 0..<n {
        let a = -x + 2 * x * Float(k) / Float(n), b = -x + 2 * x * Float(k + 1) / Float(n)
        m.front(a + 0.004, b - 0.004, y - 0.096, y - 0.006, z: z - 0.05, style: "flat", thick: 0.016); m.handle("knob", x: (a + b) / 2, y: y - 0.05, z: z - 0.034, upright: false)
      }
    }
    return m
  }
  static func standingDesk(_ s: Spec) -> Model {
    var m = Model(); let t = topThickness(s), y = s.h - t, x = s.w / 2 - 0.22, z = s.d / 2 - 0.05
    m.add(Channel.body, .slab(topOutline(s), y0: y, y1: s.h, bevel: 0.006, crease: 30))
    for k in [Float(-1), 1] {
      m.add(Channel.legs, .soft([k * x - 0.035, 0, -z], [k * x + 0.035, 0.032, z], r: 0.012))
      m.add(Channel.legs, .box([k * x - 0.034, 0.03, -0.052], [k * x + 0.034, y * 0.56, 0.052], 0.006))
      m.add(Channel.legs, .box([k * x - 0.027, y * 0.55, -0.043], [k * x + 0.027, y - 0.03, 0.043], 0.005))
      m.add(Channel.legs, .box([k * x - 0.03, y - 0.035, -z + 0.03], [k * x + 0.03, y + 0.002, z - 0.03], 0.004))
    }
    m.add(Channel.legs, .box([-x, y - 0.06, -0.05], [x, y - 0.015, 0.05], 0.004))
    m.add(Channel.legs, .box([x - 0.02, y - 0.022, z - 0.04], [x + 0.11, y + 0.002, z + 0.035], 0.004)) // height control
    return m
  }
  static let lDeskDepth: Float = 0.6
  static func lDesk(_ s: Spec) -> Model {
    var m = Model(); let t = topThickness(s), y = s.h - t, x = s.w / 2, z = s.d / 2, r = min(lDeskDepth, s.d * 0.6), q = min(lDeskDepth, s.w * 0.6)
    m.add(Channel.body, .slab([[-x, -z], [-x, -z + r], [x - q, -z + r], [x - q, z], [x, z], [x, -z]], y0: y, y1: s.h, bevel: 0.006, crease: 30))
    let style = s["legs"] == "panel" ? "square" : s["legs"]
    var run = Model(); tableLegs(&run, style, w: s.w, d: r, y: y + 0.002, thick: 0.023); m.add(run) { $0.moved(0, 0, -z + r / 2) }
    var ret = Model(); tableLegs(&ret, style, w: q, d: s.d, y: y + 0.002, thick: 0.023)
    for c in ret.order { m.add(c, ret.solids[c]!.keeping { $0.z > 0 }.moved(x - q / 2, 0, 0)) }
    return s["side"] == "left" ? mirrored(m) : m
  }
}

extension Solid {
  /// Keeps whole triangles whose three corners all pass.
  func keeping(_ f: (V3) -> Bool) -> Solid {
    var s = self; s.i = []
    for t in stride(from: 0, to: i.count, by: 3) where f(p[Int(i[t])]) && f(p[Int(i[t + 1])]) && f(p[Int(i[t + 2])]) { s.i += i[t..<(t + 3)] }
    var map: [UInt32: UInt32] = [:], out = Solid()
    for k in s.i {
      if let j = map[k] { out.i.append(j); continue }
      let j = UInt32(out.p.count); map[k] = j
      out.p.append(p[Int(k)]); out.n.append(n[Int(k)]); out.uv.append(uv[Int(k)]); out.i.append(j)
    }
    return out
  }
}
