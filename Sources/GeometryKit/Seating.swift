import Foundation
import simd

extension FurnitureBuilder {
  /// Measurements of an upholstered seat that the mesh and the collision shape must agree on.
  struct Couch {
    var armW: Float, armTop: Float, leg: Float, seatTop: Float, seatBottom: Float, back: Float = 0.17, run: Float
    init(_ s: Spec) {
      let low = s["legs"] == "plinth"
      armW = min(s["arms"] == "slim" ? 0.085 : s["arms"] == "round" ? 0.19 : 0.16, s.w * 0.17)
      if s.type == "armchair" { armW = min(0.15, s.w * 0.19) }
      armTop = min(s.h * 0.75, 0.64); leg = low ? 0.035 : s.type == "sofa_apartment" ? 0.15 : 0.12
      seatTop = clamp(s.h * 0.52, 0.34, 0.46); seatBottom = seatTop - 0.15
      run = ["sectional_l", "sofa_chaise"].contains(s.type) ? min(0.95, s.d * 0.62) : s.d
    }
  }

  static func sofa(_ s: Spec) -> Model {
    let c = Couch(s), corner = s.type == "sectional_l", chaise = s.type == "sofa_chaise", x = s.w / 2, z0 = -s.d / 2, z1 = s.d / 2
    var m = Model()
    let runFront = z0 + c.run, inner = z0 + c.back, armL = -x + c.armW
    let returnW = corner ? c.run : min(0.98, s.w * 0.4)
    let armRight = corner ? x - c.back : x - c.armW

    // Frame: base, back and arms.
    m.add(Channel.body, .soft([-x + c.armW * 0.5, c.leg, z0 + 0.02], [x - c.armW * 0.5, c.seatBottom + 0.02, runFront - 0.025], r: 0.03, n: 1))
    if corner || chaise { m.add(Channel.body, .soft([x - returnW + 0.01, c.leg, z0 + 0.1], [x - 0.02, c.seatBottom + 0.02, z1 - 0.025], r: 0.03, n: 1)) }
    backRest(&m, s, c, x0: -x, x1: x, z: z0)
    func arm(_ a: Float, _ b: Float, _ za: Float, _ zb: Float, out: Float) {
      switch s["arms"] {
      case "round":
        let r = min(b - a, 0.2) / 2
        m.add(Channel.body, .soft([a, c.leg, za], [b, c.armTop, zb], r: r * 0.98, n: 2, cuts: 2, puff: [0.012, 0.01, 0.014]))
      case "slim": m.add(Channel.body, .soft([a, c.leg, za], [b, c.armTop - 0.03, zb], r: 0.028))
      default: m.add(Channel.body, .soft([a, c.leg, za], [b, c.armTop, zb], r: 0.04, puff: [0, 0.008, 0]))
      }
    }
    arm(-x, armL, z0 + 0.04, runFront - 0.008, out: -1)
    if corner {
      m.add(Channel.body, .soft([x - c.back, c.leg, z0 + 0.04], [x, s.h - 0.1, z1 - 0.02], r: 0.06))
      let t = min(c.armW, 0.18)
      m.add(Channel.body, .soft([x - c.run + 0.01, c.leg, z1 - t], [x - 0.01, c.armTop, z1 - 0.008], r: s["arms"] == "round" ? t * 0.48 : 0.04))
      var row = Model(); let z = runFront, end = z1 - t
      cushions(&row, s, c, length: end - z, depth: c.run - c.back, pillow: false)
      m.add(row) { $0.turned(y: -.pi / 2).moved(x - c.back, 0, z) }
    } else { arm(x - c.armW, x, z0 + 0.04, runFront - 0.008, out: 1) }

    // Loose cushions.
    var row = Model()
    let end = corner ? x - c.run : chaise ? x - returnW : armRight
    cushions(&row, s, c, length: end - armL, depth: c.run - c.back, pillow: true, bothEnds: !corner && !chaise)
    if corner || chaise {
      let w = armRight - end
      let long = chaise ? z1 - inner : c.run - c.back
      seat(&row, c, x0: end - armL, x1: end - armL + w, depth: long)
      if s["back"] == "cushions" { backCushion(&row, s, c, x0: end - armL, x1: end - armL + w) }
      if s["pillows"] == "yes" { throwPillow(&row, s, c, x: end - armL + w - 0.24, turn: -0.35) }
    }
    m.add(row) { $0.moved(armL, 0, inner) }

    if corner || chaise {
      // Legs follow the L: the main run, then the two outer corners of the return.
      var a = Model(); a.legs(s["legs"], w: s.w, d: c.run, y: c.leg); m.add(a) { $0.moved(0, 0, z0 + c.run / 2) }
      var b = Model(); b.legs(s["legs"], w: returnW - 0.02, d: s.d - 0.04, y: c.leg); m.add(b) { $0.moved(x - returnW / 2, 0, 0) }
    } else { m.legs(s["legs"], w: s.w, d: s.d - 0.03, y: c.leg + (s["arms"] == "round" ? 0.07 : 0)) } // up into the rounded arms
    return s["side"] == "left" ? mirrored(m) : m
  }
  static func mirrored(_ m: Model) -> Model { var r = Model(); r.add(m) { $0.mirrored }; return r }

