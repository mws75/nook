import DesignCore
import Foundation
import simd

// Computers, consoles and other small machines. Each is drawn at its natural size; `Model.fit` makes the last adjustment.
extension Model {
  /// Box from centre, size and base height.
  mutating func block(_ c: String, _ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ bevel: Float = 0.003) {
    add(c, .box([x - w / 2, y, z - d / 2], [x + w / 2, y + h, z + d / 2], bevel))
  }
  /// Disc or knob facing +z.
  mutating func dial(_ c: String, _ x: Float, _ y: Float, _ z: Float, _ r: Float, _ deep: Float, _ segs: Int = 16) {
    add(c, Solid.cylinder(r, y0: 0, y1: deep, segs, bevel: min(0.0015, deep * 0.3)).turned(x: .pi / 2).moved(x, y, z))
  }
  func fitted(_ s: Spec) -> Model { var m = self; m.fit(s.size); return m }
}

extension FurnitureBuilder {
  /// Keyboard and mouse lying on y = 0, centred on x. `w` covers both.
  private static func keys(_ m: inout Model, x: Float, z: Float, w: Float, d: Float) {
    let board = w * 0.8, left = x - w / 2, rows = 5, columns = 12
    m.add(Channel.body, Solid.slab(Solid.roundRect(board, d, r: 0.01), y0: 0, y1: 0.014, bevel: 0.003).moved(left + board / 2, 0, z))
    let cw = (board - 0.02) / Float(columns), cd = (d - 0.02) / Float(rows)
    for j in 0..<rows { for i in 0..<columns where !(j == rows - 1 && (4...7).contains(i)) {
      m.block(Channel.hardware, left + 0.01 + cw * (Float(i) + 0.5), 0.013, z - d / 2 + 0.01 + cd * (Float(j) + 0.5), cw * 0.84, 0.007, cd * 0.82, 0)
    } }
    m.block(Channel.hardware, left + 0.01 + cw * 6, 0.013, z + d / 2 - 0.01 - cd / 2, cw * 3.84, 0.007, cd * 0.82, 0)
    m.add(Channel.body, Solid.ball([w * 0.058, 0.017, min(0.052, d * 0.42)], 14).moved(x + w / 2 - w * 0.058, 0.017, z))
    m.block(Channel.hardware, x + w / 2 - w * 0.058, 0.026, z - min(0.052, d * 0.42) * 0.45, 0.006, 0.009, 0.016, 0.002)
  }
  static func keyboardMouse(_ s: Spec) -> Model { var m = Model(); keys(&m, x: 0, z: 0, w: s.w, d: s.d); return m.fitted(s) }

