import DesignCore
import Foundation
import simd

// Toys, candles and other things that live on shelves. Each is drawn at its natural size; `Model.fit` makes the last adjustment.
extension FurnitureBuilder {
  private static func ball(_ m: inout Model, _ c: String, _ p: V3, _ r: V3, _ segs: Int = 14) { m.add(c, Solid.ball(r, segs).moved(p)) }

  // MARK: Toys

  static func teddyBear(_ s: Spec) -> Model {
    var m = Model(); let b = Channel.body, a = Channel.accent
    ball(&m, b, [0, 0.1, 0], [0.085, 0.1, 0.075], 20); ball(&m, a, [0, 0.095, 0.028], [0.058, 0.07, 0.054], 16)
    let h = V3(0, 0.245, 0.008); ball(&m, b, h, [0.076, 0.068, 0.066], 20); ball(&m, a, h + [0, -0.016, 0.056], [0.034, 0.027, 0.028]); ball(&m, Channel.hardware, h + [0, -0.004, 0.081], [0.0115, 0.0085, 0.007], 10)
    for q in [Float(-1), 1] {
      ball(&m, b, h + [q * 0.057, 0.055, -0.006], [0.028, 0.028, 0.015]); ball(&m, a, h + [q * 0.057, 0.054, 0.004], [0.018, 0.018, 0.01], 10); ball(&m, Channel.hardware, h + [q * 0.028, 0.016, 0.0575], [0.0075, 0.0085, 0.0065], 10)
      m.add(b, .tube([[q * 0.062, 0.165, 0.005], [q * 0.1, 0.12, 0.03], [q * 0.108, 0.085, 0.052]], 0.026, 12)); ball(&m, b, [q * 0.108, 0.08, 0.056], [0.029, 0.029, 0.029], 12)
      m.add(b, .tube([[q * 0.045, 0.036, 0.04], [q * 0.066, 0.036, 0.1], [q * 0.076, 0.038, 0.13]], 0.034, 12)); ball(&m, b, [q * 0.077, 0.042, 0.135], [0.037, 0.042, 0.026]); ball(&m, a, [q * 0.079, 0.042, 0.152], [0.023, 0.027, 0.0115], 12)
      m.add(Channel.second, .soft([q * 0.004, 0.172, 0.062], [q * 0.042, 0.2, 0.078], r: 0.007, n: 3))
    }
    ball(&m, Channel.second, [0, 0.186, 0.074], [0.0105, 0.0105, 0.009], 10)
    return m.fitted(s)
  }
  static func toyRobot(_ s: Spec) -> Model {
    var m = Model(); let b = Channel.body, a = Channel.accent, k = Channel.hardware
    m.block(b, 0, 0.075, 0, 0.1, 0.095, 0.07, 0.006); m.block(a, 0, 0.1, 0.035, 0.068, 0.05, 0.005, 0.001); m.dial(k, -0.018, 0.135, 0.037, 0.0075, 0.005); m.dial(Channel.second, 0.018, 0.135, 0.037, 0.0075, 0.005); for j in 0..<3 { m.block(k, 0, 0.105 + 0.007 * Float(j), 0.037, 0.048, 0.0032, 0.003, 0) }
    m.add(k, Solid.cylinder(0.014, y0: 0.165, y1: 0.185, 14)); m.block(b, 0, 0.18, 0, 0.076, 0.06, 0.06, 0.006); m.add(k, Solid.cylinder(0.0025, y0: 0.238, y1: 0.262, 8)); ball(&m, a, [0, 0.266, 0], [0.0075, 0.0075, 0.0075], 10)
    m.block(k, 0, 0.192, 0.03, 0.04, 0.007, 0.004, 0.001)
    for q in [Float(-1), 1] {
      m.dial(Channel.second, q * 0.017, 0.217, 0.029, 0.0115, 0.006); m.dial(k, q * 0.017, 0.217, 0.034, 0.005, 0.0025); m.add(a, Solid.cylinder(0.011, y0: 0, y1: 0.01, 12).turned(z: -q * .pi / 2).moved(q * 0.037, 0.21, 0))
      m.add(k, Solid.cylinder(0.013, y0: 0, y1: 0.014, 14).turned(z: -q * .pi / 2).moved(q * 0.049, 0.15, 0)); m.block(b, q * 0.071, 0.095, 0, 0.02, 0.068, 0.03, 0.004); m.add(k, Solid.cylinder(0.007, y0: 0.074, y1: 0.097, 10).moved(q * 0.071, 0, 0))
      for j in [Float(-1), 1] { m.block(a, q * 0.071 + j * 0.0085, 0.054, 0, 0.006, 0.022, 0.018, 0.002) }
      m.block(k, q * 0.026, 0.026, 0, 0.02, 0.052, 0.024, 0.002); m.block(b, q * 0.026, 0, 0.006, 0.04, 0.028, 0.07, 0.005)
    }
    return m.fitted(s)
  }
  static func toyBlocks(_ s: Spec) -> Model {
    var m = Model(); let c = [Channel.body, Channel.accent, Channel.second, Channel.border], e: Float = 0.05
    for (k, p) in [(0, V3(-0.056, 0, 0.004)), (1, V3(0.002, 0, -0.002)), (2, V3(0.058, 0, 0.006)), (3, V3(-0.03, e, 0)), (0, V3(0.03, e, 0.002))] { m.add(c[k], Solid.box([-e / 2, 0, -e / 2], [e / 2, e, e / 2], 0.004).turned(y: [0.1, -0.13, 0.12, -0.08, 0.13][k]).moved(p)) }
    m.add(Channel.second, Solid.plate([[-0.032, 0], [0.032, 0], [0, 0.042]], z0: -0.023, z1: 0.023, bevel: 0).turned(y: 0.12).moved(0, 2 * e, 0)); m.add(Channel.accent, Solid.cylinder(0.02, y0: 0, y1: 0.034, 22, bevel: 0).moved(0.052, 0, 0.062)); ball(&m, Channel.border, [-0.03, 0.019, 0.064], [0.019, 0.019, 0.019], 16)
    return m.fitted(s)
  }
  static func dollhouse(_ s: Spec) -> Model {
    var m = Model(); let x: Float = 0.28, z: Float = 0.15, t: Float = 0.012, f: Float = 0.23, eave = 2 * f + t, top: Float = 0.7, b = Channel.body
    // Open at the front, with two floors, an attic and a wall down the middle.
    m.block(Channel.hardware, 0, 0, 0, 2 * x + 0.03, 0.02, 2 * z, 0.003)
    for q in [Float(-1), 1] { m.add(b, .box([q * x, 0.018, -z + 0.005], [q * (x - t), eave, z - 0.005], 0.002)) }
    m.add(b, Solid.plate([[-x, 0.018], [x, 0.018], [x, eave], [0, top - 0.015], [-x, eave]], z0: -z + 0.005, z1: -z + 0.005 + t, bevel: 0.001))
    m.add(Channel.hardware, .box([-x + t, f, -z + 0.015], [x - t, f + t, z - 0.005], 0.001)); m.add(Channel.hardware, .box([-x, eave - t, -z + 0.015], [x, eave, z - 0.005], 0.001)); m.add(b, .box([-0.005, 0.018, -z + 0.015], [0.005, eave - t, z - 0.03], 0))
    let pitch = atan2(top - eave, x), l = simd_length(V2(x, top - eave)) + 0.03
    for q in [Float(-1), 1] { let p = Solid.box([0, 0, -z], [l, 0.016, z], 0.002).turned(z: -pitch).moved(0, top - 0.004, 0); m.add(Channel.accent, q > 0 ? p : p.turned(y: .pi)) }
    m.block(b, 0.16, top - 0.15, -0.06, 0.05, 0.16, 0.05, 0.002); m.block(Channel.accent, 0.16, top + 0.008, -0.06, 0.06, 0.012, 0.06, 0.002)
    for (wx, wy) in [(Float(-0.14), Float(0.1)), (0.14, 0.1), (-0.14, 0.34), (0.14, 0.34)] { for q in [Float(-1), 1] { m.block(Channel.hardware, wx + q * 0.034, wy, -z + 0.018, 0.008, 0.08, 0.004, 0); m.block(Channel.hardware, wx, wy + 0.036 + q * 0.036, -z + 0.018, 0.068, 0.008, 0.004, 0) } }
    // Tiny furniture: bed, table, sofa and bath.
    let s2 = Channel.second, f2 = f + t
    m.block(s2, -0.15, f2, -0.03, 0.09, 0.035, 0.15, 0.004); m.block(b, -0.15, f2 + 0.033, -0.085, 0.07, 0.012, 0.03, 0.003); m.block(Channel.hardware, -0.15, f2, -0.108, 0.094, 0.07, 0.008, 0.002)
    m.block(s2, 0.14, 0.02, -0.06, 0.15, 0.035, 0.06, 0.005); m.block(s2, 0.14, 0.02, -0.09, 0.15, 0.075, 0.016, 0.005); m.add(Channel.hardware, Solid.cylinder(0.045, y0: 0.066, y1: 0.074, 20).moved(-0.14, 0, 0)); m.add(Channel.hardware, Solid.cylinder(0.007, y0: 0.018, y1: 0.068, 10).moved(-0.14, 0, 0)); m.block(s2, 0.15, f2, -0.02, 0.07, 0.1, 0.05, 0.003)
    return m.fitted(s)
  }
  static func boardGames(_ s: Spec) -> Model {
    var m = Model(); let c = [Channel.body, Channel.accent, Channel.second, Channel.border], n = clamp((s.h / 0.048).rounded(), 2, 6), pitch = s.h / n
    for k in 0..<Int(n) {
      let f: Float = [1, 0.93, 0.98, 0.84, 0.9, 0.78][k], w = s.w * f, d = s.d * f, y = Float(k) * pitch, turn: Float = k == 0 ? 0 : [0, 0.05, -0.03, 0.07, -0.06, 0.04][k] * (k % 2 == 0 ? 0.6 : 1), a = c[k % 4], l = c[(k + 2) % 4]
      let put = { (q: Solid) -> Solid in q.turned(y: turn).moved(0, y, 0) }
      m.add(a, put(.box([-w / 2 + 0.003, 0, -d / 2 + 0.003], [w / 2 - 0.003, pitch * 0.4, d / 2 - 0.003], 0.001))); m.add(a, put(.box([-w / 2, pitch * 0.3, -d / 2], [w / 2, pitch - 0.0006, d / 2], 0.002)))
      m.add(l, put(.box([-w * 0.3, pitch * 0.48, d / 2 - 0.002], [w * 0.12, pitch * 0.82, d / 2 + 0.0008], 0)))
      if k == Int(n) - 1 { m.add(l, put(.box([-w * 0.36, pitch - 0.002, -d * 0.34], [w * 0.36, pitch, d * 0.1], 0))); m.add(c[(k + 1) % 4], put(.box([-w * 0.24, pitch - 0.002, d * 0.18], [w * 0.24, pitch, d * 0.32], 0))) }
    }
    return m.fitted(s)
  }
  static func chessSet(_ s: Spec) -> Model {
    var m = Model(); let side: Float = 0.4, t: Float = 0.02, e = side * 0.9 / 8
    m.add(Channel.body, .box([-side / 2, 0, -side / 2], [side / 2, t, side / 2], 0.003))
    func at(_ i: Int, _ j: Int) -> V3 { [(Float(i) - 3.5) * e, t, (Float(j) - 3.5) * e] }
    for i in 0..<8 { for j in 0..<8 where (i + j) % 2 == 0 { let p = at(i, j); m.block(Channel.accent, p.x, t - 0.002, p.z, e, 0.0028, e, 0) } }
    let tall: [Float] = [0.05, 0.056, 0.063, 0.085, 0.092, 0.063, 0.056, 0.05]
    for (row, pawns, c) in [(0, 1, Channel.hardware), (7, 6, Channel.accent)] { for i in 0..<8 {
      m.lathe(c, at: at(i, pawns), [[0, 0], [0.0135, 0], [0.011, 0.006], [0.0055, 0.022], [0.0088, 0.031], [0, 0.039]], 8)
      let h = tall[i], r: Float = 0.0155; m.lathe(c, at: at(i, row), [[0, 0], [r, 0], [r * 0.8, h * 0.12], [r * 0.42, h * 0.55], [r * 0.72, h * 0.8], [r * ((i == 0 || i == 7) ? 0.75 : 0.35), h * 0.97], [0, h]], 8)
    } }
    return m.fitted(s)
  }
  static func guitar(_ s: Spec) -> Model {
    var g = Model(), m = Model(); let half: [V2] = [[0, 0], [0.09, 0.006], [0.165, 0.05], [0.19, 0.125], [0.17, 0.2], [0.128, 0.255], [0.118, 0.285], [0.135, 0.34], [0.142, 0.39], [0.12, 0.44], [0.07, 0.47], [0, 0.476]]
    let o = Array(Solid.curvy(half + half.dropFirst().dropLast().reversed().map { [-$0.x, $0.y] } + [half[0]]).dropLast())
    g.add(Channel.body, .plate(o, z0: -0.095, z1: 0, bevel: 0.005, crease: 60)); g.dial(Channel.hardware, 0, 0.33, -0.001, 0.05, 0.002, 28); g.block(Channel.legs, 0, 0.14, 0.004, 0.17, 0.022, 0.012, 0.003)
    g.add(Channel.legs, .box([-0.026, 0.385, -0.012], [0.026, 0.88, 0.009], 0.004)); g.add(Channel.legs, Solid.plate([[-0.027, 0], [0.027, 0], [0.04, 0.17], [-0.04, 0.17]], z0: -0.018, z1: 0, bevel: 0.002).turned(x: -0.16).moved(0, 0.872, 0.004))
    for k in 1...11 { g.block(Channel.hardware, 0, 0.88 - 0.6 * (1 - pow(2, -Float(k) / 10)), 0.0085, 0.05, 0.002, 0.0025, 0) }
    for q in [Float(-1), 1] { for k in 0..<3 { g.add(Channel.hardware, .tube([[q * 0.03, 0.905 + 0.048 * Float(k), -0.012 - 0.005 * Float(k)], [q * 0.056, 0.905 + 0.048 * Float(k), -0.012 - 0.005 * Float(k)]], 0.006, 8)) } }
    for k in 0..<6 { let u = Float(k) / 5 * 2 - 1; g.add(Channel.hardware, .tube([[u * 0.03, 0.15, 0.015], [u * 0.02, 0.88, 0.012]], 0.0007, 3)) }
    m.add(g) { $0.turned(x: -0.16).moved(0, 0.075, 0.07) }
    // Folding stand: two feet forward, one back, and a yoke at the neck.
    let k = Channel.hardware
    for q in [Float(-1), 1] { m.add(k, .tube([[q * 0.15, 0.008, 0.15], [q * 0.06, 0.07, 0.02], [0, 0.2, -0.07]], 0.008, 8)); m.add(k, .tube([[q * 0.06, 0.066, -0.05], [q * 0.06, 0.066, 0.08], [q * 0.06, 0.1, 0.085]], 0.007, 8)) }
    m.add(k, .tube([[0, 0.008, -0.2], [0, 0.2, -0.075], [0, 0.6, -0.125]], 0.008, 8)); m.add(k, .tube([[-0.045, 0.6, -0.04], [-0.045, 0.6, -0.12], [0.045, 0.6, -0.12], [0.045, 0.6, -0.04]], 0.006, 8)); m.add(k, .tube([[-0.06, 0.066, -0.045], [0.06, 0.066, -0.045]], 0.007, 8))
    return m.fitted(s)
  }

