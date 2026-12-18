import DesignCore
import Foundation
import simd

extension FurnitureBuilder {
  static let frontThick: Float = 0.018
  /// Space in front of the carcass for doors and handles.
  static func proud(_ s: Spec) -> Float { frontThick + (s["handles"] == "none" || s["handles"].isEmpty ? 0 : Model.handleDepth) }

  /// Drawers and doors are laid out as columns of stacked fronts.
  static func storageBase(_ s: Spec) -> Float {
    switch s["legs"] {
    case "plinth": 0.06
    case "": 0.06
    default: ["nightstand": 0.15, "tv_stand": 0.14, "sideboard": 0.16, "dresser": 0.13].first { $0.key == s.type }.map { min(Float($0.value), s.h * 0.28) } ?? 0.12
    }
  }
  /// Box with a slightly overhanging top, on its base. Returns the opening that fronts must fill.
  private static func carcass(_ m: inout Model, _ s: Spec, legChannel: String = Channel.legs) -> (x: Float, y0: Float, y1: Float, z: Float) {
    let x = s.w / 2, z0 = -s.d / 2, zf = s.d / 2 - proud(s), y0 = storageBase(s), t: Float = 0.022
    m.add(Channel.body, .box([-x + 0.004, y0, z0 + 0.002], [x - 0.004, s.h - t, zf]))
    m.add(Channel.body, .box([-x, s.h - t, z0], [x, s.h, zf + frontThick + 0.004], 0.005))
    let style = s["legs"].isEmpty ? "plinth" : s["legs"]
    var l = Model(); l.legs(style, w: s.w, d: s.d - proud(s), y: y0, channel: style == "plinth" ? Channel.body : legChannel, inset: 0.055, r: 0.021, splay: 0.02)
    m.add(l) { $0.moved(0, 0, -proud(s) / 2) }
    return (x - 0.007, y0 + 0.003, s.h - t - 0.004, zf)
  }
  private static let gap: Float = 0.004

  static func drawers(_ s: Spec) -> Model {
    var m = Model(); let c = carcass(&m, s)
    let columns = s.type == "dresser" ? max(2, Int((s.w / 0.76).rounded())) : s.type == "chest_drawers" && s.w > 1.2 ? 2 : 1
    let rows = s.type == "nightstand" || s.type == "filing_cabinet" ? 2 : s.type == "dresser" ? 3 : max(3, Int(((s.h - 0.06) / 0.25).rounded()))
    let w = (2 * c.x + gap) / Float(columns), h = (c.y1 - c.y0 + gap) / Float(rows)
    for i in 0..<columns { for j in 0..<rows {
      let x0 = -c.x + Float(i) * w, y0 = c.y0 + Float(j) * h, x1 = x0 + w - gap, y1 = y0 + h - gap
      m.front(x0, x1, y0, y1, z: c.z, style: s["front"])
      let z = c.z + frontThick, mid = (y0 + y1) / 2
      if s.type == "filing_cabinet" {
        m.handle(s["handles"], x: (x0 + x1) / 2, y: y1 - 0.07, z: z, upright: false, length: 0.12)
        m.add(Channel.hardware, .box([(x0 + x1) / 2 - 0.04, y1 - 0.135, z - 0.001], [(x0 + x1) / 2 + 0.04, y1 - 0.1, z + 0.003], 0.001))
      } else if s["handles"] == "knob", w > 0.62 { for k in [Float(0.25), 0.75] { m.handle("knob", x: mix(x0, x1, k), y: mid, z: z, upright: false) } }
      else { m.handle(s["handles"], x: (x0 + x1) / 2, y: mid, z: z, upright: false, length: min(0.2, w * 0.35)) }
    } }
    return m
  }