  static func desktopComputer(_ s: Spec) -> Model {
    var m = Model(); let tower = s["tower"] == "yes", t = tower ? min(0.19, s.w * 0.26) : 0, gap: Float = tower ? 0.04 : 0, sw = s.w - t - gap, cx = -s.w / 2 + sw / 2
    m.add(monitor(Spec(type: "monitor", options: [:], size: [sw, s.h, min(0.2, s.d * 0.45)]))) { $0.moved(cx, 0, -s.d / 2 + min(0.2, s.d * 0.45) / 2) }
    keys(&m, x: cx, z: s.d / 2 - 0.065, w: min(0.54, sw * 0.92), d: min(0.13, s.d * 0.32))
    if tower {
      let x = s.w / 2 - t / 2, h = min(0.42, s.h * 0.88), d = min(0.4, s.d)
      m.block(Channel.body, x, 0.008, 0, t, h - 0.008, d, 0.006)
      for q in [Float(-1), 1] { m.block(Channel.hardware, x + q * t * 0.36, 0, 0, 0.02, 0.012, d * 0.85, 0) }
      for k in 0..<9 { m.block(Channel.hardware, x, h * 0.16 + Float(k) * h * 0.066, d / 2, t * 0.72, h * 0.028, 0.004, 0) }
      m.dial(Channel.hardware, x, h * 0.9, d / 2 - 0.001, 0.009, 0.004)
    }
    return m.fitted(s)
  }
  static func pcTower(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, t: Float = 0.012, foot: Float = 0.014
    for q in [Float(-1), 1] { m.block(Channel.hardware, q * x * 0.72, 0, 0, 0.028, foot + 0.002, s.d * 0.86, 0.002) }
    m.add(Channel.body, .box([-x, foot, -z], [x, foot + t, z - 0.008], 0.003)); m.add(Channel.body, .box([-x, s.h - t, -z], [x, s.h, z - 0.008], 0.003))
    m.add(Channel.body, .box([x - t, foot, -z], [x, s.h, z - 0.008], 0.003)); m.add(Channel.body, .box([-x, foot, -z], [x, s.h, -z + t], 0.003))
    m.add(Channel.body, .box([-x, foot, z - 0.022], [x, s.h, z - 0.008], 0.003))
    m.add(Channel.glass, .box([-x, foot + t, -z + t], [-x + 0.004, s.h - t, z - 0.022], 0))
    // Inside, seen through the glass: board, graphics card and cooler.
    m.add(Channel.hardware, .box([x - t - 0.01, s.h * 0.2, -z + 0.03], [x - t, s.h * 0.9, z * 0.45], 0)); m.add(Channel.hardware, .box([-x * 0.35, s.h * 0.34, -z + 0.02], [x - t, s.h * 0.42, z * 0.35], 0.004))
    let pitch = (s.h - foot - 0.02) / 3, r = min(x * 0.82, pitch * 0.46)
    for k in 0..<3 {
      let y = foot + 0.01 + pitch * (Float(k) + 0.5), c = V3(0, y, z - 0.008)
      m.add(Channel.glow, Solid.torus(r, 0.005, 26, 6).turned(x: .pi / 2).moved(c + [0, 0, 0.002]))
      m.dial(Channel.hardware, 0, y, z - 0.009, r * 0.28, 0.006)
      for b in 0..<7 { m.add(Channel.hardware, Solid.box([-0.006, r * 0.2, 0], [0.006, r * 0.9, 0.003], 0).turned(z: Float(b) / 7 * 2 * .pi).moved(c)) }
    }
    var o = Model(); o.add(m) { q in var f = q; for k in f.p.indices { f.p[k].x *= -1; f.n[k].x *= -1 }; for t in stride(from: 0, to: f.i.count, by: 3) { f.i.swapAt(t + 1, t + 2) }; return f } // glass on the right
    return o.fitted(s)
  }

