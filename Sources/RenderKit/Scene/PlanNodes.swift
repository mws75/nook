import AppKit
import DesignCore
import Foundation
import GeometryKit
import RealityKit
import simd

/// One wall with its openings, baseboards and the stub shown when it is lowered.
@MainActor final class WallNode {
  static let stub = 0.1, ghost: Float = 0.004
  let root = Entity(), full = Entity(), low = Entity(), trim = Entity()
  let segment: WallSegment, mesh: WallMesh
  private var painted: [(side: WallSide, model: ModelEntity)] = []
  /// 1 is standing, 0 is lowered.
  private(set) var level: Float = 1
  private var goal: Float = 1
  private var hidden = false

  init(_ segment: WallSegment, _ mesh: WallMesh, low lowMesh: WallMesh?, trim parts: [MeshPart], _ lib: MaterialLibrary) {
    self.segment = segment; self.mesh = mesh
    for (parts, parent) in [(mesh.parts, full), (lowMesh?.parts ?? [], low)] {
      for p in parts {
        guard let m = p.mesh() else { continue }
        let e = ModelEntity(mesh: m, materials: [Self.fixed(p.channel, lib)])
        if let s = WallSide(rawValue: p.channel) { painted.append((s, e)) }
        if p.channel == "glass" || parent === low { e.components.set(DynamicLightShadowComponent(castsShadow: false)) }
        parent.addChild(e)
      }
    }
    for p in parts {
      guard let m = p.mesh() else { continue }
      let e = ModelEntity(mesh: m, materials: [p.channel == "corner" ? ShadowLook.gradient(0.3) : lib.material(Finish(RGB("#F6F3EE"), .ceramic), .item)])
      e.components.set(DynamicLightShadowComponent(castsShadow: false))
      (p.channel == "corner" ? full : trim).addChild(e)
    }
    for e in [full, low, trim] { root.addChild(e) }
    low.isEnabled = false
  }
  private static func fixed(_ channel: String, _ lib: MaterialLibrary) -> any Material {
    switch channel {
    case "glass": lib.material(Finish(RGB("#CFE3EA"), .glass), .item)
    case "leaf": lib.material(Finish(RGB("#F2EEE6"), .paint), .item)
    case "frame": lib.material(Finish(RGB("#FAF8F4"), .paint), .item)
    case "edge": lib.material(Finish(RGB("#E6E0D6"), .paint), .item)
    default: lib.material(Design.defaultWall, .wall)
    }
  }
  func paint(_ finish: (WallSide) -> any Material) { for p in painted { p.model.model?.materials = [finish(p.side)] } }

  func set(lowered: Bool, hidden: Bool, animated: Bool) {
    self.hidden = hidden
    goal = lowered ? 0 : 1
    if !animated { level = goal }
    show()
  }
  /// True while still moving.
  func step(_ dt: Float) -> Bool {
    guard level != goal else { return false }
    let d = dt / 0.16
    level = goal > level ? min(goal, level + d) : max(goal, level - d)
    show()
    return level != goal
  }
  private func show() {
    let eased = level * level * (3 - 2 * level), s = Float(Self.stub / max(Self.stub, segment.height))
    low.isEnabled = level == 0
    // A lowered wall goes on casting its shadow, so the light in the room does not jump while orbiting.
    full.isEnabled = level > 0 || !hidden
    full.scale.y = level > 0 ? s + (1 - s) * eased : 1
    if level > 0 { full.components.remove(OpacityComponent.self) } else { full.components.set(OpacityComponent(opacity: WallNode.ghost)) }
  }
}

