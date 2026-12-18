import DesignCore
import Foundation
import simd

extension FurnitureBuilder {
  // MARK: Rugs

  static func rug(_ s: Spec) -> Model {
    var m = Model(); let round = s.type == "rug_round", edge = s["border"], band = min(0.09, min(s.w, s.d) * 0.07), fringe: Float = edge == "fringe" ? min(0.07, min(s.w, s.d) * 0.06) : 0
    func outline(_ w: Float, _ d: Float) -> [V2] { round ? Solid.ellipse(w, d, 56) : Solid.roundRect(w, d, r: 0.012, 2) }
    let w = s.w - (round ? 2 * fringe : 2 * fringe), d = s.d - (round ? 2 * fringe : 0), bevel = min(0.004, s.h * 0.4)
    if edge == "band" {
      m.add(Channel.border, .slab(outline(w, d), y0: 0, y1: s.h * 0.9, bevel: bevel))
      m.add(Channel.body, .slab(outline(w - 2 * band, d - 2 * band), y0: 0, y1: s.h, bevel: bevel * 0.6))
    } else { m.add(Channel.body, .slab(outline(w, d), y0: 0, y1: s.h, bevel: bevel)) }
    if fringe > 0 {
      let t = s.h * 0.35
      if round {
        let n = 72
        for k in 0..<n { let a = Float(k) / Float(n) * 2 * .pi
          m.add(Channel.border, Solid.box([-0.004, 0, 0], [0.004, t, fringe + 0.006], 0).turned(y: a).moved(sin(a) * (w / 2 - 0.006), 0, cos(a) * (d / 2 - 0.006))) }
      } else {
        let n = max(8, Int(d / 0.026))
        for q in [Float(-1), 1] { for k in 0..<n { let z = mix(-d / 2 + 0.01, d / 2 - 0.01, Float(k) / Float(n - 1)); m.add(Channel.border, .box([q * (w / 2 - 0.006), 0, z - 0.0045], [q * s.w / 2, t, z + 0.0045], 0)) } }
      }
    }
    return m
  }

  // MARK: Walls

  /// Frame of four rails round a w x h opening centred on x, standing on y = 0.
  private static func frame(_ m: inout Model, w: Float, h: Float, rail r: Float, z0: Float, z1: Float, channel: String = Channel.body, bevel: Float = 0.003) {
    let x = w / 2
    m.add(channel, .box([-x, 0, z0], [-x + r, h, z1], bevel)); m.add(channel, .box([x - r, 0, z0], [x, h, z1], bevel))
    m.add(channel, .box([-x + r, 0, z0], [x - r, r, z1], bevel)); m.add(channel, .box([-x + r, h - r, z0], [x - r, h, z1], bevel))
  }
  /// One flat rectangle facing +z, with its UVs starting at the lower left.
  private static func sheet(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, z: Float) -> Solid {
    Solid(p: [[x0, y0, z], [x1, y0, z], [x1, y1, z], [x0, y1, z]], n: Array(repeating: [0, 0, 1], count: 4), uv: [[0, 0], [x1 - x0, 0], [x1 - x0, y1 - y0], [0, y1 - y0]], i: [0, 1, 2, 0, 2, 3])
  }

  static func wallArt(_ s: Spec) -> Model {
    var m = Model(); let small = min(s.w, s.h), r = min(small * 0.16, s["frame"] == "wide" ? 0.045 : 0.02), z0 = -s.d / 2, z1 = s.d / 2, back = mix(z0, z1, 0.45)
    frame(&m, w: s.w, h: s.h, rail: r, z0: z0, z1: z1)
    m.add(Channel.body, .box([-s.w / 2 + r * 0.5, r * 0.5, z0], [s.w / 2 - r * 0.5, s.h - r * 0.5, back - 0.001], 0))
    let x = s.w / 2 - r, b = s["mat"] == "yes" ? small * 0.11 : 0
    if b > 0 {
      for q in [(-x, r, x, r + b), (-x, s.h - r - b, x, s.h - r), (-x, r + b, -x + b, s.h - r - b), (x - b, r + b, x, s.h - r - b)] { m.add(Channel.mat, sheet(q.0, q.2, q.1, q.3, z: back + 0.002)) }
    }
    m.add(Channel.picture, sheet(-x + b, x - b, r + b, s.h - r - b, z: back + 0.001))
    return m
  }

