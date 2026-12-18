import simd

// Pieces shared by several kinds of furniture.
extension Model {
  /// Four legs (more on long pieces) under a body whose underside is at `y`.
  mutating func legs(_ style: String, w: Float, d: Float, y: Float, channel: String = Channel.legs, inset: Float = 0.06, r: Float = 0.022, splay: Float = 0.03) {
    let x = w / 2 - inset, z = d / 2 - inset
    var spots: [V2] = [[-x, -z], [x, -z], [-x, z], [x, z]]
    if w > 2.1 { spots += [[0, -z], [0, z]] }
    switch style {
    case "plinth":
      add(channel, .box([-w / 2 + 0.03, 0, -d / 2 + 0.03], [w / 2 - 0.03, y + 0.005, d / 2 - 0.04]))
    case "metal":
      for x in w > 2.1 ? [-x, 0, x] : [-x, x] {
        let b: Float = 0.011
        add(channel, .box([x - b, 0, -z], [x + b, 2 * b, z], 0.003))
        for z in [-z, z] { add(channel, .box([x - b, 0, z - b], [x + b, y + 0.004, z + b], 0.003)) }
      }
    case "block":
      for p in spots { add(channel, .box([p.x - r * 1.3, 0, p.y - r * 1.3], [p.x + r * 1.3, y + 0.004, p.y + r * 1.3], 0.004)) }
    default:
      for p in spots {
        let out = V2(p.x == 0 ? 0 : p.x.sign == .minus ? -1 : 1, p.y.sign == .minus ? -1 : 1) * min(splay, y * 0.3)
        add(channel, .leg([p.x, y + 0.004, p.y], [p.x + out.x, 0, p.y + out.y], r, r * 0.58))
      }
    }
  }

  /// Door or drawer front. `z` is its back face; it is `thick` deep.
  mutating func front(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, z: Float, style: String, thick: Float = 0.018, channel: String = Channel.body) {
    let w = x1 - x0, h = y1 - y0
    switch style {
    case "shaker" where w > 0.16 && h > 0.14:
      let r = min(0.058, w * 0.18, h * 0.24)
      add(channel, .box([x0 + r - 0.003, y0 + r - 0.003, z], [x1 - r + 0.003, y1 - r + 0.003, z + thick * 0.15], 0))
      add(channel, .box([x0, y0, z], [x0 + r, y1, z + thick], 0.004)); add(channel, .box([x1 - r, y0, z], [x1, y1, z + thick], 0.004))
      add(channel, .box([x0 + r, y0, z], [x1 - r, y0 + r, z + thick], 0.004)); add(channel, .box([x0 + r, y1 - r, z], [x1 - r, y1, z + thick], 0.004))
    case "fluted": add(channel, .flutes(x0, x1, y0, y1, z: z, depth: thick))
    default: add(channel, .box([x0, y0, z], [x1, y1, z + thick], 0.0035))
    }
  }

  /// Bar or knob centred at (x, y), standing `depth` proud of z. Upright bars suit doors, level ones drawers.
  mutating func handle(_ style: String, x: Float, y: Float, z: Float, upright: Bool, length: Float = 0.14, channel: String = Channel.hardware) {
    switch style {
    case "bar":
      let l = length / 2, r: Float = 0.0055, d = Self.handleDepth
      let along: V3 = upright ? [0, 1, 0] : [1, 0, 0]
      let c = V3(x, y, z + d - r)
      add(channel, .box(c - along * l - V3(repeating: r) * (V3(repeating: 1) - along), c + along * l + V3(repeating: r) * (V3(repeating: 1) - along), 0.0025))
      for s in [Float(-0.7), 0.7] {
        let q = V3(x, y, z) + along * (l * s)
        add(channel, .box(q - V3(r, r, 0.002) * 0.8, q + V3(r * 0.8, r * 0.8, d - r), 0))
      }
    case "knob":
      add(channel, .lathe([[0.006, -0.002], [0.0055, 0.011], [0.014, 0.016], [0.0155, 0.021], [0.012, Self.handleDepth], [0, Self.handleDepth]], 12).turned(x: .pi / 2).moved(x, y, z))
    default: break
    }
  }
  static let handleDepth: Float = 0.026

  /// Turned knob, pot or bowl: shorthand for a lathe placed at a point.
  mutating func lathe(_ channel: String, at p: V3 = .zero, _ profile: [V2], _ segs: Int = 20) { add(channel, Solid.lathe(profile, segs).moved(p)) }
}