  private static func backRest(_ m: inout Model, _ s: Spec, _ c: Couch, x0: Float, x1: Float, z: Float) {
    let loose = s["back"] == "cushions" || s["back"].isEmpty
    m.add(Channel.body, .soft([x0, c.leg, z], [x1, s.h - (loose ? 0.1 : 0), z + c.back], r: 0.065, n: 2, puff: loose ? .zero : [0, 0, 0.015]))
    guard s["back"] == "channel" else { return }
    let a = x0 + c.armW, w = x1 - c.armW - a, n = max(3, Int((w / 0.145).rounded()))
    for k in 0..<n {
      let p = a + w * Float(k) / Float(n), q = a + w * Float(k + 1) / Float(n)
      m.add(Channel.body, .soft([p, c.seatTop - 0.05, z + c.back - 0.06], [q, s.h - 0.015, z + c.back + 0.07], r: 0.055, n: 1, hide: (2, -1)))
    }
  }
  private static func seat(_ m: inout Model, _ c: Couch, x0: Float, x1: Float, depth: Float, n: Int = 2) {
    m.add(Channel.body, .soft([x0 + 0.004, c.seatBottom, -0.02], [x1 - 0.004, c.seatTop, depth], r: 0.05, n: n, puff: [0, 0.026, 0.012], hide: (1, -1)))
  }
  private static func backCushion(_ m: inout Model, _ s: Spec, _ c: Couch, x0: Float, x1: Float, n: Int = 2) {
    let tall = s.h - c.seatTop + 0.035, lean: Float = -0.16
    let b = Solid.soft([x0 + 0.006, 0, -0.085], [x1 - 0.006, tall, 0.085], r: 0.06, n: n, cuts: n > 1 ? 4 : 2, puff: [0.004, 0.012, 0.045], hide: (2, -1)).turned(x: lean)
    let e = b.bounds
    m.add(Channel.body, b.moved(0, s.h - e.hi.y, -0.015 - e.lo.z - 0.03))
  }
  /// A row of seats running along +x from the origin; z = 0 is the front of the back frame.
  private static func cushions(_ m: inout Model, _ s: Spec, _ c: Couch, length: Float, depth: Float, pillow: Bool, bothEnds: Bool = false) {
    let corner = s.type == "sectional_l", usual: Float = s.type == "armchair" ? 2 : corner ? 0.82 : 0.64, n = max(1, Int((length / usual).rounded()))
    // Long sofas share the triangle budget between more cushions.
    let detail = corner || n > 3 ? 1 : 2
    for k in 0..<n {
      let a = length * Float(k) / Float(n), b = length * Float(k + 1) / Float(n)
      seat(&m, c, x0: a, x1: b, depth: depth, n: detail)
      if s["back"] == "cushions" || s["back"].isEmpty { backCushion(&m, s, c, x0: a, x1: b, n: detail) }
    }
    guard pillow, s["pillows"] == "yes" else { return }
    if s.type == "armchair" {
      let h: Float = min(0.26, s.h - c.seatTop - 0.02)
      m.add(Channel.accent, Solid.pillow(w: min(0.44, length * 0.86), h: h, d: 0.12).turned(x: -0.3).moved(length / 2, c.seatTop + h * 0.5 - 0.01, 0.23))
      return
    }
    throwPillow(&m, s, c, x: 0.23, turn: 0.32)
    if bothEnds, length > 1.2 { throwPillow(&m, s, c, x: length - 0.23, turn: -0.32) }
  }
  private static func throwPillow(_ m: inout Model, _ s: Spec, _ c: Couch, x: Float, turn: Float) {
    let a = min(0.43, (s.h - c.seatTop) * 0.98)
    m.add(Channel.accent, Solid.pillow(w: a, h: a, d: 0.15, n: 6).turned(x: -0.3, y: turn).moved(x, c.seatTop + a * 0.47, 0.26))
  }