  private static func mirrorOutline(_ s: Spec) -> [V2] {
    switch s["shape"] {
    case "round": return Solid.ellipse(s.w, s.h, 48).map { [$0.x, $0.y + s.h / 2] }
    case "arch":
      let x = s.w / 2, side = max(0.02, s.h - x), n = 20
      return [[-x, 0], [x, 0]] + (0...n).map { let a = Float($0) / Float(n) * .pi; return V2(x * cos(a), side + (s.h - side) * sin(a)) }
    default: return Solid.roundRect(s.w, s.h, r: 0.02).map { [$0.x, $0.y + s.h / 2] }
    }
  }
  static func mirror(_ s: Spec) -> Model {
    var m = Model(); let floor = s.type == "floor_mirror", o = mirrorOutline(s), thick: Float = floor ? 0.035 : s.d, r = min(floor ? 0.035 : 0.02, s.w * 0.1)
    let turn = o.indices.reduce(Float(0)) { let a = o[$1], b = o[($1 + 1) % o.count]; return $0 + a.x * b.y - a.y * b.x }
    let cw = turn > 0 ? Array(o.reversed()) : o, inner = Solid.inset(cw.map { [$0.x, -$0.y] }.reversed(), r).map { V2($0.x, -$0.y) }
    var body = Model()
    body.add(Channel.body, .plate(o, z0: 0, z1: thick * 0.8, bevel: 0.004))
    // Raised rim: the outline, up, over and back down to the glass.
    let outer = Array(cw.map { V2($0.x, -$0.y) }.reversed()), lip = inner.map { V2($0.x, -$0.y) }
    let at = { (q: [V2], y: Float) -> [V3] in q.map { [$0.x, y, $0.y] } }
    body.add(Channel.body, Solid.loft([at(outer, thick * 0.7), at(outer, thick), at(lip, thick), at(lip, thick * 0.75)], capStart: false, capEnd: false).turned(x: .pi / 2))
    body.add(Channel.mirror, .plate(inner, z0: thick * 0.7, z1: thick * 0.86, bevel: 0.002))
    if floor {
      // Leans back so that the foot is at the front of the footprint and the top touches the wall.
      let lean = asin(clamp((s.d - thick) / s.h, 0.02, 0.35))
      m.add(body) { $0.turned(x: -lean) }
      let b = m.bounds; var t = Model(); t.add(m) { $0.moved(0, -b.lo.y, s.d / 2 - b.hi.z) }; return t
    }
    m.add(body) { $0.moved(0, 0, -s.d / 2) }
    return m
  }

  static func curtains(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, rod: Float = min(0.013, s.d * 0.12), yr = s.h - 0.03, deep = min(0.036, s.d * 0.3), closed = s["drawn"] == "closed", pw = closed ? x - 0.055 : min(x * 0.6, max(0.34, s.w * 0.23)), cz = s.d / 2 - deep - 0.006
    m.add(Channel.hardware, .tube([[-x + 0.03, yr, cz], [x - 0.03, yr, cz]], rod, 10))
    for q in [Float(-1), 1] {
      m.add(Channel.hardware, Solid.ball([0.026, 0.026, 0.026], 12).moved(q * (x - 0.026), yr, cz))
      m.add(Channel.hardware, .tube([[q * (x - 0.075), yr, cz], [q * (x - 0.075), yr, -s.d / 2]], rod * 0.7, 6))
    }
    for q in [Float(-1), 1] {
      // A wavy sheet: folds are crisp at the heading and looser at the hem.
      let folds = max(4, Int((pw / (closed ? 0.13 : 0.075)).rounded())), n = folds * 6, rows = 5
      func at(_ i: Int, _ j: Int, _ t: Float) -> V3 {
        let u = Float(i) / Float(n), v = Float(j) / Float(rows), gather = closed ? 1 : 1 - 0.1 * sin(v * .pi)
        let sway = (0.8 + 0.2 * (1 - v)) * deep * sin(u * Float(folds) * 2 * .pi + 0.5 * sin(v * 2.4) * (1 - v))
        let px = closed ? mix(0.005, pw, u) : x - 0.05 - pw * gather * (1 - u)
        return [q * px, mix(0.01, yr + 0.022, v), cz + sway + t]
      }
      var s2 = Solid()
      for side in [Float(1), -1] {
        var p: [V3] = [], uv: [V2] = [], t: [UInt32] = []
        for j in 0...rows { for i in 0...n { let v = at(i, j, side * 0.0015); p.append(v); uv.append([v.y, Float(i) / Float(n) * pw * 1.6]) } }
        for j in 0..<UInt32(rows) { for i in 0..<UInt32(n) { let a = j * UInt32(n + 1) + i, b = a + UInt32(n + 1)
          t += (side > 0) == (q > 0) ? [a, a + 1, b + 1, a, b + 1, b] : [a, b + 1, a + 1, a, b, b + 1] } }
        s2.append(.smooth(p, uv, t, crease: 85))
      }
      m.add(Channel.body, s2)
    }
    return m
  }