  static func doorCount(_ s: Spec) -> Int {
    switch s.type {
    case "wardrobe": s["doors"] == "hinged" || s["doors"].isEmpty ? max(2, Int((s.w / 0.56).rounded())) : max(2, Int((s.w / 0.95).rounded()))
    case "sideboard": max(2, Int((s.w / 0.42).rounded()))
    default: max(1, Int((s.w / 0.5).rounded()))
    }
  }
  static func wardrobe(_ s: Spec) -> Model {
    var m = Model(); let c = carcass(&m, s), n = doorCount(s), w = (2 * c.x + gap) / Float(n), sliding = s["doors"] != "hinged"
    for k in 0..<n {
      let x0 = -c.x + Float(k) * w, x1 = x0 + w - gap, mid = mix(c.y0, c.y1, 0.48)
      if sliding {
        let a = x0 - (k == 0 ? 0 : 0.012), b = x1 + (k == n - 1 ? 0 : 0.012), z = c.z + (k % 2 == 0 ? 0 : proud(s) - frontThick) * (s["handles"] == "none" ? 0 : 0.8)
        if s["doors"] == "mirror" {
          m.add(Channel.body, .box([a, c.y0, z], [b, c.y1, z + frontThick * 0.75]))
          m.add(Channel.mirror, .box([a + 0.03, c.y0 + 0.03, z], [b - 0.03, c.y1 - 0.03, z + frontThick], 0.002))
        } else { m.front(a, b, c.y0, c.y1, z: z, style: s["front"] == "shaker" ? "flat" : s["front"]) }
        if s["handles"] != "none" { let p = k % 2 == 0 ? a + 0.05 : b - 0.05; m.add(Channel.hardware, .box([p - 0.011, mid - 0.1, z + frontThick - 0.002], [p + 0.011, mid + 0.1, z + frontThick + 0.004], 0.002)) }
        continue
      }
      m.front(x0, x1, c.y0, c.y1, z: c.z, style: s["front"])
      // Pairs open from the middle.
      let left = k % 2 == 0 && k + 1 < n
      m.handle(s["handles"], x: left ? x1 - 0.035 : x0 + 0.035, y: mid, z: c.z + frontThick, upright: true, length: 0.2)
    }
    // Cornice.
    m.add(Channel.body, .box([-s.w / 2, s.h - 0.05, -s.d / 2], [s.w / 2, s.h, c.z + frontThick + 0.006], 0.008))
    return m
  }

  static func sideboard(_ s: Spec) -> Model {
    var m = Model(); let c = carcass(&m, s), n = doorCount(s), w = (2 * c.x + gap) / Float(n), style = s["front"]
    for k in 0..<n {
      let x0 = -c.x + Float(k) * w, x1 = x0 + w - gap
      m.front(x0, x1, c.y0, c.y1, z: c.z, style: style)
      let left = k % 2 == 0 && k + 1 < n
      m.handle(s["handles"], x: left ? x1 - 0.035 : x0 + 0.035, y: mix(c.y0, c.y1, 0.72), z: c.z + frontThick, upright: true, length: 0.12)
    }
    return m
  }

  /// TV stand: doors at each end and an open shelf between them.
  static func tvStand(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, zf = s.d / 2 - proud(s), z0 = -s.d / 2, y0 = storageBase(s), t: Float = 0.022, bay = s.w * 0.31
    m.add(Channel.body, .box([-x, s.h - t, z0], [x, s.h, zf + frontThick + 0.002], 0.005)); m.add(Channel.body, .box([-x, y0, z0], [x, y0 + t, zf + frontThick + 0.002], 0.005))
    for k in [-x + t / 2, -x + bay, x - bay, x - t / 2] { m.add(Channel.body, .box([k - t / 2, y0 + t - 0.002, z0], [k + t / 2, s.h - t + 0.002, zf + 0.001], 0.002)) }
    m.add(Channel.body, .box([-x + 0.01, y0 + t, z0 + 0.004], [x - 0.01, s.h - t, z0 + 0.012], 0))
    let mid = (y0 + s.h) / 2
    m.add(Channel.body, .box([-x + bay, mid - 0.009, z0 + 0.01], [x - bay, mid + 0.009, zf - 0.02], 0.002))
    for q in [Float(-1), 1] {
      let a = q < 0 ? -x + 0.003 : x - bay + 0.002, b = q < 0 ? -x + bay - 0.002 : x - 0.003
      m.front(a, b, y0 + t + 0.003, s.h - t - 0.003, z: zf, style: s["front"])
      m.handle(s["handles"], x: q < 0 ? b - 0.04 : a + 0.04, y: mid, z: zf + frontThick, upright: true, length: 0.12)
    }
    m.legs(s["legs"], w: s.w, d: s.d - proud(s), y: y0, inset: 0.08, r: 0.02, splay: 0.03)
    return m
  }
  static func tvShelf(_ s: Spec) -> (x: Float, y: Float) { (s.w / 2 - s.w * 0.31, (storageBase(s) + s.h) / 2 + 0.009) }

  // MARK: Shelves