  static func armchair(_ s: Spec) -> Model {
    switch s["shape"] {
    case "barrel":
      var m = Model(); let leg: Float = s["legs"] == "plinth" ? 0.03 : 0.1, seat = clamp(s.h * 0.5, 0.34, 0.45), t: Float = min(0.13, s.w * 0.15)
      m.add(Channel.body, .horseshoe(w: s.w, d: s.d, thick: t, y0: leg, back: s.h, front: min(s.h * 0.72, 0.62)))
      m.add(Channel.body, .slab(dee(s.w - t * 1.5, s.d - t * 0.8), y0: leg, y1: seat - 0.1, bevel: 0.02).moved(0, 0, t * 0.4 - 0.02))
      m.add(Channel.body, .cushion(dee(s.w - 2 * t - 0.005, s.d - t - 0.005), y0: seat - 0.14, y1: seat, r: 0.045, crown: 0.028).moved(0, 0, t / 2 - 0.003))
      if s["pillows"] == "yes" { let h = min(0.26, s.h - seat); m.add(Channel.accent, Solid.pillow(w: s.w * 0.46, h: h, d: 0.12).turned(x: -0.25).moved(0, seat + h * 0.47, -s.d / 2 + t + 0.13)) }
      if s["legs"] == "plinth" { m.add(Channel.legs, .slab(dee(s.w - 0.1, s.d - 0.1), y0: 0, y1: leg + 0.01, bevel: 0.002)) } else { m.legs(s["legs"], w: s.w, d: s.d, y: leg + 0.01, inset: 0.15) }
      return m
    case "wing":
      var m = sofa(s); let c = Couch(s)
      let z = -s.d / 2, wing: [V2] = [[z + 0.03, c.armTop - 0.05], [z + 0.36, c.armTop - 0.05], [z + 0.31, mix(c.armTop, s.h, 0.45)], [z + 0.3, s.h - 0.07], [z + 0.24, s.h - 0.015], [z + 0.03, s.h - 0.02]]
      for x in [-s.w / 2 + 0.005, s.w / 2 - 0.085] { m.add(Channel.body, Solid.plate(wing, z0: 0, z1: 0.08, bevel: 0.034, crease: 70).turned(y: -.pi / 2).moved(x + 0.08, 0, 0)) }
      return m
    default: return sofa(s)
    }
  }
  /// Seat outline with a rounded back and straight front, for horseshoe chairs.
  private static func dee(_ w: Float, _ d: Float) -> [V2] {
    let r = w / 2, n = 10, z = d / 2
    return [V2(r, z), V2(r, z - max(0.01, d - r))] + (1..<n).map { let a = Float($0) / Float(n) * .pi; return V2(r * cos(a), z - max(0.01, d - r) - r * sin(a)) } + [V2(-r, z - max(0.01, d - r)), V2(-r, z)]
  }
  static func accentChair(_ s: Spec) -> Model {
    var m = Model(); let seat = clamp(s.h * 0.54, 0.34, 0.45), leg = seat - 0.13
    if s["shape"] == "slipper" {
      m.add(Channel.body, .soft([-s.w / 2, leg, -s.d / 2 + 0.06], [s.w / 2, seat, s.d / 2], r: 0.055, n: 3, puff: [0, 0.025, 0.01]))
      let b = Solid.soft([-s.w / 2, 0, -0.06], [s.w / 2, s.h - seat + 0.1, 0.06], r: 0.055, n: 3, puff: [0, 0.015, 0.03]).turned(x: -0.2), e = b.bounds
      m.add(Channel.body, b.moved(0, s.h - e.hi.y, -s.d / 2 - e.lo.z))
    } else {
      let t: Float = 0.06
      m.add(Channel.body, .horseshoe(w: s.w * 0.94, d: s.d * 0.96, thick: t, y0: leg, back: s.h, front: seat + 0.02, flare: 0.06).moved(0, 0, 0.005))
      m.add(Channel.body, .cushion(dee(s.w * 0.94 - 2 * t + 0.02, s.d * 0.96 - t + 0.015), y0: leg + 0.012, y1: seat + 0.015, r: 0.045, crown: 0.02).moved(0, 0, t / 2))
    }
    m.legs(s["legs"], w: s.w, d: s.d, y: leg + 0.02, inset: 0.15, r: 0.019, splay: 0.09)
    return m
  }