  static func clock(_ s: Spec) -> Model {
    var m = Model(); let r: Float = 0.5, flat = V3(s.w, s.h, 1)
    let up = { (q: Solid) -> Solid in q.turned(x: .pi / 2).scaled(flat).moved(0, s.h / 2, -s.d / 2) }
    m.add(Channel.body, up(.lathe([[0, 0], [r - 0.01, 0], [r, s.d * 0.1], [r, s.d * 0.85], [r - 0.015, s.d], [r - 0.045, s.d], [r - 0.06, s.d * 0.7]], 48)))
    m.add(Channel.mat, up(.lathe([[r - 0.05, s.d * 0.62], [0, s.d * 0.62]], 48)))
    for k in 0..<12 { let big = k % 3 == 0, l: Float = big ? 0.08 : 0.05, w: Float = big ? 0.011 : 0.006
      m.add(Channel.hardware, Solid.box([-w, r - 0.09 - l, s.d * 0.6], [w, r - 0.09, s.d * 0.66], 0).turned(z: -Float(k) / 12 * 2 * .pi).scaled(flat).moved(0, s.h / 2, -s.d / 2)) }
    for (a, l, w) in [(Float(-1.0), Float(0.23), Float(0.013)), (1.05, 0.34, 0.009)] { m.add(Channel.hardware, Solid.box([-w, -0.05, s.d * 0.66], [w, l, s.d * 0.76], 0).turned(z: -a).scaled(flat).moved(0, s.h / 2, -s.d / 2)) }
    m.add(Channel.hardware, up(.lathe([[0.022, s.d * 0.62], [0.022, s.d * 0.8], [0, s.d * 0.82]], 14)))
    return m
  }

  // MARK: Tabletop and floor