@MainActor enum ShadowLook {
  private static var ramp: TextureResource?
  /// Black, fading out along u from 0 to 1.
  static func gradient(_ strength: Float) -> UnlitMaterial {
    if ramp == nil {
      let n = 64, v = (0..<(n * 4)).map { i in pow(1 - Float(i % n) / Float(n - 1), 2.2) }
      ramp = ContactShadow.alpha(v, n, 4).flatMap { try? TextureResource(image: $0, options: .init(semantic: .raw, mipmapsMode: .none)) }
    }
    return dark(ramp, strength)
  }
  static func dark(_ t: TextureResource?, _ strength: Float) -> UnlitMaterial {
    var m = UnlitMaterial(applyPostProcessToneMap: false)
    m.color = .init(tint: NSColor(srgbRed: 0.1, green: 0.06, blue: 0.04, alpha: 1))
    m.blending = .transparent(opacity: t.map { .init(scale: strength, texture: .init($0)) } ?? .init(floatLiteral: 0))
    m.writesDepth = false
    return m
  }
}

/// Small meshes that follow the plan: baseboards and the soft shading where surfaces meet.
enum PlanTrim {
  /// Stretches of a wall face that reach the floor, as offsets along the wall.
  static func runs(_ s: WallSegment, _ plan: FloorPlan, from: Double, to: Double) -> [(Double, Double)] {
    var out: [(Double, Double)] = [], x = from
    for o in plan.openings(on: s.id).filter({ $0.sill < 0.1 }).sorted(by: { $0.offset < $1.offset }) {
      let a = o.offset - o.width / 2 - 0.06, b = o.offset + o.width / 2 + 0.06
      if a > x { out.append((x, min(a, to))) }
      x = max(x, b)
    }
    if x < to { out.append((x, to)) }
    return out.filter { $0.1 - $0.0 > 0.02 }
  }
  /// Ends of a face: at an outside corner it runs on past the centreline by half the wall.
  static func span(_ s: WallSegment, _ side: WallSide, _ poly: [Vec2]) -> (from: Double, to: Double, inStart: Bool, inEnd: Bool) {
    let n = s.normal(side) * (s.thickness / 2 + 0.04), k = s.thickness / 2
    let a = Geo.contains(poly, s.a - s.direction * (k + 0.04) + n), b = Geo.contains(poly, s.b + s.direction * (k + 0.04) + n)
    return (a ? -k : 0, b ? s.length + k : s.length, !a, !b)
  }
  static func point(_ s: WallSegment, _ side: WallSide, _ along: Double, _ out: Double, _ y: Double) -> F3 {
    let p = s.point(at: along) + s.normal(side) * (s.thickness / 2 + out)
    return F3(Float(p.x), Float(y), Float(p.y))
  }
  static func strip(_ m: inout MeshPart, _ a: F3, _ b: F3, _ c: F3, _ d: F3, toward n: F3, _ uv: [SIMD2<Float>]) {
    let flip = simd_dot(simd_cross(b - a, c - a), n) < 0
    m.quad(flip ? [d, c, b, a] : [a, b, c, d], n, flip ? uv.reversed() : uv)
  }
  static let ramp: [SIMD2<Float>] = [[0.01, 0.5], [0.01, 0.5], [0.99, 0.5], [0.99, 0.5]]