  static func recliner(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, seat: Float = clamp(s.h * 0.47, 0.4, 0.5), arm = min(0.21, s.w * 0.21), armTop = min(0.66, s.h * 0.66)
    m.add(Channel.legs, .box([-x + 0.06, 0, -z + 0.12], [x - 0.06, 0.07, z - 0.1]))
    for k in [Float(-1), 1] {
      let a = k < 0 ? -x : x - arm
      m.add(Channel.body, .soft([a + 0.015, 0.05, -z + 0.14], [a + arm - 0.015, armTop - 0.07, z - 0.03], r: 0.05))
      m.add(Channel.body, .soft([a, armTop - 0.13, -z + 0.13], [a + arm, armTop, z], r: 0.06, n: 2, puff: [0.008, 0.015, 0.01]))
    }
    m.add(Channel.body, .soft([-x + arm - 0.01, 0.06, -z + 0.14], [x - arm + 0.01, seat - 0.12, z - 0.05], r: 0.03))
    m.add(Channel.body, .soft([-x + arm + 0.004, seat - 0.17, -z + 0.25], [x - arm - 0.004, seat, z - 0.015], r: 0.07, n: 2, puff: [0, 0.035, 0.015]))
    m.add(Channel.body, .soft([-x + arm + 0.008, 0.1, z - 0.11], [x - arm - 0.008, seat - 0.165, z - 0.02], r: 0.04, puff: [0, 0, 0.02])) // folded footrest
    // Three plump rolls up a reclined back.
    let tall = s.h - seat + 0.06; var back = Model()
    back.add(Channel.body, .soft([-x + arm * 0.75, -0.2, -0.1], [x - arm * 0.75, tall - 0.02, 0.0], r: 0.045))
    for k in 0..<3 {
      let a = tall * Float(k) / 3, b = tall * Float(k + 1) / 3
      back.add(Channel.body, .soft([-x + arm * 0.8, a - 0.012, -0.05], [x - arm * 0.8, b, 0.13], r: 0.075, n: 2, puff: [0, 0.01, 0.03]))
    }
    var t = Model(); t.add(back) { $0.turned(x: -0.2) }
    let e = t.bounds
    m.add(t) { $0.moved(0, s.h - e.hi.y, -z - e.lo.z) }
    return m
  }