extension Solid {
  /// Panel with a row of rounded vertical ribs.
  static func flutes(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, z: Float, depth: Float, pitch: Float = 0.032) -> Solid {
    let n = max(2, Int(((x1 - x0) / pitch).rounded())), steps = 4
    var p: [V3] = [], uv: [V2] = [], t: [UInt32] = []
    for k in 0...(n * steps) {
      let f = Float(k) / Float(n * steps), x = mix(x0, x1, f), a = Float(k % steps) / Float(steps)
      let front = z + depth * (0.45 + 0.55 * sqrt(max(0, 1 - (2 * a - 1) * (2 * a - 1)) ))
      for v in [V3(x, y0, z), V3(x, y0, front), V3(x, y1, front), V3(x, y1, z)] { p.append(v) }
      uv += [[y0, -x], [y0, -x], [y1, -x], [y1, -x]]
    }
    for k in 0..<UInt32(n * steps) {
      let a = k * 4, b = a + 4
      for j in 0..<UInt32(3) { t += [a + j, b + j, b + j + 1, a + j, b + j + 1, a + j + 1] }
    }
    let e = UInt32(n * steps) * 4
    t += [0, 1, 2, 0, 2, 3, e, e + 2, e + 1, e, e + 3, e + 2]
    return .smooth(p, uv, t, crease: 50)
  }

  /// Flat curtain of upholstery: a soft panel curved around a vertical axis. `bow` is how far the sides come forward.
  static func curvedPanel(w: Float, y0: Float, y1: Float, thick: Float, bow: Float, r: Float, puff: Float = 0, cuts: Int = 6) -> Solid {
    soft([-w / 2, y0, 0], [w / 2, y1, thick], r: r, cuts: cuts, puff: [0, 0, puff]).bent { p in
      let u = p.x / (w / 2); return [p.x, p.y, p.z + bow * u * u]
    }
  }

  /// Seat cushion with any plan outline and a gently domed top.
  static func cushion(_ outline: [V2], y0: Float, y1: Float, r: Float, crown: Float) -> Solid {
    let turn = outline.indices.reduce(Float(0)) { let a = outline[$1], b = outline[($1 + 1) % outline.count]; return $0 + a.x * b.y - a.y * b.x }
    let o = turn > 0 ? Array(outline.reversed()) : outline, c = o.reduce(.zero, +) / Float(o.count), rim = y1 - crown
    func at(_ q: [V2], _ y: Float) -> [V3] { q.map { [$0.x, y, $0.y] } }
    let arc = (0...3).map { (k: Int) -> V2 in let a = Float(k) / 3 * .pi / 2; return [1 - sin(a), 1 - cos(a)] }
    let top = inset(o, r)
    var rings = arc.map { at(inset(o, r * $0.x), y0 + r * $0.y) } + arc.reversed().map { at(inset(o, r * $0.x), rim - r * $0.y) }
    for k in [Float(0.72), 0.4, 0.12] { rings.append(at(top.map { c + ($0 - c) * k }, rim + crown * (1 - k * k))) }
    return loft(rings, crease: 60)
  }

  /// Horseshoe wall, open at the front, whose top falls from `back` to `front`. Used for barrel and shell chairs.
  static func horseshoe(w: Float, d: Float, thick: Float, y0: Float, back: Float, front: Float, flare: Float = 0) -> Solid {
    let n = 9, r = w / 2, straight = max(0.02, d - r)
    func line(_ o: Float) -> [V2] { // from the right front, round the back, to the left front
      [V2(r - o, d / 2), V2(r - o, d / 2 - straight * 0.5)] + (0...n).map { let a = Float($0) / Float(n) * .pi; return V2((r - o) * cos(a), d / 2 - straight - (r - o) * sin(a)) } + [V2(-r + o, d / 2 - straight * 0.5), V2(-r + o, d / 2)]
    }
    let s = slab(line(0) + line(thick).reversed(), y0: 0, y1: 1, bevel: thick * 0.46, crease: 60)
    // The unit height keeps the rounded rim round only if it is undone before stretching.
    return s.bent(crease: 70) { p in
      let t = clamp((d / 2 - p.z) / d, 0, 1), ease = t * t * (3 - 2 * t), top = mix(front, back, ease), rim = thick * 0.46
      let y = p.y < 0.5 ? y0 + p.y : top - (1 - p.y)
      let k = clamp((y - y0) / max(0.01, back - y0), 0, 1) * flare
      return [p.x * (1 + k), max(y0, y), p.z - k * 0.5 * t * rim]
    }
  }
}
