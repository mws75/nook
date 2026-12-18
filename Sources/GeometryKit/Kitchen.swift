import Foundation
import simd

extension FurnitureBuilder {
  static let worktop: Float = 0.036
  /// Height of the tap above the worktop on sink units; the item's height includes it.
  static func tap(_ s: Spec) -> Float { s.type == "sink_cabinet" ? 0.26 : s.type == "bath_vanity" ? 0.12 : 0 }
  static func counterTop(_ s: Spec) -> Float { s.h - tap(s) }
  static func basin(_ s: Spec) -> (w: Float, d: Float) { s.type == "bath_vanity" ? (min(0.5, s.w * 0.62), min(0.34, s.d * 0.62)) : (min(0.6, s.w - 0.16), min(0.4, s.d * 0.64)) }

  /// Curved spout rising from the origin and reaching `reach` towards +z.
  private static func spout(_ m: inout Model, h: Float, reach: Float, r: Float, at p: V3, channel: String = Channel.hardware) {
    let bend = reach / 2, n = 9
    let path = [V3(0, -0.003, 0), V3(0, h - bend - r, 0)] + (1...n).map { let a = Float($0) / Float(n) * .pi * 0.92; return V3(0, h - bend - r + bend * sin(a), bend - bend * cos(a)) }
    m.add(channel, Solid.tube(path, r, 8).moved(p)); m.add(channel, Solid.cylinder(r * 2, y0: -0.002, y1: 0.01, 14).moved(p))
    m.add(channel, Solid.tube([[r, min(0.045, h * 0.3), 0], [0.055, min(0.06, h * 0.45), 0.004]], r * 0.6, 6).moved(p))
  }
  /// Slab with a rounded rectangular basin let into it.
  private static func counter(_ channel: String, _ bowl: String, _ m: inout Model, w: Float, z0: Float, z1: Float, y0: Float, y1: Float, basin b: (w: Float, d: Float), deep: Float, offset: Float = 0.015) {
    let cz = (z0 + z1) / 2, n = 4, outer = Solid.roundRect(w, z1 - z0, r: 0.004, n), hole = Solid.roundRect(b.w, b.d, r: 0.05, n).map { $0 + [0, offset] }
    let at = { (q: [V2], y: Float, k: Float, c: V2) -> [V3] in q.map { let v = c + ($0 - c) * k; return [v.x, y, v.y + cz] } }, o = V2(0, offset)
    m.add(channel, .loft([at(hole, y0, 1, o), at(outer, y0, 1, o), at(outer, y1 - 0.003, 1, o), at(Solid.inset(outer, 0.003), y1, 1, o), at(hole, y1, 1, o), at(hole, y0, 1, o)], capStart: false, capEnd: false, crease: 50))
    m.add(bowl, .loft([at(hole, y1 - 0.001, 1, o), at(hole, y1 - 0.004, 0.985, o), at(hole, y1 - deep * 0.8, 0.95, o), at(hole, y1 - deep, 0.82, o)], capStart: false, capEnd: true, crease: 60))
    m.add(bowl, Solid.cylinder(0.02, y0: y1 - deep - 0.001, y1: y1 - deep + 0.002, 12).moved(0, 0, cz + offset))
  }