  static func chaiseLounge(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, seat = clamp(s.h * 0.54, 0.36, 0.46), leg: Float = s["legs"] == "plinth" ? 0.03 : 0.14
    m.add(Channel.body, .soft([-x, leg, -z + 0.05], [x, seat - 0.1, z - 0.01], r: 0.04))
    m.add(Channel.body, .soft([-x + 0.006, seat - 0.13, -z + 0.2], [x - 0.006, seat, z], r: 0.055, n: 3, cuts: 4, puff: [0, 0.03, 0.01]))
    let b = Solid.soft([-x, 0, -0.08], [x, (s.h - seat) * 1.12 + 0.16, 0.08], r: 0.07, n: 3, puff: [0, 0.012, 0.035]).turned(x: -0.42), e = b.bounds
    m.add(Channel.body, b.moved(0, s.h - e.hi.y, -z - e.lo.z))
    if s["pillows"] == "yes" { m.add(Channel.accent, bolster(s.w * 0.72, 0.085).turned(x: -0.3).moved(0, seat + 0.085, -z + 0.43)) }
    m.legs(s["legs"], w: s.w, d: s.d, y: leg, inset: 0.07)
    return m
  }
  /// Round cushion lying along x.
  static func bolster(_ length: Float, _ r: Float) -> Solid {
    let l = length / 2
    return Solid.lathe([[0, -l], [r * 0.25, -l + 0.004], [r * 0.8, -l + 0.018], [r, -l + 0.05], [r, l - 0.05], [r * 0.8, l - 0.018], [r * 0.25, l - 0.004], [0, l]], 16, crease: 60).turned(z: .pi / 2)
  }

  static func ottoman(_ s: Spec) -> Model {
    var m = Model(); let leg: Float = s["legs"] == "plinth" ? 0.02 : min(0.12, s.h * 0.3), x = s.w / 2, z = s.d / 2
    m.add(Channel.body, .soft([-x + 0.006, leg, -z + 0.006], [x - 0.006, s.h - 0.1, z - 0.006], r: 0.03))
    m.add(Channel.body, .soft([-x, s.h - 0.15, -z], [x, s.h, z], r: 0.05, n: 3, puff: [0.004, 0.03, 0.004]))
    m.legs(s["legs"], w: s.w, d: s.d, y: leg, inset: 0.07)
    return m
  }
  static func pouf(_ s: Spec) -> Model {
    var m = Model(); let n = 9, ribs = s["shape"] == "knit"
    let profile = (0...n).map { k -> V2 in
      let a = (Float(k) / Float(n) - 0.5) * .pi
      return [0.5 * pow(max(0, cos(a)), 0.42), 0.5 + 0.5 * (sin(a) < 0 ? -1 : 1) * pow(abs(sin(a)), 0.85)]
    }
    let body = Solid.lathe(profile, ribs ? 64 : 28, crease: 180).scaled(s.size)
    m.add(Channel.body, !ribs ? body : body.bent(crease: 180) { p in
      let a = atan2(p.z / s.d, p.x / s.w), edge = min(1, simd_length(V2(p.x / s.w, p.z / s.d)) * 3)
      let k = 1 - 0.035 * edge * (1 - abs(cos(a * 8)))
      return [p.x * k, p.y, p.z * k]
    })
    if ribs { m.add(Channel.body, .cylinder(0.035, y0: s.h - 0.012, y1: s.h + 0.004, 14, bevel: 0.006)) }
    return m
  }

  static func bench(_ s: Spec) -> Model {
    var m = Model(); let entry = s.type == "bench_entry", pad: Float = entry ? 0.05 : 0, top = s.h - pad, ch = entry ? Channel.body : Channel.legs
    m.add(Channel.body, .slab(Solid.roundRect(s.w, s.d, r: 0.03), y0: top - 0.036, y1: top, bevel: 0.006))
    if entry {
      m.add(Channel.seat, .soft([-s.w / 2 + 0.012, top - 0.004, -s.d / 2 + 0.012], [s.w / 2 - 0.012, s.h, s.d / 2 - 0.012], r: 0.022, cuts: 3, puff: [0, 0.012, 0]))
      m.add(Channel.body, .slab(Solid.roundRect(s.w - 0.16, s.d - 0.1, r: 0.02), y0: 0.14, y1: 0.16)) // shoe shelf
    }
    tableLegs(&m, s["legs"], w: s.w, d: s.d, y: top - 0.034, channel: ch, thick: 0.02)
    if !entry, s["legs"] != "panel" { m.add(Channel.legs, .box([-s.w / 2 + 0.09, top - 0.085, -0.014], [s.w / 2 - 0.09, top - 0.034, 0.014])) }
    return m
  }