  static func gameConsole(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, h = s.h
    if s["style"] == "box" {
      m.block(Channel.hardware, 0, 0, 0, s.w * 0.9, 0.012, s.d * 0.9, 0.002); m.add(Channel.body, .box([-x, 0.008, -z], [x, h - 0.004, z], 0.005))
      let r = min(x, z) * 0.8
      m.add(Channel.hardware, Solid.cylinder(r, y0: h - 0.006, y1: h - 0.002, 28, bevel: 0.001))
      for k in 1...3 { m.add(Channel.accent, Solid.torus(r * Float(k) * 0.27, 0.0022, y: h - 0.0022, 24, 5)) }
      m.dial(Channel.accent, -x * 0.7, h * 0.92, z - 0.002, 0.007, 0.003); m.add(Channel.hardware, .box([-x * 0.78, h * 0.22, z - 0.002], [-x * 0.7, h * 0.62, z + 0.001], 0))
    } else {
      // Two bowed shells round a dark core, on a round foot.
      let foot = min(0.02, h * 0.06), core = x * 0.5
      m.add(Channel.hardware, Solid.cylinder(x * 1.0, y0: 0, y1: foot * 0.7, 28)); m.add(Channel.hardware, .box([-core, foot * 0.5, -z * 0.9], [core, h * 0.955, z * 0.9], 0.006))
      for q in [Float(-1), 1] {
        let shell = Solid.soft([0, foot, -z], [x * 0.42, h, z], r: x * 0.16, cuts: 6).bent { p in let u = (p.y - foot) / (h - foot), v = p.z / z; return [p.x + x * 0.16 * (u * u - v * v * 0.5), p.y, p.z] }
        m.add(Channel.body, (q > 0 ? shell : shell.turned(y: .pi)).moved(q * x * 0.5, 0, 0))
        m.add(Channel.accent, .box([q * core * 0.92 - 0.002, h * 0.12, z * 0.89], [q * core * 0.92 + 0.002, h * 0.9, z * 0.915], 0))
      }
      m.add(Channel.hardware, .box([-core * 0.5, h * 0.3, z * 0.89], [core * 0.1, h * 0.62, z * 0.91], 0))
    }
    return m.fitted(s)
  }
  static func handheldConsole(_ s: Spec) -> Model {
    var m = Model(), p = Model(); let w: Float = 0.24, h: Float = 0.1, g: Float = 0.036, t: Float = 0.014
    p.add(Channel.body, .box([-w / 2 + g, 0, 0], [w / 2 - g, h, t], 0.003)); p.add(Channel.screen, .box([-w / 2 + g + 0.007, 0.008, t - 0.002], [w / 2 - g - 0.007, h - 0.008, t + 0.0008], 0))
    for q in [Float(-1), 1] {
      let x = q * (w / 2 - g / 2), bend: Float = 0.024; var o: [V2] = [[-g / 2, 0], [-g / 2, h]]
      for k in 0...12 { let a = Float.pi / 2 * (1 - Float(k) / 6); o.append(V2(g / 2 - bend + bend * cos(a), (k <= 6 ? h - bend : bend) + bend * sin(a))) }
      p.add(q < 0 ? Channel.accent : Channel.second, Solid.plate(q < 0 ? o.map { [-$0.x, $0.y] } : o, z0: 0, z1: t, bevel: 0.003).moved(x, 0, 0))
      p.dial(Channel.body, x, q < 0 ? h * 0.7 : h * 0.34, t - 0.001, 0.0085, 0.009)
      for k in 0..<4 { let a = Float(k) * .pi / 2; p.dial(Channel.body, x + 0.009 * cos(a), (q < 0 ? h * 0.36 : h * 0.7) + 0.009 * sin(a), t - 0.001, 0.0034, 0.003, 10) }
    }
    m.add(p) { $0.turned(x: -0.28).moved(0, 0.012, 0) }
    m.block(Channel.body, 0, 0, 0, 0.15, 0.012, 0.085, 0.004); m.block(Channel.body, 0, 0.004, 0.024, 0.15, 0.016, 0.008, 0.002); m.block(Channel.body, 0, 0.004, -0.034, 0.06, 0.06, 0.01, 0.003)
    return m.fitted(s)
  }
  static func retroConsole(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, h = s.h * 0.72
    m.add(Channel.hardware, .box([-x * 0.95, 0, -z * 0.95], [x * 0.95, h * 0.4, z * 0.95], 0.004)); m.add(Channel.body, .box([-x, h * 0.36, -z], [x, h, z], 0.006))
    m.add(Channel.hardware, .box([-x * 0.62, h - 0.002, -z * 0.55], [x * 0.62, h + 0.002, z * 0.02], 0)); m.add(Channel.second, .box([-x * 0.48, h - 0.004, -z * 0.4], [x * 0.48, s.h, -z * 0.18], 0.003))
    m.add(Channel.accent, .box([-x * 0.36, h + (s.h - h) * 0.2, -z * 0.18], [x * 0.36, h + (s.h - h) * 0.85, -z * 0.17], 0))
    for q in [Float(-1), 1] { m.block(Channel.accent, q * x * 0.6, h - 0.001, z * 0.5, x * 0.3, 0.006, z * 0.16, 0.002); m.add(Channel.hardware, .box([q * x * 0.5 - 0.013, h * 0.48, z - 0.002], [q * x * 0.5 + 0.013, h * 0.86, z + 0.001], 0)) }
    for k in 0..<5 { m.block(Channel.hardware, 0, h - 0.001, z * (0.32 + 0.12 * Float(k)), x * 0.55, 0.0025, z * 0.045, 0) }
    return m.fitted(s)
  }
  static func gameController(_ s: Spec) -> Model {
    var m = Model(); let half: [V2] = [[0, -0.034], [0.03, -0.037], [0.056, -0.034], [0.07, -0.016], [0.078, 0.016], [0.076, 0.044], [0.064, 0.051], [0.052, 0.04], [0.04, 0.022], [0.022, 0.017], [0, 0.016]]
    let o = Solid.curvy(half + half.dropFirst().dropLast().reversed().map { [-$0.x, $0.y] } + [half[0]]).dropLast()
    m.add(Channel.body, Solid.slab(Array(o), y0: 0, y1: 0.034, bevel: 0.011, crease: 70))
    for p in [V2(-0.024, 0.006), V2(0.024, 0.006)] { m.lathe(Channel.hardware, at: [p.x, 0.032, p.y], [[0.006, 0], [0.005, 0.008], [0.0095, 0.011], [0.0095, 0.014], [0.006, 0.0135], [0, 0.0125]], 16) }
    for k in 0..<4 { let a = Float(k) * .pi / 2; m.add(Channel.accent, Solid.cylinder(0.0046, y0: 0.032, y1: 0.038, 12, bevel: 0.001).moved(0.05 + 0.0105 * cos(a), 0, -0.012 + 0.0105 * sin(a))) }
    m.block(Channel.hardware, -0.05, 0.032, -0.012, 0.026, 0.005, 0.0085, 0.001); m.block(Channel.hardware, -0.05, 0.032, -0.012, 0.0085, 0.005, 0.026, 0.001)
    m.block(Channel.hardware, 0, 0.032, -0.016, 0.034, 0.0035, 0.018, 0.001)
    for q in [Float(-1), 1] { m.block(Channel.hardware, q * 0.05, 0.014, -0.033, 0.026, 0.014, 0.012, 0.003) }
    return m.fitted(s)
  }