  static func cabinet(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, vanity = s.type == "bath_vanity", sink = tap(s) > 0, wall = s.type == "wall_cabinet", tall = s.type == "tall_cabinet", top = counterTop(s)
    let hasTop = !wall && !tall, ty = top - (hasTop ? worktop * (vanity ? 0.7 : 1) : 0), z0 = -s.d / 2, zf = s.d / 2 - proud(s) - (hasTop ? 0.004 : 0), plinth: Float = wall ? 0 : vanity ? 0.14 : 0.1
    if vanity { m.legs("block", w: s.w, d: s.d - proud(s), y: plinth, channel: Channel.body, inset: 0.05, r: 0.02) }
    else if !wall { m.add(Channel.body, .box([-x + 0.002, 0, z0], [x - 0.002, plinth + 0.002, zf - 0.05], 0.001)) }
    // Sink units keep the carcass below the bowl so that it does not poke through.
    let deep: Float = vanity ? 0.12 : 0.19
    if sink {
      m.add(Channel.body, .box([-x, plinth, z0], [x, ty - deep - 0.01, zf], 0.002))
      for (a, b) in [(V3(-x, ty - deep - 0.012, z0), V3(-x + 0.018, ty, zf)), (V3(x - 0.018, ty - deep - 0.012, z0), V3(x, ty, zf)), (V3(-x + 0.018, ty - deep - 0.012, zf - 0.018), V3(x - 0.018, ty, zf)), (V3(-x + 0.018, ty - deep - 0.012, z0), V3(x - 0.018, ty, z0 + 0.018))] { m.add(Channel.body, .box(a, b, 0.001)) }
      counter(Channel.top, vanity ? Channel.top : Channel.hardware, &m, w: s.w, z0: z0, z1: s.d / 2, y0: ty, y1: top, basin: basin(s), deep: deep, offset: vanity ? 0.03 : 0.025)
      let reach = basin(s).d * 0.48
      spout(&m, h: tap(s), reach: vanity ? reach * 0.8 : reach, r: vanity ? 0.009 : 0.011, at: [0, top, z0 + (vanity ? 0.055 : 0.065)])
    } else {
      m.add(Channel.body, .box([-x, plinth, z0], [x, ty, zf], 0.002))
      if hasTop { m.add(Channel.top, .box([-x, ty, z0], [x, top, s.d / 2], 0.004)) }
    }
    let y0 = plinth + 0.002, y1 = ty - 0.004, n = max(1, Int((s.w / 0.5).rounded())), gap: Float = 0.003, w = (s.w - 0.002 + gap) / Float(n), z = zf + frontThick
    if s["layout"] == "drawers" {
      let fractions: [Float] = [0.42, 0.34, 0.24]; var y = y0
      for f in fractions { let h = (y1 - y0) * f; m.front(-x + 0.001, x - 0.001, y, y + h - gap, z: zf, style: s["front"]); m.handle(s["handles"], x: 0, y: y + h - 0.06, z: z, upright: false, length: min(0.24, s.w * 0.4)); y += h }
      return m
    }
    for k in 0..<n {
      let a = -x + 0.001 + Float(k) * w, b = a + w - gap, left = k % 2 == 0 && k + 1 < n, hx = left || n == 1 ? b - 0.03 : a + 0.03
      if tall {
        let split = y0 + (y1 - y0) * 0.6
        m.front(a, b, y0, split - gap, z: zf, style: s["front"]); m.front(a, b, split, y1, z: zf, style: s["front"])
        m.handle(s["handles"], x: hx, y: split - 0.2, z: z, upright: true, length: 0.2); m.handle(s["handles"], x: hx, y: split + 0.16, z: z, upright: true, length: 0.2)
      } else if !wall, !sink {
        let split = y1 - 0.15
        m.front(a, b, y0, split - gap, z: zf, style: s["front"]); m.front(a, b, split, y1, z: zf, style: "flat")
        m.handle(s["handles"], x: hx, y: split - 0.12, z: z, upright: true, length: 0.13); m.handle(s["handles"], x: (a + b) / 2, y: (split + y1) / 2, z: z, upright: false, length: 0.13)
      } else {
        m.front(a, b, y0, y1, z: zf, style: s["front"])
        m.handle(s["handles"], x: hx, y: wall ? y0 + min(0.13, (y1 - y0) * 0.3) : y1 - 0.12, z: z, upright: true, length: 0.13)
      }
    }
    return m
  }

