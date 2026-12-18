import Foundation
import simd

extension FurnitureBuilder {
  /// Hollow shade standing on y = 0, lined with a softly glowing inner face and holding a bulb.
  private static func shade(_ m: inout Model, _ style: String, r: Float, h: Float, at p: V3, channel: String = Channel.shade, _ place: (Solid) -> Solid = { $0 }) {
    let t: Float = 0.003, segs = 32
    if style == "globe" {
      let k = min(r, h / 2)
      m.add(Channel.glow, place(Solid.ball([r, k, r], 24).moved(0, k, 0)).moved(p)); return
    }
    let top = style == "cone" ? r * 0.5 : r * 0.82
    m.add(channel, place(.lathe([[r - t, 0], [r, 0], [top, h], [top - t, h], [r - t, 0]], segs)).moved(p))
    m.add(Channel.glow, place(.lathe([[top - t - 0.0015, h * 0.985], [r - t - 0.0015, h * 0.015]], segs)).moved(p))
    m.add(Channel.glow, place(Solid.ball([0.03, 0.038, 0.03], 12).moved(0, h * 0.45, 0)).moved(p))
  }

  static func floorLamp(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2, style = s["shade"], h = style == "globe" ? min(2 * r, s.h * 0.3) : min(s.h * 0.19, r * 1.5), y = s.h - h
    if s["base"] == "tripod" {
      let hub = y - 0.03
      for k in 0..<3 { let a = (Float(k) / 3 + 0.25) * 2 * .pi; m.add(Channel.body, .leg([0.018 * cos(a), hub, 0.018 * sin(a)], [(r - 0.012) * cos(a), 0, (r - 0.012) * sin(a)], 0.013, 0.01)) }
      m.add(Channel.body, .cylinder(0.034, y0: hub - 0.03, y1: hub + 0.012, 16)); m.add(Channel.body, .cylinder(0.008, y0: hub, y1: y + h * 0.4, 8))
    } else {
      m.lathe(Channel.body, [[0, 0], [r * 0.7, 0], [r * 0.72, 0.006], [r * 0.7, 0.018], [r * 0.6, 0.024], [0.016, 0.03], [0.011, 0.045], [0.011, y + h * 0.35], [0, y + h * 0.35]], 28)
    }
    shade(&m, style, r: r, h: h, at: [0, y, 0])
    if style != "globe" { m.add(Channel.body, .torus(r * (style == "cone" ? 0.5 : 0.82) - 0.004, 0.003, y: s.h - 0.003, 28, 4)) }
    return m
  }