  static func shelfCount(_ s: Spec) -> Int { max(2, Int(((s.h - 0.08) / 0.345).rounded())) }
  static func bookcase(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, t: Float = 0.022, n = shelfCount(s), y0: Float = 0.07
    for k in [Float(-1), 1] { m.add(Channel.body, .box([k * x, 0, -z], [k * (x - t), s.h, z], 0.003)) }
    m.add(Channel.body, .box([-x + 0.01, 0.02, -z], [x - 0.01, s.h - 0.005, -z + 0.008], 0)); m.add(Channel.body, .box([-x + t, 0, z - 0.03], [x - t, y0, z - 0.015], 0.002))
    let pitch = (s.h - t - y0) / Float(n)
    for k in 0...n { let y = y0 + Float(k) * pitch; m.add(Channel.body, .box([-x + t - 0.002, y, -z + 0.004], [x - t + 0.002, y + t, z - 0.004], 0.003)) }
    if s["books"] == "yes" {
      var g = SplitMix64(seed: 11)
      for k in 0..<n { books(&m, x0: -x + t + 0.006, x1: x - t - 0.006, y: y0 + Float(k) * pitch + t, room: pitch - t - 0.02, zBack: -z + 0.012, depth: s.d - 0.05, &g, seed: k) }
    }
    return m
  }
  /// A lived-in row: runs of upright books, a leaning one, a flat pile or an ornament, and some air.
  static func books(_ m: inout Model, x0: Float, x1: Float, y: Float, room: Float, zBack: Float, depth: Float, _ g: inout SplitMix64, seed: Int) {
    let channels = [Channel.accent, Channel.books, Channel.paper]; var x = x0, left = seed
    func next(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &g) }
    while x < x1 - 0.05 {
      switch left % 4 {
      case 0, 2:
        let end = min(x1, x + next(0.2, 0.36)); var c = Int.random(in: 0..<3, using: &g)
        while x < end - 0.02 {
          let w = min(next(0.018, 0.042), x1 - x), h = min(room, next(0.19, 0.275)), d = min(depth, next(0.14, 0.2))
          if Float.random(in: 0...1, using: &g) < 0.55 { c = (c + 1) % 3 }
          m.add(channels[c], .box([x, y, zBack + depth - d - 0.02], [x + w - 0.0015, y + h, zBack + depth - 0.02], 0)); x += w
        }
      case 1: // flat pile with a small bowl
        guard x1 - x > 0.2 else { x = x1; break }
        var top = y; let c = x + 0.12
        for k in 0..<3 { let w = 0.1 - Float(k) * 0.008, h = next(0.022, 0.035); if top + h > y + room { break }
          m.add(channels[(k + seed) % 3], Solid.box([-w, 0, -0.075], [w, h, 0.075], 0).turned(y: next(-0.12, 0.12)).moved(c, top, zBack + depth * 0.55)); top += h }
        if y + room - top > 0.07 { m.lathe(Channel.paper, at: [c, top, zBack + depth * 0.55], [[0, 0], [0.022, 0], [0.05, 0.045], [0.046, 0.045], [0.02, 0.008], [0, 0.008]], 12) }
        x += 0.25
      default: // vase and space
        guard x1 - x > 0.12 else { x = x1; break }
        let h = min(room * 0.8, 0.2)
        m.lathe(Channel.accent, at: [x + 0.07, y, zBack + depth * 0.55], [[0, 0], [0.03, 0], [0.047, h * 0.35], [0.04, h * 0.65], [0.016, h * 0.85], [0.021, h], [0.015, h], [0.012, h * 0.85], [0, h * 0.8]], 14)
        x += 0.19
      }
      left += 1
    }
  }
  static func cubeGrid(_ s: Spec) -> (columns: Int, rows: Int) { (max(1, Int((s.w / 0.375).rounded())), max(1, Int((s.h / 0.375).rounded()))) }
  static func cubeShelf(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, (nc, nr) = cubeGrid(s), t: Float = 0.034, thin: Float = 0.016
    for k in [Float(-1), 1] { m.add(Channel.body, .box([k * x, 0, -z], [k * (x - t), s.h, z], 0.003)) }
    m.add(Channel.body, .box([-x + t, 0, -z], [x - t, t, z], 0.003)); m.add(Channel.body, .box([-x + t, s.h - t, -z], [x - t, s.h, z], 0.003))
    m.add(Channel.body, .box([-x + 0.01, 0.01, -z], [x - 0.01, s.h - 0.01, -z + 0.006], 0))
    let cw = (s.w - 2 * t) / Float(nc), ch = (s.h - 2 * t) / Float(nr)
    for k in 1..<max(nc, 1) where nc > 1 { let p = -x + t + cw * Float(k); m.add(Channel.body, .box([p - thin / 2, t, -z + 0.004], [p + thin / 2, s.h - t, z - 0.002], 0.002)) }
    for k in 1..<max(nr, 1) where nr > 1 { let p = t + ch * Float(k); m.add(Channel.body, .box([-x + t, p - thin / 2, -z + 0.004], [x - t, p + thin / 2, z - 0.002], 0.002)) }
    guard s["bins"] == "yes" else { return m }
    var g = SplitMix64(seed: 5)
    for j in 0..<nr { for i in 0..<nc {
      let x0 = -x + t + cw * Float(i) + thin / 2 + 0.004, x1 = x0 + cw - thin - 0.008, y0 = t + ch * Float(j) + (j > 0 ? thin / 2 : 0), room = ch - thin - 0.02
      switch (i * 2 + j * 3 + j / 2) % 5 {
      case 0, 3: // fabric bin
        m.add(Channel.accent, .soft([x0 + 0.004, y0, -z + 0.03], [x1 - 0.004, y0 + room * 0.9, z - 0.015], r: 0.014))
        m.add(Channel.books, .box([(x0 + x1) / 2 - 0.035, y0 + room * 0.6, z - 0.016], [(x0 + x1) / 2 + 0.035, y0 + room * 0.66, z - 0.009], 0.002))
      case 1:
        var only = Model(); books(&only, x0: x0, x1: x0 + (x1 - x0) * 0.8, y: y0, room: room, zBack: -z + 0.01, depth: s.d - 0.04, &g, seed: 0)
        for c in only.order { m.add(c == Channel.paper ? Channel.books : c, only.solids[c]!) }
      case 2: m.lathe(Channel.books, at: [(x0 + x1) / 2, y0, 0.02], [[0, 0], [0.04, 0], [0.085, room * 0.3], [0.07, room * 0.55], [0.03, room * 0.72], [0.036, room * 0.78], [0.026, room * 0.78], [0, room * 0.6]], 18)
      default: break
      }
    } }
    return m
  }

  static func displayCabinet(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z0 = -s.d / 2, zf = s.d / 2 - proud(s), t: Float = 0.022, y0 = storageBase(s), split = y0 + (s.h - y0) * 0.36, n = max(2, Int((s.w / 0.55).rounded()))
    m.add(Channel.body, .box([-x + 0.004, y0, z0], [x - 0.004, split - 0.015, zf])); m.add(Channel.body, .box([-x, split - 0.02, z0], [x, split + 0.01, zf + frontThick + 0.006], 0.006))
    for k in [Float(-1), 1] { m.add(Channel.body, .box([k * (x - 0.004), split, z0], [k * (x - 0.004 - t), s.h - 0.03, zf], 0.003)) }
    m.add(Channel.body, .box([-x + 0.01, split, z0], [x - 0.01, s.h - 0.03, z0 + 0.01], 0)); m.add(Channel.body, .box([-x, s.h - 0.045, z0], [x, s.h, zf + frontThick + 0.008], 0.01))
    if s["legs"] == "plinth" { m.add(Channel.body, .box([-x + 0.03, 0, z0 + 0.03], [x - 0.03, y0 + 0.004, zf - 0.03])) }
    else { var l = Model(); l.legs(s["legs"], w: s.w, d: s.d - proud(s), y: y0, channel: Channel.body); m.add(l) { $0.moved(0, 0, -proud(s) / 2) } }
    let w = (2 * x - 0.012) / Float(n), up0 = split + 0.014, up1 = s.h - 0.049
    for k in 0..<n {
      let a = -x + 0.006 + Float(k) * w, b = a + w - 0.004, r: Float = 0.042, left = k % 2 == 0 && k + 1 < n
      m.front(a, b, y0 + 0.003, split - 0.023, z: zf, style: "shaker")
      for q in [(a, up0, a + r, up1), (b - r, up0, b, up1), (a + r, up0, b - r, up0 + r), (a + r, up1 - r, b - r, up1), (a + r, mix(up0, up1, 0.5) - 0.009, b - r, mix(up0, up1, 0.5) + 0.009)] {
        m.add(Channel.body, .box([q.0, q.1, zf], [q.2, q.3, zf + frontThick], 0.0025))
      }
      m.add(Channel.glass, .box([a + r - 0.003, up0 + r - 0.003, zf + 0.006], [b - r + 0.003, up1 - r + 0.003, zf + 0.01], 0))
      let hx = left ? b - 0.022 : a + 0.022
      m.handle(s["handles"], x: hx, y: mix(y0, split, 0.7), z: zf + frontThick, upright: true, length: 0.1); m.handle(s["handles"], x: hx, y: mix(up0, up1, 0.3), z: zf + frontThick, upright: true, length: 0.1)
    }
    // Shelves with crockery behind the glass.
    let shelves = 3, pitch = (up1 - up0) / Float(shelves)
    for j in 0..<shelves {
      let y = up0 + pitch * Float(j)
      if j > 0 { m.add(Channel.body, .box([-x + t, y - 0.012, z0 + 0.008], [x - t, y, zf - 0.015], 0.002)) }
      let count = max(2, min(5, Int(s.w / 0.24))), mid = (z0 + zf) / 2
      for k in 0..<count {
        let p = V3(mix(-x + 0.14, x - 0.14, count == 1 ? 0.5 : Float(k) / Float(count - 1)), y, mid)
        switch (k + j * 2) % 3 {
        case 0: m.lathe(Channel.accent, at: p, [[0, 0], [0.03, 0], [0.075, 0.055], [0.07, 0.055], [0.03, 0.008], [0, 0.008]], 10)
        case 1: for q in 0..<4 { m.add(Channel.accent, Solid.cylinder(0.05, 0.085, y0: 0, y1: 0.012, 10, bevel: 0).moved(p.x, y + Float(q) * 0.013, mid)) }
        default: let h = min(0.19, pitch * 0.6); m.lathe(Channel.accent, at: p, [[0, 0], [0.03, 0], [0.055, h * 0.4], [0.02, h * 0.8], [0.028, h], [0.02, h], [0, h * 0.7]], 10)
        }
      }
    }
    return m
  }

  static func wallShelf(_ s: Spec) -> Model {
    var m = Model(); let x = s.w / 2, z = s.d / 2, visible = s["brackets"] == "yes", t = visible ? s.h * 0.5 : s.h
    m.add(Channel.body, .box([-x, s.h - t, -z], [x, s.h, z], 0.004))
    if visible { for k in [Float(-1), 1] { m.add(Channel.hardware, .box([k * x * 0.68 - 0.012, 0, -z], [k * x * 0.68 + 0.012, s.h - t + 0.001, z - 0.02], 0.002)) } }
    return m
  }
  static func shoeCabinet(_ s: Spec) -> Model {
    var m = Model(); let c = carcass(&m, s), n = max(2, Int(((c.y1 - c.y0) / 0.34).rounded())), h = (c.y1 - c.y0 + gap) / Float(n)
    for k in 0..<n {
      let y = c.y0 + Float(k) * h
      m.front(-c.x, c.x, y, y + h - gap, z: c.z, style: "flat"); m.handle(s["handles"], x: 0, y: y + h - 0.05, z: c.z + frontThick, upright: false, length: 0.14)
    }
    return m
  }
  static func coatRack(_ s: Spec) -> Model {
    var m = Model(); let r = min(s.w, s.d) / 2
    m.lathe(Channel.body, [[0, 0], [r * 0.82, 0], [r * 0.84, 0.01], [r * 0.8, 0.026], [0.03, 0.034], [0.021, 0.07], [0.019, s.h - 0.03], [0.026, s.h - 0.02], [0.02, s.h], [0, s.h]], 24)
    for (level, n, drop, reach) in [(s.h - 0.1, 4, Float(0), r - 0.012), (s.h - 0.38, 4, 0.5, r * 0.75)] {
      for k in 0..<n {
        let a = (Float(k) + drop) / Float(n) * 2 * .pi, u = V3(cos(a), 0, sin(a))
        m.add(Channel.body, .tube([u * 0.012 + [0, level - 0.1, 0], u * (reach * 0.65) + [0, level - 0.03, 0], u * reach + [0, level + 0.055, 0]], 8, r: { t in V2(repeating: mix(0.011, 0.009, t)) }))
        m.add(Channel.body, Solid.ball([0.0135, 0.0135, 0.0135], 8).moved(u * (reach - 0.0015) + [0, level + 0.06, 0]))
      }
    }
    return m
  }
}