  /// Overhang on the seating side, which is the back.
  static func islandOverhang(_ s: Spec) -> Float { s.d > 0.8 ? 0.28 : 0.04 }
  static func island(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2 - 0.025, t: Float = 0.042, ty = s.h - t, z0 = -s.d / 2 + islandOverhang(s), zf = s.d / 2 - proud(s) - 0.012, plinth: Float = 0.09
    m.add(Channel.body, .box([-x + 0.02, 0, z0 + 0.02], [x - 0.02, plinth + 0.002, zf - 0.05], 0.001)); m.add(Channel.body, .box([-x, plinth, z0], [x, ty, zf], 0.003))
    m.add(Channel.top, .box([-s.w / 2, ty, -s.d / 2], [s.w / 2, s.h, s.d / 2], 0.005))
    let n = max(2, Int((s.w / 0.45).rounded())), w = (2 * x + 0.001) / Float(n), y1 = ty - 0.004, split = y1 - 0.16, z = zf + frontThick
    for k in 0..<n {
      let a = -x + Float(k) * w, b = a + w - 0.003, hx = k % 2 == 0 && k + 1 < n ? b - 0.03 : a + 0.03
      m.front(a, b, plinth + 0.002, split - 0.003, z: zf, style: s["front"]); m.front(a, b, split, y1, z: zf, style: "flat")
      m.handle(s["handles"], x: hx, y: split - 0.12, z: z, upright: true, length: 0.13); m.handle(s["handles"], x: (a + b) / 2, y: (split + y1) / 2, z: z, upright: false, length: 0.13)
    }
    var panels = Model() // plain panelling where the stools go
    for k in 0..<n { let a = -x + Float(k) * w; panels.front(a, a + w - 0.003, plinth + 0.002, y1, z: 0, style: "shaker", thick: 0.014) }
    m.add(panels) { $0.turned(y: .pi).moved(0, 0, z0) }
    return m
  }

  // MARK: Appliances