  // MARK: Wooden chairs

  static func diningChair(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2 - 0.022, z = s.d / 2, seat = clamp(s.h * 0.5, 0.42, 0.47), style = s["back"], padded = style == "padded", rear = -z + 0.075
    let pad: Float = padded ? 0.075 : 0.035, board = seat - pad
    m.add(Channel.body, .slab(Solid.roundRect(s.w, s.d - 0.06, r: 0.05), y0: board - 0.028, y1: board, bevel: 0.006).moved(0, 0, 0.03))
    m.add(Channel.seat, .soft([-s.w / 2 + 0.012, board - 0.004, rear - 0.005], [s.w / 2 - 0.012, seat, z - 0.008], r: padded ? 0.035 : 0.018, n: 2, puff: [0, 0.014, 0.004]))
    for k in [Float(-1), 1] {
      m.add(Channel.body, .leg([k * (x - 0.025), board - 0.02, z - 0.06], [k * x, 0, z - 0.025], 0.019, 0.0125))
      // Back leg and post in one sweep.
      let post: [V3] = [[k * x, 0, -z + 0.015], [k * (x - 0.012), board * 0.6, rear - 0.005], [k * (x - 0.012), seat, rear], [k * (x - 0.008), mix(seat, s.h, 0.55), -z + 0.04], [k * (x - 0.005), s.h - 0.02, -z + 0.016]]
      m.add(Channel.body, .tube(padded ? Array(post.prefix(3)) : post, 8) { t in V2(repeating: 0.0125 + 0.006 * sin(min(1, t * 1.15) * .pi)) })
      m.add(Channel.body, .tube([[k * (x - 0.02), board * 0.5, z - 0.05], [k * (x - 0.012), board * 0.5, rear]], 0.008, 6))
    }
    let wide = 2 * x - 0.01, lean: (Float) -> Float = { y in mix(rear, -z + 0.016, clamp((y - seat) / (s.h - seat), 0, 1)) - 0.012 }
    func slat(_ y0: Float, _ y1: Float, _ t: Float = 0.016) {
      let p = Solid.curvedPanel(w: wide, y0: y0, y1: y1, thick: t, bow: 0.03, r: t * 0.45, cuts: 6).bent { [$0.x, $0.y, $0.z - 0.026 + lean($0.y) + 0.012] }
      m.add(Channel.body, p.bent { [$0.x, $0.y, max($0.z, -z)] })
    }
    switch style {
    case "padded":
      let b = Solid.curvedPanel(w: s.w - 0.01, y0: 0, y1: s.h - seat + 0.03, thick: 0.06, bow: 0.035, r: 0.028, puff: 0.012).turned(x: -0.13), e = b.bounds
      m.add(Channel.seat, b.moved(0, s.h - e.hi.y, -z - e.lo.z))
    case "spindle":
      slat(s.h - 0.075, s.h)
      for k in 0..<5 {
        let f = (Float(k) / 4 - 0.5) * (wide - 0.11), u = f / (wide / 2)
        m.add(Channel.body, .tube([[f * 0.92, seat - 0.02, rear], [f, s.h - 0.05, lean(s.h) + 0.012 - 0.012 + 0.03 * u * u]], 0.0075, 6))
      }
    case "ladder": for k in 0..<3 { let y = mix(seat + 0.13, s.h - 0.055, Float(k) / 2); slat(y, y + 0.055) }
    default: slat(mix(seat, s.h, 0.42), s.h, 0.018)
    }
    return m
  }