  // MARK: Display pieces

  static func floorVase(_ s: Spec) -> Model {
    var m = Model(), g = SplitMix64(seed: 11); let fill = s["filling"], bare = fill == "none", h = bare ? s.h : s.h * 0.48, r = min(s.w, s.d) / 2 * (bare ? 1 : 0.62), t: Float = 0.008
    let o = Solid.curvy([V2(0.5, 0), [0.6, 0.02], [0.86, 0.22], [1, 0.46], [0.92, 0.66], [0.62, 0.82], [0.46, 0.9], [0.56, 1]].map { V2($0.x * r, $0.y * h) })
    m.lathe(Channel.body, [[0, 0]] + o + [[o.last!.x - t, h], [r * 0.46 - t, h * 0.9], [r * 0.6 - t, h * 0.82], [0, h * 0.75]], 32)
    guard !bare else { return m.fitted(s) }
    var l = Solid(); let span = min(s.w, s.d) / 2, n = fill == "branches" ? 7 : 9
    for k in 0..<n {
      let a = Float(k) * 2.39996, out = span * (k == 0 ? 0.1 : Float.random(in: 0.5...0.92, using: &g)), top = s.h * (k == 0 ? 1 : Float.random(in: 0.78...0.97, using: &g)), u = V3(cos(a), 0, -sin(a)), from = u * (r * 0.3) + [0, h * 0.97, 0], tip = u * out + [0, top, 0], mid = (from + tip) / 2 + [0, (top - h) * 0.12, 0]
      l.append(.tube([[0, h * 0.77, 0], from, mid, tip], 0.0026, 5))
      if fill == "branches" {
        for j in 0..<7 { let f = 0.25 + 0.11 * Float(j), p = f < 0.5 ? mix3(from, mid, f * 2) : mix3(mid, tip, f * 2 - 1); l.append(Solid.leaf(0.055, 0.03, rise: 0.5, droop: 0.5, segs: 2).turned(y: a + (j % 2 == 0 ? 1.1 : -1.1)).moved(p)) }
      } else {
        // Plume: a soft spindle along the last part of the stem.
        let p0 = mix3(from, tip, 0.42), len = simd_distance(p0, tip); l.append(.tube((0...6).map { mix3(p0, tip + u * (len * 0.12), Float($0) / 6) }, 8, crease: 48) { v in V2(repeating: max(0.0025, 0.019 * sin(pow(v, 0.7) * .pi))) })
      }
    }
    m.add(Channel.leaves, l); return m.fitted(s)
  }
  private static func mix3(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
  private static func flame(_ m: inout Model, _ p: V3, _ k: Float = 1) {
    m.add(Channel.hardware, Solid.cylinder(0.0012 * k, y0: -0.002, y1: 0.008 * k, 6).moved(p)); m.add(Channel.glow, Solid.lathe([[0, 0], [0.0042, 0.004], [0.0056, 0.01], [0.0036, 0.02], [0.0012, 0.028], [0, 0.031]].map { $0 * k }, 10, crease: 180).moved(p + [0, 0.005 * k, 0]))
  }
  static func candles(_ s: Spec) -> Model {
    var m = Model(); let one = s["set"] == "one"
    m.lathe(Channel.hardware, one ? [[0, 0], [0.05, 0], [0.056, 0.004], [0.058, 0.012], [0.054, 0.012], [0.05, 0.007], [0, 0.007]] : [[0, 0], [0.118, 0], [0.125, 0.004], [0.128, 0.014], [0.123, 0.014], [0.118, 0.008], [0, 0.008]], 36)
    for (p, r, h) in one ? [(V2(0, 0), Float(0.037), Float(0.13))] : [(V2(-0.042, -0.03), 0.038, 0.17), (V2(0.05, -0.012), 0.035, 0.12), (V2(-0.004, 0.056), 0.033, 0.075)] {
      m.lathe(Channel.body, at: [p.x, 0.006, p.y], [[0, 0], [r, 0], [r, h - 0.004], [r - 0.003, h], [r - 0.008, h - 0.001], [r * 0.5, h - 0.006], [0, h - 0.006]], 24); flame(&m, [p.x, h, p.y], 1.25)
    }
    return m.fitted(s)
  }
  static func candlesticks(_ s: Spec) -> Model {
    var m = Model()
    for (x, z, h) in [(Float(-0.085), Float(0.01), Float(0.14)), (0, -0.02, 0.2), (0.085, 0.015, 0.1)] {
      m.lathe(Channel.body, at: [x, 0, z], Solid.curvy([[0.036, 0], [0.036, 0.005], [0.016, 0.013], [0.0065, 0.028]]) + [[0.0055, h - 0.03], [0.011, h - 0.022], [0.006, h - 0.016], [0.014, h - 0.004], [0.0145, h], [0, h]], 22); m.add(Channel.body, Solid.cylinder(0.034, y0: 0, y1: 0.003, 22).moved(x, 0, z))
      m.add(Channel.accent, Solid.tube([[x, h - 0.003, z], [x, h + 0.17, z], [x, h + 0.178, z]], 12) { t in V2(repeating: t > 0.9 ? 0.004 : mix(0.0105, 0.0085, t)) }); m.add(Channel.glow, Solid.lathe([[0, 0], [0.0042, 0.004], [0.0056, 0.01], [0.0036, 0.02], [0, 0.031]], 10, crease: 180).moved(x, h + 0.176, z))
    }
    return m.fitted(s)
  }
  static func photoFrame(_ s: Spec) -> Model {
    var m = Model(); let t: Float = 0.016, lean: Float = 0.2, f = wallArt(Spec(type: "wall_art", options: ["mat": s["mat"], "frame": "thin"], size: [s.w, (s.h - t * sin(lean)) / cos(lean), t]))
    m.add(f) { $0.turned(x: -lean) }; let b = m.bounds; var r = Model(); r.add(m) { $0.moved(0, -b.lo.y, s.d / 2 - b.hi.z) }
    let y = s.h * 0.62, zb = s.d / 2 - t - y * tan(lean)
    r.add(Channel.body, .tube([[0, y, zb + 0.004], [0, 0.004, -s.d / 2 + 0.005]], 6, up: [1, 0, 0]) { v in V2(mix(0.012, 0.024, v), 0.0035) })
    return r.fitted(s)
  }
  static func sculpture(_ s: Spec) -> Model {
    var m = Model(); let b = Channel.body
    m.block(Channel.hardware, 0, 0, 0, 0.12, 0.025, 0.085, 0.003)
    switch s["shape"] {
    case "knot":
      let n = 120, p = (0...(n + 1)).map { (k: Int) -> V3 in let a = Float(k) / Float(n) * 2 * .pi; return V3(sin(a) + 2 * sin(2 * a), cos(a) - 2 * cos(2 * a), -sin(3 * a) * 0.9) * 0.03 + [0, 0.125, 0] }
      m.add(b, .tube(p, 12, crease: 32) { _ in [0.0115, 0.0115] })
    case "stones": var y: Float = 0.022; for (r, h, x) in [(Float(0.056), Float(0.026), Float(0)), (0.047, 0.023, 0.006), (0.038, 0.021, -0.004), (0.028, 0.018, 0.004), (0.019, 0.014, 0)] { ball(&m, b, [x, y + h, 0], [r, h, r * 0.82], 20); y += 2 * h - 0.003 }
    default:
      func arch(_ r: Float, _ w: Float, _ h: Float, _ z: Float, _ d: Float) {
        func bow(_ r: Float) -> [V2] { (0...18).map { (k: Int) -> V2 in let a = Float(k) / 18 * Float.pi; return V2(r * cos(a), h + r * sin(a)) } }
        let o: [V2] = [V2(r, 0)] + bow(r) + [V2(-r, 0)], i: [V2] = [V2(r - w, 0)] + bow(r - w) + [V2(-r + w, 0)]
        m.add(b, Solid.plate(o + i.reversed(), z0: z - d / 2, z1: z + d / 2, bevel: 0.003, crease: 50).moved(0, 0.023, 0))
      }
      arch(0.056, 0.018, 0.15, 0, 0.05); arch(0.031, 0.015, 0.11, 0, 0.044)
    }
    return m.fitted(s)
  }
  static func globe(_ s: Spec) -> Model {
    var m = Model(); let r: Float = 0.13, c = V3(0, 0.215, 0), tilt: Float = -0.41
    let sea = Solid.ball([r, r, r], 36); m.add(Channel.body, sea.moved(c))
    // Land: patches of a slightly larger sphere wherever a few low waves add up.
    var land = Solid(); let big = Solid.ball([r, r, r] * 1.012, 48)
    for t in stride(from: 0, to: big.i.count, by: 3) {
      let q = [0, 1, 2].map { big.p[Int(big.i[t + $0])] }, d = unit(q[0] + q[1] + q[2]), v = sin(d.x * 3.1 + 1.3) * cos(d.z * 2.7 - 0.4) + 0.6 * sin(d.y * 4.3 + d.x * 2.2) + 0.35 * cos(d.z * 6.1 + d.y * 3.0)
      guard v > 0.42 || abs(d.y) > 0.965 else { continue }
      let o = UInt32(land.p.count); land.p += q; land.n += q.map { unit($0) }; land.uv += q.map { [$0.x, $0.y] }; land.i += [o, o + 1, o + 2]
    }
    m.add(Channel.leaves, land.turned(z: tilt).moved(c))
    let a = r + 0.012, arc = (0...18).map { (k: Int) -> V3 in let u = -.pi / 2 + Float(k) / 18 * .pi; return [a * cos(u), a * sin(u), 0] }
    m.add(Channel.hardware, Solid.tube(arc, 8, up: [0, 0, 1]) { _ in [0.008, 0.003] }.turned(z: tilt).moved(c)); for q in [Float(-1), 1] { m.add(Channel.hardware, Solid.tube([[0, q * (r - 0.004), 0], [0, q * (a + 0.006), 0]], 0.004, 8).turned(z: tilt).moved(c)) }
    let low = V3(a * cos(-1.05 + 0), a * sin(-1.05), 0), foot = V3(low.x * cos(tilt) - low.y * sin(tilt), low.x * sin(tilt) + low.y * cos(tilt), 0) + c
    m.add(Channel.legs, .tube([[0, 0.02, 0], [foot.x * 0.4, foot.y * 0.5, 0], foot], 0.009, 10)); m.lathe(Channel.legs, [[0, 0], [0.085, 0], [0.085, 0.008], [0.07, 0.016], [0.02, 0.026], [0, 0.028]], 32)
    return m.fitted(s)
  }
  static func fruitBowl(_ s: Spec) -> Model {
    var m = Model(); m.lathe(Channel.body, Solid.curvy([[0, 0], [0.055, 0], [0.058, 0.008], [0.1, 0.034], [0.135, 0.072], [0.142, 0.086]]) + [[0.137, 0.086], [0.126, 0.068], [0.092, 0.036], [0, 0.026]], 36)
    func apple(_ c: String, _ p: V3, _ r: Float) {
      m.add(c, Solid.lathe(Solid.curvy([[0, -0.82], [0.4, -0.94], [0.85, -0.55], [1, 0.08], [0.84, 0.66], [0.46, 0.9], [0.12, 0.76], [0, 0.66]]).map { $0 * r }, 14, crease: 180).moved(p)); m.add(Channel.leaves, .tube([p + [0, r * 0.6, 0], p + [r * 0.1, r * 1.18, 0]], 0.0022, 5))
    }
    apple(Channel.accent, [-0.062, 0.074, 0.03], 0.038); apple(Channel.accent, [0.052, 0.075, 0.048], 0.037); apple(Channel.accent, [0.004, 0.122, 0.002], 0.037)
    for p in [V3(0.07, 0.074, -0.03), [0, 0.066, -0.07], [-0.066, 0.076, -0.048]] { ball(&m, Channel.second, p, [0.037, 0.036, 0.037], 16) }; apple(Channel.leaves, [-0.004, 0.066, 0.078], 0.034)
    return m.fitted(s)
  }
  static func basket(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2 * 0.94, full = s["filling"] == "blanket", h = full ? s.h * 0.86 : s.h * 0.93, n = Int(clamp((h / 0.028).rounded(), 6, 13)), b = Channel.body
    var o: [V2] = [[0, 0]]; for k in 0..<n { let y = h / Float(n), v = (Float(k) + 0.5) / Float(n), w = r * (0.82 + 0.18 * sin(min(1, v * 1.15) * .pi / 2)); o += [[w - 0.006, Float(k) * y + y * 0.08], [w, Float(k) * y + y * 0.5], [w - 0.006, Float(k) * y + y * 0.92]] }
    m.lathe(b, o + [[r * 0.98, h], [r * 0.93, h], [r * 0.76, h * 0.12], [0, h * 0.1]], 26); m.add(b, Solid.torus(r * 0.965, 0.0085, y: h, 32, 8))
    for q in [Float(-1), 1] { m.add(Channel.hardware, .tube((0...10).map { let a = Float($0) / 10 * .pi; return [q * r * 1.0, h - 0.03 + 0.07 * (full ? 0.9 : 1) * sin(a) * min(1, s.h / 0.3), 0.06 * cos(a)] }, 0.0075, 8)) }
    if full {
      m.add(Channel.accent, .soft([-r * 0.8, h * 0.7, -r * 0.72], [r * 0.62, s.h, r * 0.7], r: min(0.05, r * 0.3), n: 4, puff: [0, 0.02, 0]))
      m.add(Channel.accent, Solid.soft([-r * 0.3, h * 0.42, 0], [r * 0.5, h + 0.016, 0.018], r: 0.0085, n: 2, cuts: 5).moved(0, 0, r * 0.985))
    }
    return m.fitted(s)
  }
}