  static func headphones(_ s: Spec) -> Model {
    var m = Model(); let top: Float = 0.262, y: Float = 0.145, r: Float = 0.076
    m.add(Channel.hardware, Solid.cylinder(0.055, y0: 0, y1: 0.01, 28)); m.add(Channel.hardware, Solid.cylinder(0.007, y0: 0.008, y1: top - 0.014, 12)); m.add(Channel.hardware, .soft([-0.026, top - 0.024, -0.014], [0.026, top - 0.008, 0.014], r: 0.007))
    let arc = (0...16).map { (k: Int) -> V3 in let a = Float(k) / 16 * .pi; return [r * cos(a), y + 0.035 + (top - y - 0.04) * sin(a), 0] }
    m.add(Channel.body, .tube([[r, y, 0]] + arc + [[-r, y, 0]], 10) { _ in [0.014, 0.0055] })
    for q in [Float(-1), 1] {
      func cup(_ c: String, _ p: [V2]) { m.add(c, Solid.lathe(p, 22, crease: 50).turned(z: -q * .pi / 2).scaled([1, 1.18, 1]).moved(q * (r - 0.006), y, 0)) }
      cup(Channel.body, [[0, 0], [0.034, 0], [0.037, 0.006], [0.034, 0.018], [0.022, 0.024], [0, 0.025]]); cup(Channel.accent, [[0, -0.016], [0.018, -0.017], [0.03, -0.013], [0.034, -0.006], [0.032, 0.002], [0, 0.002]])
    }
    return m.fitted(s)
  }
  static func smartSpeaker(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2, h = s.h
    m.lathe(Channel.body, Solid.curvy([[0, 0], [r * 0.8, 0], [r * 0.95, h * 0.06], [r, h * 0.3], [r, h * 0.7], [r * 0.94, h * 0.9], [r * 0.82, h * 0.965]]) + [[0, h * 0.965]], 32)
    m.add(Channel.hardware, Solid.cylinder(r * 0.78, y0: h * 0.95, y1: h, 28, bevel: 0.002)); m.add(Channel.accent, Solid.torus(r * 0.8, 0.0028, y: h * 0.972, 32, 6))
    for q in [Float(-1), 1] { m.block(Channel.accent, q * r * 0.35, h - 0.001, 0, r * 0.24, 0.0012, r * 0.05, 0) }
    return m.fitted(s)
  }
  static func recordPlayer(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, foot: Float = 0.015, top: Float = 0.1, r = min(x * 0.7, z * 0.86), cx = -x + r + 0.02
    for a in [-x + 0.04, x - 0.04] { for b in [-z + 0.04, z - 0.04] { m.add(Channel.hardware, Solid.cylinder(0.018, y0: 0, y1: foot + 0.002, 14).moved(a, 0, b)) } }
    m.add(Channel.body, .box([-x, foot, -z], [x, top, z], 0.005))
    m.add(Channel.hardware, Solid.cylinder(r, y0: top - 0.002, y1: top + 0.012, 44).moved(cx, 0, 0)); for k in 1...4 { m.add(Channel.hardware, Solid.torus(r * (0.42 + 0.12 * Float(k)), 0.0012, y: top + 0.012, 36, 4).moved(cx, 0, 0)) }
    m.add(Channel.accent, Solid.cylinder(r * 0.32, y0: top + 0.01, y1: top + 0.014, 28, bevel: 0.0006).moved(cx, 0, 0)); m.add(Channel.hardware, Solid.cylinder(0.003, y0: top, y1: top + 0.022, 8).moved(cx, 0, 0))
    let ax = x - 0.045, az = -z * 0.55
    m.add(Channel.hardware, Solid.cylinder(0.024, y0: top - 0.002, y1: top + 0.022, 18).moved(ax, 0, az)); m.add(Channel.accent, .tube([[ax, top + 0.03, az - 0.035], [ax, top + 0.03, z * 0.25], [ax - 0.05, top + 0.022, z * 0.52]], 0.0042, 8)); m.block(Channel.hardware, ax - 0.054, top + 0.013, z * 0.54, 0.018, 0.01, 0.032, 0.002); m.block(Channel.hardware, ax, top + 0.02, az - 0.035, 0.028, 0.022, 0.028, 0.004)
    m.dial(Channel.hardware, x - 0.05, (foot + top) / 2, z - 0.002, 0.014, 0.012)
    // Clear lid, propped open.
    let l = s.d * 0.94, deep: Float = 0.05, t: Float = 0.004; var lid = Model()
    lid.add(Channel.glass, .box([-x, deep - t, 0], [x, deep, l], 0)); lid.add(Channel.glass, .box([-x, 0, l - t], [x, deep - t, l], 0))
    for q in [Float(-1), 1] { lid.add(Channel.glass, .box([q * x, 0, 0], [q * (x - t), deep - t, l - t], 0)) }
    let lean = asin(clamp((s.h - top - 0.02) / l, 0.1, 0.95)); m.add(lid) { $0.turned(x: -lean).moved(0, top + 0.004, -z + deep * sin(lean)) }
    return m.fitted(s)
  }
  static func printer(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, h = s.h * 0.86, z0 = -s.d / 2, zf = s.d * 0.3
    m.add(Channel.body, .box([-x, 0.006, z0], [x, h, zf], 0.012)); m.add(Channel.hardware, .box([-x * 0.94, 0, z0 + 0.02], [x * 0.94, 0.01, zf - 0.02], 0))
    m.add(Channel.hardware, .box([-x * 0.7, h * 0.2, zf - 0.004], [x * 0.7, h * 0.46, zf + 0.001], 0)); m.add(Channel.hardware, .box([-x * 0.62, h * 0.16, zf - 0.02], [x * 0.62, h * 0.2, s.d / 2], 0.002))
    m.add(Channel.paper, .box([-x * 0.5, h * 0.2, zf - 0.02], [x * 0.5, h * 0.2 + 0.006, s.d / 2 - 0.012], 0)); m.add(Channel.hardware, .box([-x * 0.9, h - 0.001, z0 + 0.03], [x * 0.9, h + 0.003, zf - 0.05], 0.001))
    m.add(Channel.screen, .box([-x * 0.86, h * 0.62, zf - 0.002], [-x * 0.42, h * 0.9, zf + 0.002], 0)); m.add(Channel.paper, Solid.box([-x * 0.5, 0, -0.003], [x * 0.5, s.h - h + 0.05, 0.003], 0).turned(x: -0.35).moved(0, h - 0.03, z0 + 0.05))
    return m.fitted(s)
  }
  static func arcadeCabinet(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, t: Float = 0.022, h = s.h, z = s.d / 2
    // Outline of a side panel as (z, y).
    let o: [V2] = [[-z, 0], [z * 0.72, 0], [z * 0.72, h * 0.46], [z, h * 0.53], [z, h * 0.575], [z * 0.5, h * 0.62], [z * 0.28, h * 0.83], [z * 0.62, h * 0.88], [z * 0.62, h * 0.985], [z * 0.56, h], [-z * 0.8, h], [-z, h * 0.9]]
    for q in [Float(-1), 1] { m.add(Channel.accent, Solid.plate(o.map { [-$0.x, $0.y] }, z0: 0, z1: t, bevel: 0.004).turned(y: .pi / 2).moved(q > 0 ? x - t : -x, 0, 0)) }
    let i = x - t
    m.add(Channel.body, .box([-i, 0.03, -z * 0.94], [i, h * 0.46, z * 0.68], 0)); m.add(Channel.body, .box([-i, h * 0.46, -z * 0.94], [i, h * 0.97, -z * 0.1], 0)); m.add(Channel.body, .box([-i, h * 0.87, -z * 0.2], [i, h * 0.985, z * 0.56], 0))
    func slope(_ c: String, _ a: V2, _ b: V2, _ w: Float, _ thick: Float, lift: Float = 0) { // (z, y) ends of a sloped panel
      let d = b - a, l = simd_length(d), turn = atan2(d.y, -d.x); m.add(c, Solid.box([-w, -thick, -l], [w, lift, 0], 0.002).turned(x: turn).moved(0, a.y, a.x))
    }
    slope(Channel.body, [z * 0.96, h * 0.565], [z * 0.46, h * 0.61], i, 0.05); slope(Channel.body, [z * 0.46, h * 0.625], [z * 0.24, h * 0.84], i, 0.06); slope(Channel.screen, [z * 0.44, h * 0.645], [z * 0.262, h * 0.82], i * 0.82, 0.02, lift: 0.006)
    m.add(Channel.glow, .box([-i * 0.97, h * 0.892, z * 0.55], [i * 0.97, h * 0.972, z * 0.585], 0.002))
    let deck = { (u: Float) -> V2 in [mix(z * 0.96, z * 0.46, u), mix(h * 0.565, h * 0.61, u)] }
    for q in [Float(-1), 1] {
      let p = deck(0.5), j = V3(q * i * 0.62, p.y, p.x); m.add(Channel.body, .tube([j, j + [0, 0.065, 0]], 0.005, 8)); m.add(Channel.accent, Solid.ball([0.017, 0.017, 0.017], 14).moved(j + [0, 0.072, 0]))
      for k in 0..<6 { let b = deck(0.32 + 0.34 * Float(k / 3)); m.add(Channel.accent, Solid.cylinder(0.013, y0: -0.004, y1: 0.01, 12).moved(q * i * 0.62 + 0.06 + 0.036 * Float(k % 3) - (q > 0 ? 0.02 : 0), b.y, b.x)) }
    }
    m.add(Channel.body, .box([-i * 0.4, h * 0.14, z * 0.67], [i * 0.4, h * 0.34, z * 0.7], 0.003)); for q in [Float(-1), 1] { m.add(Channel.accent, .box([q * i * 0.18 - 0.03, h * 0.27, z * 0.695], [q * i * 0.18 + 0.03, h * 0.31, z * 0.715], 0.002)) }
    return m.fitted(s)
  }

