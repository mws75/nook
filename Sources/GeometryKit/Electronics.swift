import Foundation
import simd

extension FurnitureBuilder {
  static func television(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, stand = s["mount"] == "stand", lift: Float = stand ? 0.06 : 0, thick = stand ? Float(0.045) : s.d, z1 = stand ? thick / 2 : s.d / 2, z0 = z1 - thick
    m.add(Channel.body, .box([-x, lift, z1 - min(0.022, thick * 0.6)], [x, s.h, z1 - 0.001], 0.003)); m.add(Channel.body, .box([-x * 0.72, lift + s.h * 0.1, z0], [x * 0.72, s.h * 0.72, z1 - min(0.02, thick * 0.5)], 0.008))
    m.add(Channel.screen, .box([-x + 0.007, lift + 0.016, z1 - 0.006], [x - 0.007, s.h - 0.007, z1], 0.001))
    if stand {
      for q in [Float(-1), 1] { m.add(Channel.body, .tube([[q * x * 0.66, 0.006, s.d / 2 - 0.008], [q * x * 0.64, lift + 0.02, z1 - 0.018], [q * x * 0.66, 0.006, -s.d / 2 + 0.008]], 6, up: [1, 0, 0]) { _ in [0.011, 0.006] }) }
    }
    return m
  }
  static func monitor(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, low = s.h * 0.27, z1 = s.d * 0.12
    m.add(Channel.body, .box([-x, low, z1 - 0.018], [x, s.h, z1], 0.004)); m.add(Channel.body, .box([-x * 0.6, low + s.h * 0.1, z1 - 0.042], [x * 0.6, s.h * 0.86, z1 - 0.014], 0.01)); m.add(Channel.screen, .box([-x + 0.007, low + 0.016, z1 - 0.005], [x - 0.007, s.h - 0.007, z1 + 0.0015], 0.0005))
    m.add(Channel.body, .box([-0.028, 0.008, z1 - 0.06], [0.028, s.h * 0.62, z1 - 0.038], 0.006)); m.add(Channel.body, .slab(Solid.roundRect(min(0.26, s.w * 0.46), s.d, r: 0.03), y0: 0, y1: 0.011, bevel: 0.004))
    return m
  }
  static func laptop(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, t: Float = min(0.014, s.h * 0.5), lidT = min(0.006, s.h * 0.3), open = s.h > 0.05
    let lean: Float = 0.3, lidL = open ? (s.h - t) / cos(lean) : 0, back = open ? lidL * sin(lean) : 0, hinge = -s.d / 2 + min(back, s.d * 0.4), deck = s.d / 2 - hinge
    m.add(Channel.body, .slab(Solid.roundRect(s.w, deck, r: 0.012), y0: 0, y1: t, bevel: 0.003).moved(0, 0, (s.d / 2 + hinge) / 2))
    guard open else { m.add(Channel.body, .slab(Solid.roundRect(s.w, s.d, r: 0.012), y0: t, y1: s.h, bevel: 0.002)); return m }
    let keyD = deck * 0.46, rows = 5, columns = 13
    for j in 0..<rows { for i in 0..<columns {
      let kx = mix(-x + 0.018, x - 0.018, (Float(i) + 0.5) / Float(columns)), kz = hinge + deck * 0.1 + keyD * (Float(j) + 0.5) / Float(rows), a = (s.w - 0.036) / Float(columns) * 0.42, b = keyD / Float(rows) * 0.4
      m.add(Channel.hardware, .box([kx - a, t - 0.001, kz - b], [kx + a, t + 0.0012, kz + b], 0))
    } }
    m.add(Channel.hardware, .box([-x * 0.32, t - 0.001, hinge + deck * 0.63], [x * 0.32, t + 0.0005, s.d / 2 - deck * 0.06], 0))
    var lid = Model(); lid.add(Channel.body, .plate(Solid.roundRect(s.w, lidL, r: 0.012).map { [$0.x, $0.y + lidL / 2] }, z0: -lidT, z1: 0, bevel: 0.002)); lid.add(Channel.screen, .box([-x + 0.007, 0.012, -0.001], [x - 0.007, lidL - 0.007, 0.0008], 0))
    m.add(lid) { $0.turned(x: -lean).moved(0, t - 0.001, hinge + lidT) }
    return m
  }
  static func speaker(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, zf = s.d / 2 - 0.012
    m.add(Channel.hardware, .box([-x, 0, -s.d / 2], [x, 0.022, s.d / 2], 0.005)); m.add(Channel.body, .box([-x + 0.012, 0.02, -s.d / 2 + 0.012], [x - 0.012, s.h, zf], 0.008))
    let r = (x - 0.012) * 0.78
    func driver(_ y: Float, _ r: Float) {
      let disc = { (q: [V2]) -> Solid in Solid.lathe(q, 26, crease: 45).turned(x: .pi / 2).moved(0, y, zf) }
      m.add(Channel.hardware, disc([[r, -0.002], [r, 0.005], [r * 0.9, 0.0075], [r * 0.8, 0.004], [r * 0.34, 0.001], [r * 0.3, 0.005], [0, 0.0085]]))
    }
    let top = s.h - 0.05; driver(top - r * 0.4, r * 0.4); driver(top - r * 1.95, r); driver(top - r * 4.1, r)
    if s.h - r * 7 > 0.1 { driver(top - r * 6.25, r) }
    return m
  }
  static func soundbar(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2
    for q in [Float(-1), 1] { m.add(Channel.hardware, .box([q * x * 0.7 - 0.03, 0, -s.d * 0.35], [q * x * 0.7 + 0.03, 0.006, s.d * 0.35], 0.001)) }
    m.add(Channel.body, .soft([-x + 0.006, 0.004, -s.d / 2], [x - 0.006, s.h, s.d / 2], r: min(0.018, s.h * 0.4), n: 3))
    for q in [Float(-1), 1] { m.add(Channel.hardware, .soft([q * x, 0.004, -s.d / 2], [q * (x - 0.012), s.h, s.d / 2], r: 0.0055)) }
    m.add(Channel.hardware, .box([-0.05, s.h - 0.002, -0.012], [0.05, s.h + 0.0005, 0.012], 0))
    return m
  }
}