  private static func bar(_ m: inout Model, _ a: V3, _ b: V3, r: Float = 0.011, post: Float = 0.04) {
    let d = unit(b - a); m.add(Channel.hardware, .tube([a, b], r, 10))
    for p in [a + d * 0.05, b - d * 0.05] { m.add(Channel.hardware, .tube([p, p - [0, 0, post]], r * 0.75, 6)) }
  }
  static func refrigerator(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, out: Float = 0.052, door: Float = 0.065, zf = s.d / 2 - out, zb = zf - door, y0: Float = 0.05, g: Float = 0.006
    m.add(Channel.body, .box([-x + 0.004, 0.02, -s.d / 2], [x - 0.004, s.h, zb - 0.008], 0.008)); m.add(Channel.hardware, .box([-x + 0.03, 0, -s.d / 2 + 0.04], [x - 0.03, y0, zb - 0.02], 0.002))
    func leaf(_ a: Float, _ b: Float, _ c: Float, _ d: Float) { m.add(Channel.body, .soft([a, c, zb], [b, d, zf], r: 0.016)) }
    let z = zf + 0.04
    switch s["doors"] {
    case "side":
      let split = -x + s.w * 0.43
      leaf(-x, split - g / 2, y0, s.h); leaf(split + g / 2, x, y0, s.h)
      bar(&m, [split - 0.045, s.h * 0.32, z], [split - 0.045, s.h * 0.72, z]); bar(&m, [split + 0.045, s.h * 0.32, z], [split + 0.045, s.h * 0.72, z])
      m.add(Channel.hardware, .box([-x + s.w * 0.11, s.h * 0.52, zf - 0.004], [split - s.w * 0.12, s.h * 0.7, zf + 0.003], 0.002))
    case "top":
      let split = s.h * 0.7
      leaf(-x, x, y0, split - g / 2); leaf(-x, x, split + g / 2, s.h)
      bar(&m, [-x + 0.06, split - 0.42, z], [-x + 0.06, split - 0.05, z]); bar(&m, [-x + 0.06, split + 0.05, z], [-x + 0.06, min(s.h - 0.06, split + 0.3), z])
    default:
      let split = y0 + (s.h - y0) * 0.36, french = s.w > 0.8
      leaf(-x, x, y0, split - g / 2)
      bar(&m, [-x * 0.72, split - 0.07, z], [x * 0.72, split - 0.07, z])
      if french {
        leaf(-x, -g / 2, split + g / 2, s.h); leaf(g / 2, x, split + g / 2, s.h)
        for q in [Float(-1), 1] { bar(&m, [q * 0.045, split + 0.12, z], [q * 0.045, s.h - 0.3, z]) }
      } else { leaf(-x, x, split + g / 2, s.h); bar(&m, [-x + 0.06, split + 0.06, z], [-x + 0.06, split + 0.46, z]) }
    }
    return m
  }
  static func cooker(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, out: Float = 0.05, zf = s.d / 2 - out, top = s.h - 0.02, panel = top - 0.11
    m.add(Channel.body, .box([-x, 0.06, -s.d / 2], [x, top - 0.006, zf - 0.03], 0.003)); m.add(Channel.hardware, .box([-x + 0.02, 0, -s.d / 2 + 0.03], [x - 0.02, 0.07, zf - 0.07], 0.002))
    m.add(Channel.glass, .box([-x + 0.002, top - 0.008, -s.d / 2 + 0.002], [x - 0.002, top, zf - 0.004], 0.003))
    m.add(Channel.body, .box([-x, panel, zf - 0.035], [x, top - 0.002, zf], 0.006)) // control panel
    m.add(Channel.body, .box([-x + 0.003, 0.25, zf - 0.035], [x - 0.003, panel - 0.005, zf - 0.004], 0.006)); m.add(Channel.glass, .box([-x * 0.72, 0.32, zf - 0.01], [x * 0.72, panel - 0.12, zf - 0.001], 0.003))
    m.add(Channel.body, .box([-x + 0.003, 0.075, zf - 0.035], [x - 0.003, 0.244, zf - 0.004], 0.006))
    bar(&m, [-x * 0.84, panel - 0.055, zf + 0.034], [x * 0.84, panel - 0.055, zf + 0.034])
    let n = s.w > 0.8 ? 6 : 5
    for k in 0..<n { m.add(Channel.hardware, Solid.lathe([[0.021, -0.002], [0.021, 0.006], [0.016, 0.012], [0.0145, 0.032], [0, 0.034]], 14).turned(x: .pi / 2).moved(mix(-x * 0.78, x * 0.78, Float(k) / Float(n - 1)), (panel + top) / 2, zf)) }
    for (k, p) in [V2(-0.48, -0.5), V2(0.48, -0.5), V2(-0.48, 0.42), V2(0.48, 0.42)].enumerated() {
      let c = V3(p.x * x, top, p.y * (s.d / 2 - 0.05) - 0.02), r: Float = min(k % 3 == 0 ? 0.052 : 0.042, s.w * 0.08)
      m.lathe(Channel.hardware, at: c, [[r, -0.001], [r, 0.007], [r * 0.75, 0.011], [0, 0.011]], 16)
      let a = min(0.115, s.w * 0.17)
      for q in [V3(a, 0, 0.005), V3(0.005, 0, a)] { m.add(Channel.hardware, .box(c + [-q.x, 0.011, -q.z], c + [q.x, 0.02, q.z], 0.001)) }
    }
    return m
  }
  static func hood(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, low: Float = min(0.05, s.h * 0.25), slope = min(0.2, s.h * 0.38), cw = min(0.3, s.w * 0.42), cd = min(0.27, s.d * 0.55)
    m.add(Channel.body, .box([-x, 0, -z], [x, low, z], 0.004))
    let ring = { (w: Float, d: Float, y: Float) -> [V3] in Solid.roundRect(w, d, r: 0).map { [$0.x, y, -z + d / 2 + $0.y] } }
    m.add(Channel.body, .loft([ring(s.w - 0.01, s.d - 0.006, low - 0.002), ring(cw, cd, low + slope)], crease: 20))
    m.add(Channel.body, .box([-cw / 2, low + slope - 0.002, -z], [cw / 2, s.h, -z + cd], 0.003))
    return m
  }
  static func dishwasher(_ whole: Spec) -> Model {
    var s = whole, m = Model(); let x = s.w / 2, zf = s.d / 2 - 0.045
    // Made as tall as a counter it stands in a run of cabinets, with the worktop carried over it.
    if whole.h > 0.895 { s.size.y -= worktop; m.add(Channel.top, .box([-x, s.h, -s.d / 2], [x, whole.h, s.d / 2], 0.004)) }
    m.add(Channel.body, .box([-x, 0.08, -s.d / 2], [x, s.h, zf - 0.03], 0.003)); m.add(Channel.hardware, .box([-x + 0.02, 0, -s.d / 2 + 0.04], [x - 0.02, 0.085, zf - 0.07], 0.002))
    m.add(Channel.body, .box([-x + 0.002, 0.1, zf - 0.028], [x - 0.002, s.h - 0.085, zf], 0.006)); m.add(Channel.body, .box([-x + 0.002, s.h - 0.08, zf - 0.028], [x - 0.002, s.h - 0.003, zf], 0.006))
    m.add(Channel.hardware, .box([0.04, s.h - 0.056, zf - 0.002], [x - 0.04, s.h - 0.03, zf + 0.002], 0.001)); bar(&m, [-x * 0.8, s.h - 0.135, zf + 0.034], [x * 0.8, s.h - 0.135, zf + 0.034], r: 0.01, post: 0.036)
    return m
  }
  static func microwave(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, zf = s.d / 2 - 0.028, split = x - s.w * 0.24
    for q in [V2(-1, -1), V2(1, -1), V2(-1, 1), V2(1, 1)] { m.add(Channel.hardware, Solid.cylinder(0.012, y0: 0, y1: 0.012, 8).moved(q.x * (x - 0.05), 0, q.y * (s.d / 2 - 0.07))) }
    m.add(Channel.body, .box([-x, 0.01, -s.d / 2], [x, s.h, zf - 0.014], 0.008)); m.add(Channel.body, .box([-x + 0.002, 0.012, zf - 0.013], [split - 0.002, s.h - 0.002, zf], 0.005)); m.add(Channel.body, .box([split + 0.002, 0.012, zf - 0.013], [x - 0.002, s.h - 0.002, zf], 0.005))
    m.add(Channel.glass, .box([-x + 0.035, 0.045, zf - 0.004], [split - 0.055, s.h - 0.035, zf + 0.0015], 0.002)); m.add(Channel.glass, .box([split + 0.018, s.h - 0.075, zf - 0.004], [x - 0.018, s.h - 0.03, zf + 0.0015], 0.001))
    bar(&m, [split - 0.026, 0.05, zf + 0.021], [split - 0.026, s.h - 0.04, zf + 0.021], r: 0.007, post: 0.022)
    for (k, y) in [s.h * 0.56, s.h * 0.28].enumerated() { m.add(Channel.hardware, Solid.lathe([[0.023, -0.002], [0.023, 0.004], [0.018, 0.016], [0, 0.017]], 16).turned(x: .pi / 2).scaled(k == 0 ? [1, 1, 1] : [0.85, 0.85, 1]).moved((split + x) / 2, y, zf)) }
    return m
  }
  static func laundry(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, out: Float = 0.035, zf = s.d / 2 - out, panel = s.h - 0.13, r = min(s.w * 0.33, (panel - 0.1) * 0.42), cy = panel * 0.52, dryer = s.type == "dryer"
    m.add(Channel.body, .soft([-x, 0.012, -s.d / 2], [x, s.h, zf], r: 0.014)); m.add(Channel.hardware, .box([-x + 0.04, 0, -s.d / 2 + 0.05], [x - 0.04, 0.02, zf - 0.05], 0))
    m.add(Channel.hardware, .box([-x + 0.02, panel - 0.002, zf - 0.001], [x - 0.02, panel + 0.002, zf + 0.0015], 0)) // seam below the controls
    let disc = { (q: [V2]) -> Solid in Solid.lathe(q, 36, crease: 45).turned(x: .pi / 2).moved(0, cy, zf) }
    m.add(dryer ? Channel.body : Channel.hardware, disc([[r, -0.003], [r, 0.014], [r * 0.95, 0.024], [r * 0.78, 0.024], [r * 0.74, 0.01]]))
    m.add(Channel.glass, disc([[r * 0.76, 0.01], [r * 0.6, dryer ? 0.014 : 0.026], [r * 0.3, dryer ? 0.016 : 0.033], [0, dryer ? 0.016 : 0.035]]))
    m.add(Channel.hardware, .box([r * 0.82, cy - 0.04, zf + 0.018], [r * 0.95, cy + 0.04, zf + out], 0.005))
    m.add(Channel.hardware, Solid.lathe([[0.03, -0.002], [0.03, 0.006], [0.024, 0.024], [0, 0.026]], 20).turned(x: .pi / 2).moved(dryer ? -x * 0.45 : 0, panel + 0.062, zf))
    m.add(Channel.glass, .box([x * 0.3, panel + 0.038, zf - 0.002], [x * 0.82, panel + 0.088, zf + 0.002], 0.001))
    if !dryer { m.add(Channel.body, .box([-x * 0.86, panel + 0.03, zf - 0.002], [-x * 0.28, panel + 0.1, zf + 0.004], 0.002)) }
    return m
  }