  static func coffeeMaker(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, h = s.h, base = h * 0.1, arm = h * 0.66
    m.add(Channel.body, .box([-x, 0, -z], [x, base, z], 0.008)); m.add(Channel.body, .box([-x, base - 0.01, -z], [x, h, -z + s.d * 0.36], 0.008)); m.add(Channel.body, .box([-x, arm, -z], [x, h, z * 0.86], 0.012))
    let r = min(x * 0.78, s.d * 0.29), cz = z - r - 0.012, t = arm - base - 0.02
    m.add(Channel.hardware, Solid.cylinder(r * 0.95, y0: base - 0.001, y1: base + 0.004, 24).moved(0, 0, cz))
    m.add(Channel.glass, Solid.lathe(Solid.curvy([[0, 0], [r * 0.82, 0], [r, t * 0.2], [r * 0.98, t * 0.45], [r * 0.72, t * 0.8], [r * 0.7, t * 0.86]]) + [[0, t * 0.86]], 24).moved(0, base + 0.005, cz)); m.add(Channel.hardware, Solid.cylinder(r * 0.73, y0: base + 0.005 + t * 0.85, y1: base + 0.005 + t * 0.95, 22).moved(0, 0, cz))
    m.add(Channel.hardware, .tube([[r * 0.5, base + t * 0.85, cz + r * 0.5], [r * 0.86, base + t * 0.8, cz + r * 0.86], [r * 0.9, base + t * 0.4, cz + r * 0.8], [r * 0.68, base + t * 0.25, cz + r * 0.62]], 0.0065, 8))
    m.add(Channel.hardware, .box([-x * 0.5, mix(arm, h, 0.3), z * 0.855], [x * 0.5, mix(arm, h, 0.72), z * 0.87], 0)); m.add(Channel.hardware, .box([-x * 0.8, h - 0.002, -z * 0.8], [x * 0.8, h + 0.002, z * 0.6], 0))
    return m.fitted(s)
  }
  static func toaster(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, h = s.h
    m.add(Channel.hardware, .box([-x * 0.9, 0, -z * 0.85], [x * 0.9, 0.016, z * 0.85], 0.003)); m.add(Channel.body, .soft([-x * 0.95, 0.012, -z], [x * 0.95, h, z], r: min(z * 0.55, h * 0.28), n: 5))
    for q in [Float(-1), 1] { m.add(Channel.hardware, .box([-x * 0.68, h - 0.004, q * z * 0.3 - z * 0.14], [x * 0.68, h + 0.0015, q * z * 0.3 + z * 0.14], 0)) }
    m.add(Channel.hardware, .box([x * 0.94, h * 0.2, -0.004], [x * 0.96, h * 0.75, 0.004], 0)); m.add(Channel.hardware, .box([x * 0.94, h * 0.55, -0.018], [x, h * 0.62, 0.018], 0.002)); m.add(Channel.hardware, Solid.cylinder(0.013, y0: 0, y1: 0.01, 14).turned(z: -.pi / 2).moved(x * 0.945, h * 0.22, z * 0.42))
    return m.fitted(s)
  }
}