  static func rockingChair(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2 - 0.033, z = s.d / 2, seat: Float = min(0.43, s.h * 0.43), zf = z * 0.52, zb = -z * 0.42
    let curve: (Float) -> Float = { t in 0.018 + 0.1 * t * t }
    for k in [Float(-1), 1] {
      m.add(Channel.body, .tube((0...10).map { let t = Float($0) / 5 - 1; return V3(k * x, curve(t), t * (z - 0.004)) }, 8, up: [0, 1, 0]) { _ in [0.018, 0.014] })
      m.add(Channel.body, .leg([k * (x - 0.01), seat + 0.2, zf - 0.02], [k * x, curve(zf / z), zf], 0.016, 0.016))
      let top = V3(k * (x - 0.02), s.h - 0.03, -z + 0.03)
      m.add(Channel.body, .tube([[k * x, curve(zb / z), zb], [k * (x - 0.01), seat, zb + 0.01], [k * (x - 0.014), mix(seat, s.h, 0.5), mix(zb, -z, 0.36)], top], 0.017, 8))
      m.add(Channel.body, .box([k * x - 0.032, seat + 0.2, zb - 0.08], [k * x + 0.032, seat + 0.222, zf + 0.05], 0.008)) // armrest
      m.add(Channel.body, .tube([[k * (x - 0.005), 0.2, zf], [k * (x - 0.005), 0.2, zb]], 0.009, 6))
    }
    m.add(Channel.body, .tube([[-x, 0.2, zf], [x, 0.2, zf]], 0.009, 6))
    let sw = 2 * x + 0.02
    m.add(Channel.body, .slab(Solid.roundRect(sw, zf - zb + 0.09, r: 0.05), y0: seat - 0.05, y1: seat - 0.02, bevel: 0.008).moved(0, 0, (zf + zb) / 2))
    m.add(Channel.seat, .soft([-sw / 2 + 0.03, seat - 0.022, zb + 0.005], [sw / 2 - 0.03, seat + 0.028, zf + 0.03], r: 0.024, puff: [0, 0.016, 0]))
    let rail = Solid.curvedPanel(w: 2 * x + 0.03, y0: s.h - 0.13, y1: s.h, thick: 0.02, bow: 0.02, r: 0.009)
    m.add(Channel.body, rail.moved(0, 0, -z))
    for k in 0..<6 {
      let f = (Float(k) / 5 - 0.5) * (2 * x - 0.14)
      m.add(Channel.body, .tube([[f, seat - 0.03, zb + 0.01], [f, mix(seat, s.h, 0.45), mix(zb, -z, 0.34)], [f, s.h - 0.1, -z + 0.022]], 0.0085, 6))
    }
    return m
  }

  static func barStool(_ s: Spec) -> Model {
    var m = Model(); let back = s["back"] == "low", seat = stoolSeat(s), r = min(s.w, s.d) / 2, cx = s.w / min(s.w, s.d), cz = s.d / min(s.w, s.d)
    let pr = r * 0.86
    m.add(Channel.body, .cylinder(pr * 0.9, pr, y0: seat - 0.075, y1: seat - 0.05, 24))
    m.lathe(Channel.seat, [[0, seat - 0.052], [pr * 0.97, seat - 0.052], [pr, seat - 0.04], [pr, seat - 0.022], [pr * 0.93, seat - 0.006], [pr * 0.6, seat], [0, seat]], 24)
    let foot = (r - 0.0125) * 1.414, hip = pr * 0.78, ringY = seat * 0.32
    for a in 0..<4 {
      let t = (Float(a) + 0.5) * .pi / 2
      m.add(Channel.body, .leg([hip * cos(t), seat - 0.07, hip * sin(t)], [foot * cos(t), 0, foot * sin(t)], 0.0165, 0.0125))
    }
    let rail = mix(foot, hip, ringY / (seat - 0.07)) // foot rails join neighbouring legs
    for a in 0..<4 { let t = (Float(a) + 0.5) * .pi / 2, u = t + .pi / 2; m.add(Channel.hardware, .tube([[rail * cos(t), ringY, rail * sin(t)], [rail * cos(u), ringY, rail * sin(u)]], 0.0085, 8)) }
    if back {
      let n = 12, y0 = s.h - 0.12, path = (0...n).map { k -> V3 in let a = mix(-0.42, 0.42, Float(k) / Float(n)) * .pi - .pi / 2; return [(r - 0.013) * cos(a), (y0 + s.h) / 2, (r - 0.013) * sin(a)] }
      m.add(Channel.body, .tube(path, 8, up: [0, 1, 0], crease: 60) { _ in [0.064, 0.0135] })
      for k in [-0.3, 0, 0.3] { let a = Float(k) * .pi - .pi / 2; m.add(Channel.body, .tube([[pr * 0.82 * cos(a), seat - 0.06, pr * 0.82 * sin(a)], [(r - 0.013) * cos(a), y0 + 0.03, (r - 0.013) * sin(a)]], 0.008, 6)) }
    }
    var out = Model(); out.add(m) { $0.scaled([cx, 1, cz]) }
    return out
  }
  static func stoolSeat(_ s: Spec) -> Float { s["back"] == "low" ? clamp(s.h * 0.7, s.h - 0.34, s.h - 0.2) : s.h }