  static func walls(_ plan: FloorPlan) -> [UUID: [MeshPart]] {
    var out: [UUID: [MeshPart]] = [:]
    for room in plan.rooms {
      let poly = plan.polygon(room)
      for (s, side) in plan.faces(of: room) {
        var board = MeshPart(channel: "board"), corner = MeshPart(channel: "corner")
        let e = span(s, side, poly), n2 = s.normal(side), n = F3(Float(n2.x), 0, Float(n2.y)), dir = F3(Float(s.direction.x), 0, Float(s.direction.y))
        let h = min(0.085, s.height), t = 0.013
        for (a, b) in runs(s, plan, from: e.from, to: e.to) {
          strip(&board, point(s, side, a, t, 0), point(s, side, b, t, 0), point(s, side, b, t, h), point(s, side, a, t, h), toward: n, ramp)
          strip(&board, point(s, side, a, 0, h), point(s, side, b, 0, h), point(s, side, b, t, h), point(s, side, a, t, h), toward: [0, 1, 0], ramp)
          strip(&board, point(s, side, a, 0, 0), point(s, side, a, 0, h), point(s, side, a, t, h), point(s, side, a, t, 0), toward: -dir, ramp)
          strip(&board, point(s, side, b, 0, 0), point(s, side, b, 0, h), point(s, side, b, t, h), point(s, side, b, t, 0), toward: dir, ramp)
        }
        // Gradients beside inside corners. Skipped where an opening is too close.
        let w = 0.4, gaps = plan.openings(on: s.id)
        for (on, x, k) in [(e.inStart, 0.0, 1.0), (e.inEnd, s.length, -1.0)] where on {
          let far = x + k * (w + 0.1)
          if gaps.contains(where: { abs($0.offset - (x + far) / 2) < ($0.width + w + 0.1) / 2 }) || s.length < w * 2 { continue }
          let x0 = x + k * 0.05
          strip(&corner, point(s, side, x0, 0.002, h), point(s, side, x0, 0.002, s.height - 0.001), point(s, side, x0 + k * w, 0.002, s.height - 0.001), point(s, side, x0 + k * w, 0.002, h), toward: n, ramp)
        }
        out[s.id, default: []] += [board, corner].filter { !$0.indices.isEmpty }
      }
    }
    return out
  }
  /// Shading on the floor along every wall.
  static func floor(_ plan: FloorPlan) -> MeshPart {
    var m = MeshPart(channel: "shade")
    for room in plan.rooms {
      let poly = plan.polygon(room)
      for (s, side) in plan.faces(of: room) {
        let e = span(s, side, poly)
        for (a, b) in runs(s, plan, from: e.from, to: e.to) {
          strip(&m, point(s, side, a, 0, 0.002), point(s, side, b, 0, 0.002), point(s, side, b, 0.45, 0.002), point(s, side, a, 0.45, 0.002), toward: [0, 1, 0], ramp)
        }
      }
    }
    return m
  }
  static func ceiling(_ floor: MeshPart, _ y: Float) -> MeshPart {
    var m = floor
    m.positions = floor.positions.map { [$0.x, y, $0.z] }
    m.normals = floor.normals.map { -$0 }
    for i in stride(from: 0, to: m.indices.count - 2, by: 3) { m.indices.swapAt(i, i + 2) }
    // A top face as well, or sunlight comes straight through.
    // The second sheet sits well clear of the walls, because shadows start a little behind what casts them.
    let under = m
    for (p, extra) in [(floor, Float(0.1)), (under, 0.3)] {
      let o = UInt32(m.positions.count)
      m.positions += p.positions.map { [$0.x, y + extra, $0.z] }; m.normals += p.normals; m.uvs += p.uvs; m.indices += p.indices.map { $0 + o }
    }
    return m
  }
  /// Blurred outline of the home, for the shadow it drops on the page.
  static func ground(_ plan: FloorPlan) -> (image: CGImage, center: Vec2, size: Vec2)? {
    guard let b = plan.bounds else { return nil }
    let margin = 1.6, size = b.max - b.min + Vec2(repeating: margin * 2), lo = b.min - Vec2(repeating: margin), n = 160
    let polys = plan.rooms.map(plan.polygon)
    let boxes = plan.segments.map(\.footprint)
    var v = [Float](repeating: 0, count: n * n)
    for y in 0..<n { for x in 0..<n {
      let p = lo + Vec2((Double(x) + 0.5) / Double(n), (Double(y) + 0.5) / Double(n)) * size
      if polys.contains(where: { Geo.contains($0, p) }) || boxes.contains(where: { $0.contains(p) }) { v[y * n + x] = 1 }
    } }
    let r = { (s: Double) in max(1, Int(0.38 / s * Double(n))) }
    return ContactShadow.alpha(ContactShadow.blur(v, n, n, rx: r(size.x), ry: r(size.y)), n, n).map { ($0, (b.min + b.max) / 2, size) }
  }
}