  // MARK: Bathroom

  private static func egg(_ w: Float, _ d: Float, z: Float, y: Float, _ n: Int = 28) -> [V3] {
    (0..<n).map { let a = Float($0) / Float(n) * 2 * .pi, c = cos(a), t = -sin(a); return [w / 2 * c * (t > 0 ? 1 : pow(abs(c), -0.18) * 0.98 + 0.02), y, z + d / 2 * t] }
  }
  static func toilet(_ s: Spec) -> Model {
    var m = Model(); let z0 = -s.d / 2, tankD = min(0.2, s.d * 0.27), tankW = s.w * 0.84, seat = min(0.42, s.h * 0.58), bw = min(0.38, s.w * 0.92), front = s.d / 2, bd = front - (z0 + tankD) - 0.01, bz = front - bd / 2
    m.add(Channel.body, .loft([egg(bw * 0.62, bd * 0.8, z: bz - bd * 0.1, y: 0), egg(bw * 0.58, bd * 0.76, z: bz - bd * 0.1, y: 0.03), egg(bw * 0.54, bd * 0.7, z: bz - bd * 0.1, y: seat * 0.4), egg(bw * 0.74, bd * 0.86, z: bz - bd * 0.05, y: seat * 0.68), egg(bw * 0.95, bd * 0.98, z: bz, y: seat * 0.88), egg(bw * 0.96, bd * 0.985, z: bz, y: seat - 0.03)], crease: 70))
    for (y, k) in [(seat - 0.031, Float(1)), (seat - 0.012, 0.985)] { // seat and lid
      m.add(Channel.body, .loft([egg(bw * k * 0.97, bd * k * 0.985, z: bz, y: y), egg(bw * k, bd * k, z: bz, y: y + 0.005), egg(bw * k, bd * k, z: bz, y: y + 0.012), egg(bw * k * 0.95, bd * k * 0.96, z: bz, y: y + 0.018)], crease: 60))
    }
    m.add(Channel.body, .box([-bw * 0.3, 0, z0 + 0.02], [bw * 0.3, seat - 0.04, z0 + tankD + 0.06], 0.02))
    m.add(Channel.body, .soft([-tankW / 2, seat - 0.05, z0], [tankW / 2, s.h - 0.035, z0 + tankD], r: 0.025, n: 3)); m.add(Channel.body, .soft([-s.w / 2, s.h - 0.04, z0], [s.w / 2, s.h - 0.005, z0 + tankD + 0.012], r: 0.012))
    m.add(Channel.hardware, Solid.cylinder(0.026, y0: s.h - 0.008, y1: s.h, 18).moved(0, 0, z0 + tankD / 2))
    return m
  }
  static func bathRim(_ s: Spec) -> Float { s.h - 0.09 }
  static func bathtub(_ s: Spec) -> Model {
    var m = Model(); let rim = bathRim(s), free = s["style"] == "freestanding", n = 10, deep = rim - 0.1
    func ring(_ w: Float, _ d: Float, _ y: Float, r: Float) -> [V3] { Solid.roundRect(w, d, r: r, n).map { [$0.x, y, $0.y] } }
    let w = s.w, d = s.d, r: Float = free ? d * 0.49 : 0.02, e: Float = free ? 0.045 : 0.085, ir = d * 0.36
    let outside = free ? [ring(w * 0.8, d * 0.72, 0, r: d * 0.35), ring(w * 0.82, d * 0.75, 0.02, r: d * 0.37), ring(w * 0.87, d * 0.85, rim * 0.35, r: d * 0.42), ring(w * 0.93, d * 0.92, rim * 0.7, r: d * 0.45), ring(w * 0.985, d * 0.98, rim - 0.03, r: r), ring(w, d, rim - 0.014, r: r), ring(w * 0.995, d * 0.99, rim, r: r)]
      : [ring(w, d, 0, r: r), ring(w, d, rim - 0.01, r: r), ring(w - 0.008, d - 0.008, rim, r: r)]
    m.add(Channel.body, .loft(outside + [ring(w - 2 * e, d - 2 * e, rim, r: free ? d * 0.45 : ir), ring(w - 2 * e - 0.012, d - 2 * e - 0.012, rim - 0.012, r: ir), ring(w * 0.8, d * 0.7, rim - deep * 0.6, r: d * 0.33), ring(w * 0.74, d * 0.6, rim - deep * 0.93, r: d * 0.29), ring(w * 0.66, d * 0.48, rim - deep, r: d * 0.23)], crease: 60))
    if !free { m.add(Channel.body, .box([-w / 2 + 0.09, 0.07, d / 2 - 0.006], [w / 2 - 0.09, rim - 0.09, d / 2 + 0.0], 0.003)) }
    var t = Model(); spout(&t, h: 0.09, reach: 0.1, r: 0.011, at: .zero)
    let p = V3(-w / 2 + (free ? 0.03 : 0.045), rim, 0); m.add(t) { $0.turned(y: .pi / 2).moved(p) }
    for q in [Float(-1), 1] { m.add(Channel.hardware, Solid.cylinder(0.017, 0.013, y0: -0.003, y1: 0.034, 12).moved(p + [0, 0, q * 0.08])) }
    m.add(Channel.hardware, Solid.cylinder(0.026, y0: rim - deep - 0.001, y1: rim - deep + 0.003, 14).moved(-w * 0.22, 0, 0))
    return m
  }
  static let showerTray: Float = 0.06
  static func shower(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, tray = showerTray, e: Float = 0.045
    func ring(_ i: Float, _ y: Float) -> [V3] { Solid.roundRect(s.w - 2 * i, s.d - 2 * i, r: max(0.005, 0.03 - i * 0.2), 3).map { [$0.x, y, $0.y] } }
    m.add(Channel.body, .loft([ring(0, 0), ring(0, tray - 0.005), ring(0.005, tray), ring(e, tray), ring(e + 0.012, tray * 0.55)], crease: 50))
    m.add(Channel.hardware, Solid.cylinder(0.045, y0: tray * 0.55 - 0.001, y1: tray * 0.55 + 0.003, 18).moved(0, 0, z * 0.45))
    // Back and left sides go against walls. Glass fills the front and the right side.
    let g: Float = 0.004, top = s.h - 0.06, door = s.w * 0.56
    m.add(Channel.glass, .box([x - 0.026 - g, tray, -z + 0.01], [x - 0.026 + g, top, z - 0.02], 0.001)); m.add(Channel.glass, .box([-x + 0.01, tray, z - 0.026 - g], [x - door - 0.03, top, z - 0.026 + g], 0.001)); m.add(Channel.glass, .box([x - door - 0.024, tray + 0.008, z - 0.026 - g], [x - 0.034, top, z - 0.026 + g], 0.001))
    for q in [(V3(-x, top, z - 0.036), V3(x, top + 0.022, z - 0.014)), (V3(x - 0.036, top, -z), V3(x - 0.014, top + 0.022, z - 0.036)), (V3(x - 0.036, tray, z - 0.036), V3(x - 0.016, top, z - 0.016)), (V3(-x, tray, z - 0.036), V3(-x + 0.018, top, z - 0.016)), (V3(x - 0.036, tray, -z), V3(x - 0.016, top, -z + 0.018))] { m.add(Channel.hardware, .box(q.0, q.1, 0.002)) }
    m.add(Channel.hardware, .tube([[x - door + 0.05, 0.95, z - 0.006], [x - door + 0.05, 1.25, z - 0.006]], 0.0065, 8)); for y in [Float(0.98), 1.22] { m.add(Channel.hardware, .tube([[x - door + 0.05, y, z - 0.006], [x - door + 0.05, y, z - 0.024]], 0.005, 6)) }
    // Riser, rain head and mixer on the back wall.
    let reach = min(0.34, s.d * 0.38)
    m.add(Channel.hardware, .tube([[0, 1, -z + 0.035], [0, s.h - 0.06, -z + 0.035], [0, s.h - 0.02, -z + 0.06], [0, s.h - 0.0125, -z + 0.12], [0, s.h - 0.0125, -z + reach]], 0.0105, 8))
    m.add(Channel.hardware, Solid.cylinder(0.105, y0: s.h - 0.05, y1: s.h - 0.036, 24).moved(0, 0, -z + reach)); m.add(Channel.hardware, Solid.cylinder(0.014, y0: s.h - 0.04, y1: s.h - 0.006, 10).moved(0, 0, -z + reach))
    m.add(Channel.hardware, .box([-0.12, 0.98, -z + 0.015], [0.12, 1.02, -z + 0.055], 0.008)); for q in [Float(-1), 1] { m.add(Channel.hardware, Solid.cylinder(0.021, y0: -0.022, y1: 0.022, 14).turned(z: .pi / 2).moved(q * 0.14, 1, -z + 0.035)) }
    return m
  }
  static func pedestalSink(_ s: Spec) -> Model {
    var m = Model(); let rim = s.h - 0.1, w = s.w, d = s.d, r = min(w, d) * 0.36
    func ring(_ a: Float, _ b: Float, _ y: Float, _ q: Float, z: Float = 0) -> [V3] { Solid.roundRect(a, b, r: q, 6).map { [$0.x, y, $0.y + z] } }
    m.add(Channel.body, .loft([ring(w * 0.34, d * 0.4, rim - 0.2, d * 0.18, z: -d * 0.12), ring(w * 0.7, d * 0.76, rim - 0.14, d * 0.3, z: -d * 0.06), ring(w * 0.94, d * 0.95, rim - 0.07, r, z: -d * 0.02), ring(w, d, rim - 0.035, r), ring(w, d, rim - 0.008, r), ring(w * 0.985, d * 0.985, rim, r), ring(w * 0.8, d * 0.62, rim, d * 0.27, z: d * 0.1), ring(w * 0.76, d * 0.57, rim - 0.014, d * 0.26, z: d * 0.1), ring(w * 0.6, d * 0.42, rim - 0.1, d * 0.2, z: d * 0.1), ring(w * 0.3, d * 0.2, rim - 0.125, d * 0.09, z: d * 0.1)], crease: 55))
    m.add(Channel.body, Solid.lathe([[0, 0], [0.115, 0], [0.118, 0.012], [0.1, 0.035], [0.076, 0.1], [0.068, rim * 0.5], [0.08, rim - 0.18], [0.1, rim - 0.12], [0, rim - 0.12]], 24, crease: 50).moved(0, 0, -d * 0.12))
    spout(&m, h: 0.1, reach: d * 0.26, r: 0.009, at: [0, rim, -d / 2 + 0.06])
    return m
  }
  static func medicineCabinet(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, zf = s.d / 2 - 0.018
    m.add(Channel.body, .box([-x, 0, -s.d / 2], [x, s.h, zf - 0.002], 0.003)); m.add(Channel.body, .box([-x, 0, zf], [x, s.h, s.d / 2 - 0.004], 0.003)); m.add(Channel.mirror, .box([-x + 0.014, 0.014, zf + 0.005], [x - 0.014, s.h - 0.014, s.d / 2], 0.002))
    return m
  }
  /// The height covers the towel, which hangs to the bottom of the item.
  static func towelRail(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, r = min(0.009, s.d * 0.14), t: Float = 0.007, o = r + 0.002, y = s.h - o - t, z = s.d / 2 - o - t, w = min(0.42, s.w * 0.62)
    m.add(Channel.body, .tube([[-x, y, z], [x, y, z]], r, 12))
    for q in [Float(-1), 1] {
      m.add(Channel.body, Solid.cylinder(0.021, y0: 0, y1: 0.01, 16).turned(x: .pi / 2).moved(q * (x - 0.026), y, -s.d / 2)); m.add(Channel.body, .tube([[q * (x - 0.026), y, -s.d / 2 + 0.005], [q * (x - 0.026), y, z]], r * 0.85, 8))
    }
    // Outline of the folded towel seen from the side, as (z, y), then swept along x.
    let arc = (0...6).map { (k: Int) -> V2 in let a = Float(k) / 6 * .pi; return [cos(a), sin(a)] }, c = V2(z, y)
    let outer = [V2(z + o + t, 0)] + arc.map { c + $0 * (o + t) } + [V2(z - o - t, y * 0.22)], inner = [V2(z + o, 0)] + arc.map { c + $0 * o } + [V2(z - o, y * 0.22)]
    let sideways = simd_quatf(simd_float3x3([0, 0, 1], [1, 0, 0], [0, 1, 0]))
    m.add(Channel.accent, Solid.slab(outer + inner.reversed(), y0: -w / 2, y1: w / 2, bevel: 0.002, crease: 50).turned(sideways).moved(0.02, 0, 0))
    return m
  }
}