  static func officeChair(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2, seat = clamp(s.h * 0.43, 0.42, 0.53), hubY: Float = 0.105
    for k in 0..<5 {
      let a = Float(k) / 5 * 2 * .pi - .pi / 2, u = V3(cos(a), 0, -sin(a)), tip = u * (r - 0.03)
      m.add(Channel.legs, .tube([u * 0.02 + [0, hubY, 0], tip * 0.6 + [0, hubY - 0.012, 0], tip + [0, 0.07, 0]], 6, up: [0, 1, 0]) { t in [mix(0.022, 0.012, t), mix(0.026, 0.015, t)] })
      m.add(Channel.legs, Solid.cylinder(0.028, y0: -0.02, y1: 0.02, 12, bevel: 0.006).turned(z: .pi / 2).turned(y: a + 0.6).moved(tip.x, 0.028, tip.z))
    }
    m.add(Channel.legs, .cylinder(0.034, y0: hubY - 0.02, y1: hubY + 0.05, 14)); m.add(Channel.legs, .cylinder(0.019, y0: hubY, y1: seat - 0.1, 12))
    m.add(Channel.legs, .box([-0.11, seat - 0.115, -0.13], [0.11, seat - 0.08, 0.11], 0.01))
    let w = min(0.52, s.w * 0.79), d = min(0.5, s.d * 0.76)
    m.add(Channel.body, Solid.soft([-w / 2, seat - 0.09, -d / 2], [w / 2, seat, d / 2], r: 0.042, n: 3, cuts: 4, puff: [0, 0.014, 0]).bent { p in
      [p.x, p.y - 0.035 * pow(max(0, p.z / (d / 2)), 3) + 0.012 * pow(p.x / (w / 2), 2), p.z] // waterfall front, dished middle
    }.moved(0, 0, 0.03))
    // Back with a lumbar curve, narrower at the top.
    let y0 = seat + 0.09, tall = max(0.12, s.h - y0), zb = -s.d / 2 + 0.1
    let back = Solid.soft([-w * 0.47, 0, 0], [w * 0.47, tall, 0.055], r: 0.026, n: 2, cuts: 6, puff: [0, 0, 0.01]).bent { p in
      let v = p.y / tall, u = p.x / (w * 0.47)
      return [p.x * (1 - 0.16 * v * v), p.y, p.z + 0.06 * u * u + 0.035 * sin(v * .pi * 1.1) - 0.1 * v * v]
    }
    m.add(Channel.body, back.moved(0, y0, zb + 0.02))
    m.add(Channel.legs, .tube([[0, seat - 0.1, -0.08], [0, seat - 0.085, zb + 0.005], [0, seat + 0.06, zb - 0.012], [0, y0 + tall * 0.4, zb + 0.03]], 8) { _ in [0.014, 0.03] })
    if s["arms"] == "yes" {
      for k in [Float(-1), 1] {
        let x = min(s.w / 2 - 0.045, w / 2 + 0.035), y = seat + 0.19
        m.add(Channel.legs, .tube([[k * 0.1, seat - 0.095, -0.02], [k * (x - 0.015), seat - 0.085, -0.02], [k * x, seat - 0.05, -0.02], [k * x, y, -0.02]], 8) { _ in [0.02, 0.011] })
        m.add(Channel.legs, .soft([k * x - 0.042, y - 0.005, -0.14], [k * x + 0.042, y + 0.025, 0.12], r: 0.0145))
      }
    }
    return m
  }
}