  static func vase(_ s: Spec) -> Model {
    var m = Model(), g = SplitMix64(seed: 7); let stems = s["stems"] == "yes", h = stems ? s.h * 0.56 : s.h, r = min(s.w, s.d) / 2 * (stems ? 0.82 : 1), t = min(0.004, r * 0.1)
    let shape: [V2] = switch s["shape"] { // radius, height; both as fractions
    case "bottle": [[0.55, 0], [0.8, 0.06], [0.95, 0.2], [1, 0.32], [0.85, 0.46], [0.45, 0.6], [0.28, 0.72], [0.26, 0.9], [0.34, 1]]
    case "round": [[0.4, 0], [0.72, 0.1], [0.94, 0.28], [1, 0.48], [0.92, 0.68], [0.68, 0.85], [0.46, 0.93], [0.5, 1]]
    case "gourd": [[0.6, 0], [0.86, 0.05], [1, 0.2], [0.94, 0.36], [0.56, 0.5], [0.62, 0.62], [0.68, 0.74], [0.42, 0.88], [0.34, 1]]
    case "cylinder": [[0.96, 0], [1, 0.02], [1, 0.2], [1, 0.4], [1, 0.6], [1, 0.75], [1, 0.9], [1, 0.97], [0.99, 1]]
    default: [[0.5, 0], [0.62, 0.05], [0.84, 0.28], [1, 0.55], [0.94, 0.74], [0.66, 0.88], [0.58, 0.94], [0.72, 1]]
    }
    // A straight vase may be glass, so it is hollow to the bottom.
    let deep: Float = s["shape"] == "cylinder" ? 0.05 : 0.65
    let outer = Solid.curvy(shape.map { V2($0.x * r, $0.y * h) }), mouth = outer.last!.x - t
    m.lathe(Channel.body, [[0, 0]] + outer + [[mouth, h], [outer[outer.count - 3].x - t, outer[outer.count - 3].y], [outer[outer.count - 5].x - 2 * t, h * (deep + 0.05)], [0, h * deep]], 28)
    guard stems else { return m }
    var leaves = Solid(), blooms = Solid(); let n = 7, span = min(s.w, s.d) / 2
    for k in 0..<n {
      let a = Float(k) * 2.39996, out = span * (k == 0 ? 0.08 : Float.random(in: 0.5...0.8, using: &g)), top = k == 0 ? s.h * 0.95 : s.h * Float.random(in: 0.74...0.93, using: &g), u = V3(cos(a), 0, -sin(a)), tip = u * out + [0, top, 0], mid = u * (mouth * 0.7) + [0, h, 0]
      leaves.append(.tube([[0, h * (deep + 0.05), 0], mid, (mid + tip) / 2 + u * (out * 0.08) + [0, (top - h) * 0.08, 0], tip], 0.0017, 4))
      for j in 0..<3 { let p = mid + (tip - mid) * (0.35 + 0.2 * Float(j)), l = min(s.h * 0.1, span * 0.5); leaves.append(Solid.leaf(l, l * 0.42, rise: 0.6, droop: 0.6, segs: 3).turned(y: a + (j % 2 == 0 ? 0.9 : -0.9)).moved(p)) }
      let b = min(s.h * 0.042, span * 0.2)
      for q in 0..<7 { blooms.append(Solid.leaf(b * 1.5, b * 1.15, rise: 0.75, droop: 0.5, fold: 0.3, segs: 2).turned(y: Float(q) / 7 * 2 * .pi).moved(tip)) }
      blooms.append(Solid.ball([b * 0.42, b * 0.36, b * 0.42], 8).moved(tip + [0, b * 0.3, 0]))
    }
    // Stretch the bunch, not the vase, to the stated footprint.
    let all = leaves + blooms, b = all.bounds, k = V3(s.w, s.h - b.lo.y, s.d) / simd_max(b.hi - b.lo, V3(repeating: 1e-4))
    for (c, q) in [(Channel.leaves, leaves), (Channel.accent, blooms)] { m.add(c, q.bent(crease: 80) { ($0 - b.lo) * k + [-s.w / 2, b.lo.y, -s.d / 2] }) }
    return m
  }
  static func cushion(_ s: Spec) -> Model {
    var m = Model()
    m.add(Channel.body, Solid.pillow(w: s.w, h: s.h, d: s.d, n: 12).moved(0, s.h / 2, 0))
    if s["edge"] == "piped" {
      let n = 12, e: Float = 0.07
      func side(_ f: (Float) -> V3) -> [V3] { (0..<n).map { f(sin((Float($0) / Float(n) - 0.5) * .pi)) } }
      let pull: (Float) -> Float = { 1 - e * (1 - $0 * $0) }
      let loop = side { [$0 * s.w / 2, -s.h / 2 * pull($0), 0] } + side { [s.w / 2 * pull($0), $0 * s.h / 2, 0] } + side { [-$0 * s.w / 2, s.h / 2 * pull($0), 0] } + side { [-s.w / 2 * pull($0), -$0 * s.h / 2, 0] }
      m.add(Channel.accent, Solid.tube(loop + [loop[0]], 0.0055, 5).moved(0, s.h / 2, 0))
    }
    return m
  }
  static func bookStack(_ s: Spec) -> Model {
    var m = Model(), g = SplitMix64(seed: 3); let n = max(2, Int((s.h / 0.03).rounded())), pitch = s.h / Float(n), covers = [Channel.body, Channel.accent, Channel.body, Channel.accent, Channel.accent]
    for k in 0..<n {
      let f = k == 0 ? 1 : Float.random(in: 0.8...0.95, using: &g), x = s.w / 2 * f, z = s.d / 2 * f, y = Float(k) * pitch, h = pitch - 0.0008, c = min(0.0028, h * 0.18), turn = k == 0 ? 0 : Float.random(in: -0.13...0.13, using: &g)
      let place = { (q: Solid) -> Solid in q.turned(y: turn).moved(0, y, 0) }, ch = covers[k % covers.count]
      m.add(ch, place(.box([-x, 0, -z], [x, c, z], 0.001))); m.add(ch, place(.box([-x, h - c, -z], [x, h, z], 0.001))); m.add(ch, place(.box([-x, 0, z - 0.003], [x, h, z], 0.0012)))
      m.add(Channel.paper, place(.box([-x + 0.004, c, -z + 0.005], [x - 0.004, h - c, z - 0.003], 0)))
    }
    return m
  }
  static func divider(_ s: Spec) -> Model {
    var m = Model(); let n = max(3, Int((s.w / 0.5).rounded())), step = s.w / Float(n), t: Float = 0.022, run = max(0.02, s.d - t), leafW = sqrt(step * step + run * run), a = atan2(run, step)
    for k in 0..<n {
      let sg: Float = k % 2 == 0 ? 1 : -1, w = leafW - 0.012
      var p = Model(); frame(&p, w: w, h: s.h - 0.05, rail: 0.032, z0: -t / 2, z1: t / 2)
      p.add(Channel.mat, .box([-w / 2 + 0.03, 0.03, -0.002], [w / 2 - 0.03, s.h - 0.08, 0.002], 0))
      for j in 1..<5 { let y = (s.h - 0.05) * Float(j) / 5; p.add(Channel.body, .box([-w / 2 + 0.03, y - 0.006, -0.007], [w / 2 - 0.03, y + 0.006, 0.007], 0.001)) }
      p.add(Channel.body, .box([-0.006, 0.03, -0.0065], [0.006, s.h - 0.08, 0.0065], 0.001))
      for q in [Float(-1), 1] { p.add(Channel.body, .box([q * w / 2, -0.05, -t / 2], [q * (w / 2 - 0.032), 0.002, t / 2], 0.002)) }
      m.add(p) { $0.turned(y: sg * a).moved(-s.w / 2 + step * (Float(k) + 0.5), 0.05, 0) }
    }
    return m
  }
}