  static func arcLamp(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.d / 2, s.w * 0.2), x0 = -s.w / 2 + r * 0.82, x1 = s.w / 2 - r, shadeH = r * 0.92, hang = s.h * 0.2
    m.lathe(Channel.body, at: [x0, 0, 0], [[0, 0], [r * 0.8, 0], [r * 0.82, 0.008], [r * 0.82, 0.045], [r * 0.78, 0.055], [0, 0.055]], 28)
    let n = 18, rise = s.h * 0.62
    var path = [V3(x0, 0.05, 0), V3(x0, rise * 0.6, 0)]
    for k in 0...n { let a = Float(k) / Float(n) * .pi; path.append([(x0 + x1) / 2 - cos(a) * (x1 - x0) / 2, rise + (s.h - rise - 0.012) * sin(a) - (k > n / 2 ? (Float(k) / Float(n) - 0.5) * 2 * max(0, rise - (s.h - hang)) : 0), 0]) }
    path.removeLast()
    let end = V3(x1, min(rise, s.h - hang), 0); path.append(end)
    m.add(Channel.body, .tube(path, 0.012, 8)); m.add(Channel.body, .cylinder(0.022, y0: end.y - 0.05, y1: end.y + 0.012, 14).moved(x1, 0, 0))
    dome(&m, r: r, h: shadeH, at: [x1, end.y - shadeH - 0.02, 0], channel: Channel.shade)
    return m
  }
  /// Open-bottomed dome shade with a glowing inside.
  private static func dome(_ m: inout Model, r: Float, h: Float, at p: V3, channel: String) {
    let n = 7, line = (0...n).map { k -> V2 in let a = Float(k) / Float(n) * .pi / 2; return [cos(a), sin(a)] }
    let outer = line.map { $0 * V2(r, h) }, inner = line.map { $0 * V2(r - 0.004, h - 0.004) }
    m.add(channel, Solid.lathe([inner[0]] + outer, 32, crease: 50).moved(p))
    m.add(Channel.glow, Solid.lathe(inner.reversed().map { [$0.x - 0.001, $0.y] }, 32, crease: 60).moved(p)); m.add(Channel.glow, Solid.ball([0.034, 0.034, 0.034], 12).moved(p + [0, h * 0.3, 0]))
  }

  static func tableLamp(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2, style = s["shade"], h = style == "globe" ? min(2 * r, s.h * 0.55) : s.h * 0.43, y = s.h - h, b = r * 0.56
    switch s["base"] {
    case "column":
      m.lathe(Channel.body, [[0, 0], [b, 0], [b, 0.014], [b * 0.9, 0.02], [b * 0.5, 0.022], [b * 0.5, y * 0.86], [b * 0.4, y * 0.9], [0.008, y * 0.91], [0.008, y + h * 0.35], [0, y + h * 0.35]], 24)
    case "tripod":
      for k in 0..<3 { let a = (Float(k) / 3 + 0.25) * 2 * .pi; m.add(Channel.body, .leg([0.012 * cos(a), y * 0.93, 0.012 * sin(a)], [b * 1.3 * cos(a), 0, b * 1.3 * sin(a)], 0.011, 0.008, 8)) }
      m.add(Channel.body, .cylinder(0.022, y0: y * 0.86, y1: y * 0.97, 14)); m.add(Channel.body, .cylinder(0.006, y0: y * 0.9, y1: y + h * 0.35, 8))
    default:
      m.lathe(Channel.body, [[0, 0], [b * 0.62, 0], [b * 0.66, 0.01]] + Solid.curvy([[b * 0.7, 0.014], [b * 0.92, y * 0.2], [b, y * 0.36], [b * 0.9, y * 0.54], [b * 0.55, y * 0.72], [b * 0.27, y * 0.82], [b * 0.24, y * 0.92]]) + [[0.009, y * 0.93], [0.007, y + h * 0.35], [0, y + h * 0.35]], 28)
    }
    shade(&m, style, r: r, h: h, at: [0, y, 0])
    return m
  }

  static func deskLamp(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.d / 2, 0.11), x0 = -s.w / 2 + r, head = min(0.065, s.d * 0.4), elbow = V3(x0 - r * 0.3 + 0.005, s.h * 0.62, 0), tip = V3(s.w / 2 - head * 1.62 - 0.01, s.h - 0.012 - head * 0.16, 0)
    m.lathe(Channel.body, at: [x0, 0, 0], [[0, 0], [r - 0.002, 0], [r, 0.006], [r - 0.003, 0.018], [0.014, 0.022], [0.01, 0.04], [0, 0.04]], 24)
    m.add(Channel.body, .tube([[x0, 0.03, 0], elbow], 0.006, 8)); m.add(Channel.body, .tube([elbow, tip], 0.006, 8))
    for j in [V3(x0, 0.04, 0), elbow, tip] { m.add(Channel.body, Solid.cylinder(0.011, y0: -0.012, y1: 0.012, 12).turned(x: .pi / 2).moved(j)) }
    let place = { (q: Solid) -> Solid in q.turned(z: 0.5).moved(tip + [0.012, 0.0, 0]) }
    m.add(Channel.body, place(.lathe([[head - 0.003, -head * 1.5]] + Solid.curvy([[head, -head * 1.5], [head * 0.92, -head * 0.9], [head * 0.42, -head * 0.15], [head * 0.34, 0.006]]) + [[0, 0.01]], 28)))
    m.add(Channel.glow, place(.lathe([[0, -head * 0.35], [head * 0.4, -head * 0.35], [head - 0.004, -head * 1.48]], 24)))
    m.add(Channel.glow, place(Solid.ball([0.022, 0.026, 0.022], 10).moved(0, -head * 0.8, 0)))
    return m
  }

  /// The cord fills whatever height is left above the shade, so the item always reaches the ceiling.
  static func pendantShadeHeight(_ s: Spec) -> Float { min(s.h * 0.75, s.w * (s["shade"] == "globe" ? 0.95 : s["shade"] == "drum" ? 0.62 : 0.68)) }
  static func pendant(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2, h = pendantShadeHeight(s), style = s["shade"]
    switch style {
    case "globe":
      shade(&m, "globe", r: r, h: h, at: .zero)
      m.lathe(Channel.body, [[r * 0.46, h * 0.925], [r * 0.5, h * 0.93], [r * 0.44, h * 0.985], [r * 0.2, h * 1.03], [0, h * 1.03]], 28) // holder on the glass
    case "cone", "drum":
      shade(&m, style, r: r, h: h, at: .zero, channel: Channel.body)
      if style == "drum" { for k in 0..<3 { let a = Float(k) / 3 * 2 * .pi; m.add(Channel.hardware, .tube([[0, h, 0], [r * 0.81 * cos(a), h - 0.006, r * 0.81 * sin(a)]], 0.003, 5)) } }
    default: dome(&m, r: r, h: h, at: .zero, channel: Channel.body)
    }
    let cap = min(0.06, r * 0.4)
    m.lathe(Channel.hardware, [[0, h * 0.97 - 0.006], [cap * 0.75, h * 0.97 - 0.006], [cap * 0.7, h + 0.02], [cap * 0.3, h + 0.045], [0.0035, h + 0.05], [0.0035, s.h - 0.03], [cap, s.h - 0.022], [cap, s.h], [0, s.h]], 18)
    return m
  }

  static func chandelier(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2, arms = 8, level = min(0.56, s.h * 0.62) * 0.4, ball: Float = r * 0.17
    m.lathe(Channel.body, [[0, level * 0.1], [0.02, level * 0.12], [0.042, level * 0.45], [0.05, level * 0.75], [0.03, level], [0.016, level * 1.2], [0.022, level * 1.6], [0.01, level * 1.75], [0.008, s.h - 0.035], [0.06, s.h - 0.026], [0.062, s.h], [0, s.h]], 18)
    for k in 0..<arms {
      let a = Float(k) / Float(arms) * 2 * .pi, u = V3(cos(a), 0, sin(a)), out = r - ball
      let path = (0...8).map { j -> V3 in let t = Float(j) / 8; return u * mix(0.03, out, t) + [0, level * 0.6 - level * 0.6 * sin(t * .pi * 0.9) + level * 0.75 * t * t, 0] }
      m.add(Channel.body, .tube(path, 0.0075, 6)); let tip = path.last!
      m.lathe(Channel.body, at: tip, [[0, -0.01], [0.012, -0.01], [0.03, 0.012], [0.026, 0.018], [0, 0.018]], 12)
      m.add(Channel.glow, Solid.ball([ball, ball, ball], 14).moved(tip + [0, ball + 0.012, 0]))
    }
    m.add(Channel.body, Solid.ball([0.018, 0.018, 0.018], 10).moved(0, 0.018, 0))
    return m
  }
  static func ceilingLight(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2, plate = min(0.03, s.h * 0.35)
    m.lathe(Channel.body, [[0, s.h - plate], [r - 0.004, s.h - plate], [r, s.h - plate + 0.004], [r, s.h - 0.003], [r - 0.003, s.h], [0, s.h]], 36)
    m.add(Channel.glow, .lathe((0...6).map { let a = Float($0) / 6 * .pi / 2; return [(r - 0.014) * sin(a), (s.h - plate) * (1 - cos(a))] }, 36, crease: 60))
    return m
  }
  static func sconce(_ s: Spec) -> Model {
    var m = Model(); let z0 = -s.d / 2, r = s.w / 2, style = s["shade"], h = style == "globe" ? min(2 * r, s.h * 0.7) : min(s.h * 0.58, r * 2.4), y = s.h - h
    // Shallow lights get an oval shade rather than one that pokes into the wall.
    let deep = min(1, (s.d - 0.02) / (2 * r)), cz = s.d / 2 - r * deep, plate = min(0.2, s.h * 0.66), low = plate * 0.45
    m.add(Channel.body, .plate(Solid.roundRect(min(0.085, s.w * 0.7), plate, r: 0.04, 5), z0: 0, z1: 0.014, bevel: 0.005).moved(0, plate / 2, z0))
    m.add(Channel.body, .tube([[0, low, z0 + 0.01], [0, low - 0.01, mix(z0, cz, 0.6)], [0, low + 0.01, cz], [0, y + h * 0.3, cz]], 0.0075, 8))
    m.lathe(Channel.body, at: [0, low, cz], [[0, -0.02], [0.015, -0.015], [0.018, 0.005], [0.01, 0.03], [0, 0.03]], 14)
    shade(&m, style, r: r, h: h, at: [0, y, cz]) { $0.scaled([1, 1, deep]) }
    return m
  }
}
