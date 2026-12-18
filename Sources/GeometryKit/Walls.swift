import DesignCore
import Foundation
import simd

/// World space. Channels: "a", "b" (the two wall faces), "edge" (tops, ends, reveals), and for openings "frame", "leaf", "glass".
public struct WallMesh: Sendable {
  public var wall: UUID
  public var parts: [MeshPart]
  /// Solid boxes in wall space (x along the wall from its start, y up, z towards side A) for picking.
  public var solids: [LocalBox]
  public init(wall: UUID, parts: [MeshPart], solids: [LocalBox]) { self.wall = wall; self.parts = parts; self.solids = solids }
}

public enum PlanMesher {
  public static let doorAngle = 80 * Double.pi / 180

  /// `height` overrides every wall height, for "walls down". Doors, windows and frames taller than the wall are left out, but their gaps stay.
  /// `doorAngle` is how far hinged doors stand open, in radians.
  public static func walls(_ plan: FloorPlan, height: Double? = nil, doorAngle: Double = doorAngle) -> [WallMesh] {
    let shapes = WallJoint.solve(plan)
    let openings = Dictionary(grouping: plan.openings, by: \.wall)
    return plan.segments.compactMap { s in
      shapes[s.id].map { mesh(s, $0, openings[s.id] ?? [], height: max(0.01, height ?? s.height), doorAngle: doorAngle) }
    }
  }

  /// Plan outline of each wall after mitring, counted from the start on side A, round the end, and back along side B.
  public static func outlines(_ plan: FloorPlan) -> [UUID: [Vec2]] {
    let shapes = WallJoint.solve(plan)
    return Dictionary(plan.segments.compactMap { s in shapes[s.id].map { (s.id, ($0.start.reversed() + $0.end).map { p in s.a + s.direction * p.x + s.normal(.a) * p.y }) } }, uniquingKeysWith: { a, _ in a })
  }

  static func mesh(_ s: WallSegment, _ shape: WallJoint.Shape, _ openings: [Opening], height h: Double, doorAngle: Double) -> WallMesh {
    let half = s.thickness / 2, d = s.direction, na = s.normal(.a), len = s.length
    // Openings may only cut where both faces exist.
    let lo = shape.start.map(\.x).max()! + 0.01, hi = shape.end.map(\.x).min()! - 0.01
    let cuts = openings.compactMap { o -> (o: Opening, x0: Double, x1: Double, y0: Double, y1: Double)? in
      let x0 = max(lo, o.offset - o.width / 2), x1 = min(hi, o.offset + o.width / 2), y0 = max(0, o.sill), y1 = min(h, o.sill + o.height)
      return x1 - x0 > 0.05 && y1 - y0 > 1e-6 ? (o, x0, x1, y0, y1) : nil
    }
    func lines(_ v: [Double]) -> [Double] { v.sorted().reduce(into: []) { if $0.isEmpty || $1 - $0.last! > 1e-6 { $0.append($1) } } }
    let xs = lines([-1e9, 1e9] + cuts.flatMap { [$0.x0, $0.x1] }), ys = lines([0, h] + cuts.flatMap { [$0.y0, $0.y1] })
    let nx = xs.count - 1, ny = ys.count - 1
    func solid(_ i: Int, _ j: Int) -> Bool {
      guard i >= 0, j >= 0, i < nx, j < ny else { return false }
      let x = i == 0 ? xs[1] - 1e-6 : i == nx - 1 ? xs[i] + 1e-6 : (xs[i] + xs[i + 1]) / 2, y = (ys[j] + ys[j + 1]) / 2
      return nx == 1 || !cuts.contains { x > $0.x0 && x < $0.x1 && y > $0.y0 && y < $0.y1 }
    }
    /// Plan points across the wall at column line i, from side A to side B. The two ends carry the mitre.
    func across(_ i: Int) -> [Vec2] { i == 0 ? shape.start : i == nx ? shape.end : [[xs[i], half], [xs[i], -half]] }

    var a = Solid(), b = Solid(), edge = Solid(), solids: [LocalBox] = []
    func world(_ p: Vec2, _ y: Double) -> V3 { let q = s.a + d * p.x + na * p.y; return [Float(q.x), Float(y), Float(q.y)] }
    func quad(_ t: inout Solid, _ p: Vec2, _ q: Vec2, _ y0: Double, _ y1: Double, _ out: Vec2, _ u: (Vec2) -> Double) {
      guard simd_distance(p, q) > 1e-7 else { return }
      let o = UInt32(t.p.count), n = V3(Float(out.x), 0, Float(out.y))
      for (v, y) in [(p, y0), (q, y0), (q, y1), (p, y1)] { t.p.append(world(v, y)); t.n.append(n); t.uv.append([Float(u(v)), Float(y)]) }
      let up = simd_dot(simd_cross(t.p[Int(o) + 1] - t.p[Int(o)], t.p[Int(o) + 2] - t.p[Int(o)]), n) > 0
      t.i += up ? [o, o + 1, o + 2, o, o + 2, o + 3] : [o, o + 2, o + 1, o, o + 3, o + 2]
    }
    func flat(_ poly: [Vec2], _ y: Double, up: Bool) {
      let o = UInt32(edge.p.count)
      for v in poly { edge.p.append(world(v, y)); edge.n.append([0, up ? 1 : -1, 0]); edge.uv.append([Float(v.x), Float(v.y)]) }
      for t in Triangulator.triangles(poly) {
        let q = [t.0, t.1, t.2].map { UInt32($0) + o }
        let faces = simd_cross(edge.p[Int(q[1])] - edge.p[Int(q[0])], edge.p[Int(q[2])] - edge.p[Int(q[0])]).y > 0
        edge.i += faces == up ? q : [q[0], q[2], q[1]]
      }
    }
    func cross(_ line: [Vec2], _ y0: Double, _ y1: Double, forward: Bool) {
      for (p, q) in zip(line, line.dropFirst()) {
        let e = q - p, l = simd_length(e)
        guard l > 1e-7 else { continue }
        // Lines run from A to B, so turning left or right gives the outward side.
        let out = Vec2(-e.y, e.x) / l * (forward ? 1 : -1)
        quad(&edge, p, q, y0, y1, d * out.x + na * out.y) { $0.y }
      }
    }
    for i in 0..<nx {
      let l = across(i), r = across(i + 1)
      var run: Double?
      for j in 0..<ny {
        guard solid(i, j) else { continue }
        let (y0, y1) = (ys[j], ys[j + 1])
        quad(&a, l.first!, r.first!, y0, y1, na) { len - $0.x }
        quad(&b, l.last!, r.last!, y0, y1, -na) { $0.x }
        if !solid(i - 1, j) { cross(l, y0, y1, forward: false) }
        if !solid(i + 1, j) { cross(r, y0, y1, forward: true) }
        if !solid(i, j - 1) { flat(l + r.reversed(), y0, up: false) }
        if !solid(i, j + 1) { flat(l + r.reversed(), y1, up: true) }
        run = run ?? y0
        if !solid(i, j + 1) {
          solids.append(LocalBox(min: [l.map(\.x).min()!, run!, -half], max: [r.map(\.x).max()!, y1, half])); run = nil
        }
      }
    }
    var m = Model()
    m.add("a", a); m.add("b", b); m.add("edge", edge)
    // Opening pieces are modelled with x along the wall and z towards side B, which keeps the frame right-handed.
    let turn = simd_float3x3([Float(d.x), 0, Float(d.y)], [0, 1, 0], [Float(-na.x), 0, Float(-na.y)])
    for c in cuts where c.o.sill + c.o.height <= h + 1e-6 {
      var parts = OpeningModel.build(c.o, width: Float(c.x1 - c.x0), height: Float(c.y1 - c.y0), wall: Float(s.thickness), angle: Float(doorAngle))
      let origin = world([(c.x0 + c.x1) / 2, 0], c.y0)
      parts = { var t = Model(); t.add(parts) { $0.turned(simd_quatf(turn)).moved(origin) }; return t }()
      m.add(parts)
    }
    return WallMesh(wall: s.id, parts: m.parts, solids: solids)
  }
}

/// Where walls meet. Points are (distance along the wall, offset towards side A).
enum WallJoint {
  /// The wall's two ends, each listed from side A to side B.
  struct Shape { var start: [Vec2], end: [Vec2] }
  private struct End { var wall: UUID, atStart: Bool, out: Vec2, half: Double, length: Double }

  static func solve(_ plan: FloorPlan) -> [UUID: Shape] {
    let segments = plan.segments
    var ends: [UUID: [End]] = [:], order: [UUID] = []
    let byID = Dictionary(segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for w in plan.walls {
      guard let s = byID[w.id] else { continue }
      for (c, start) in [(w.start, true), (w.end, false)] {
        if ends[c] == nil { order.append(c) }
        ends[c, default: []].append(End(wall: w.id, atStart: start, out: start ? s.direction : -s.direction, half: s.thickness / 2, length: s.length))
      }
    }
    /// For each wall end: points on its left and right (looking out from the corner), as (along, across) from the corner.
    var shapes = byID.mapValues { s in Shape(start: [[0, s.thickness / 2], [0, -s.thickness / 2]], end: [[s.length, s.thickness / 2], [s.length, -s.thickness / 2]]) }
    for c in order {
      let e = ends[c]!.sorted { atan2($0.out.y, $0.out.x) < atan2($1.out.y, $1.out.x) }
      guard e.count > 1 else { continue }
      var left = e.map { _ in [Vec2]() }, right = left
      for i in e.indices {
        let j = (i + 1) % e.count, u = e[i].out, v = e[j].out
        let pu = Vec2(-u.y, u.x) * e[i].half, pv = Vec2(v.y, -v.x) * e[j].half, turn = Geo.cross(u, v)
        func local(_ p: Vec2, _ k: Int) -> Vec2 { [simd_dot(p, e[k].out), Geo.cross(e[k].out, p)] }
        let butt = { left[i] = [local(pu, i)]; right[j] = [local(pv, j)] }
        guard abs(turn) > 0.03 else {
          // In line. Equal thickness meets flush; otherwise the thicker wall shows its own end.
          butt(); continue
        }
        let s = Geo.cross(pv - pu, v) / turn, p = pu + u * s, reach = simd_length(p)
        let inner = simd_dot(p, u) > 0 || simd_dot(p, v) > 0
        if inner, simd_dot(p, u) > e[i].length * 0.9 || simd_dot(p, v) > e[j].length * 0.9 { butt(); continue }
        if reach > 5 * max(e[i].half, e[j].half), !inner {
          // Very sharp corner: cut the spike off square.
          let m = (pu + pv) / 2
          left[i] = [local(pu, i), local(m, i)]; right[j] = [local(pv, j), local(m, j)]
        } else { left[i] = [local(p, i)]; right[j] = [local(p, j)] }
      }
      for i in e.indices {
        // Across is measured to the left of `out`. Leaving the start, side A is on the right.
        let line = right[i] + [.zero] + left[i].reversed()
        if e[i].atStart { shapes[e[i].wall]!.start = line.map { [$0.x, -$0.y] } }
        else { shapes[e[i].wall]!.end = line.reversed().map { [e[i].length - $0.x, $0.y] } }
      }
    }
    return shapes
  }
}

/// Doors and windows, modelled around the opening's bottom centre. x runs along the wall, z towards side B.
enum OpeningModel {
  static func build(_ o: Opening, width w: Float, height h: Float, wall t: Float, angle: Float) -> Model {
    var m = Model()
    let lip: Float = 0.012, casing: Float = 0.065, lining: Float = 0.022
    func surround(sill: Bool) {
      for z in [Float(-1), 1] {
        let z0 = z * (t / 2 - 0.002), z1 = z * (t / 2 + lip), low: Float = sill ? -casing : 0
        m.add("frame", .box([-w / 2 - casing, low, z0], [-w / 2 + 0.006, h + casing, z1]))
        m.add("frame", .box([w / 2 - 0.006, low, z0], [w / 2 + casing, h + casing, z1]))
        m.add("frame", .box([-w / 2 + 0.006, h - 0.006, z0], [w / 2 - 0.006, h + casing, z1]))
        if sill { m.add("frame", .box([-w / 2 - casing - 0.02, -0.03, z0], [w / 2 + casing + 0.02, 0.004, z * (t / 2 + 0.04)], 0.006)) }
        if sill { m.add("frame", .box([-w / 2 - casing, -casing - 0.01, z0], [w / 2 + casing, -0.03, z1])) }
      }
      let z = t / 2
      m.add("frame", .box([-w / 2, 0, -z], [-w / 2 + lining, h, z], 0.001))
      m.add("frame", .box([w / 2 - lining, 0, -z], [w / 2, h, z], 0.001))
      m.add("frame", .box([-w / 2 + lining, h - lining, -z], [w / 2 - lining, h, z], 0.001))
      if sill { m.add("frame", .box([-w / 2 + lining, 0, -z], [w / 2 - lining, lining, z], 0.001)) }
    }
    /// Glazed sash filling x0...x1, y0...y1.
    func sash(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, z: Float, rail: Float) {
      let d: Float = 0.02
      m.add("frame", .box([x0, y0, z - d], [x0 + rail, y1, z + d])); m.add("frame", .box([x1 - rail, y0, z - d], [x1, y1, z + d]))
      m.add("frame", .box([x0 + rail, y0, z - d], [x1 - rail, y0 + rail, z + d])); m.add("frame", .box([x0 + rail, y1 - rail, z - d], [x1 - rail, y1, z + d]))
      m.add("glass", .box([x0 + rail - 0.004, y0 + rail - 0.004, z - 0.003], [x1 - rail + 0.004, y1 - rail + 0.004, z + 0.003], 0))
    }
    let x = w / 2 - lining, top = h - lining
    switch o.kind {
    case .passage: break // plain plastered opening; the wall's own reveals are enough
    case .window:
      surround(sill: true)
      let n = max(1, Int((w / 0.95).rounded(.up)))
      for k in 0..<n {
        let a = mix(-x, x, Float(k) / Float(n)), b = mix(-x, x, Float(k + 1) / Float(n))
        sash(a, b, lining, top, z: 0, rail: 0.04)
        if h > 1.1 { m.add("frame", .box([a + 0.04, lining + (top - lining) * 0.62, -0.013], [b - 0.04, lining + (top - lining) * 0.62 + 0.022, 0.013], 0.002)) }
      }
    case .slidingDoor:
      surround(sill: false)
      let over: Float = 0.03, z: Float = min(0.022, t / 4)
      sash(-x, over, 0.004, top, z: -z, rail: 0.055); sash(-over, x, 0.004, top, z: z, rail: 0.055)
      m.add("frame", .box([-over - 0.075, 0.9, z + 0.02], [-over - 0.06, 1.2, z + 0.045]).moved(0.1, 0, 0))
    case .door:
      surround(sill: false)
      let leafW = 2 * x - 0.006, leafH = top - 0.008, out: Float = o.swing == .b ? 1 : -1, dir: Float = o.hingeAtStart ? 1 : -1
      var leaf = Solid.box([0, 0.006, -0.02], [leafW, leafH, 0.02], 0.003)
      let edge = min(0.11, leafW * 0.18), mid = leafH * 0.43
      for (a, b) in [(Float(0.2), mid - 0.06), (mid + 0.06, leafH - 0.12)] where leafW > 0.35 && b - a > 0.1 {
        for s in [Float(-1), 1] { leaf.append(.box([edge, a, s * 0.018], [leafW - edge, b, s * 0.027], 0.007)) }
      }
      var handle = Solid()
      for s in [Float(-1), 1] {
        handle.append(.cylinder(0.026, y0: 0, y1: 0.01, 14).turned(x: s * .pi / 2).moved(leafW - 0.065, 1, s * 0.019))
        handle.append(.tube([[leafW - 0.065, 1, s * 0.025], [leafW - 0.065, 1, s * 0.062], [leafW - 0.085, 1, s * 0.07], [leafW - 0.185, 1, s * 0.07]], 0.009, 8))
      }
      let place = { (s: Solid) -> Solid in
        (dir < 0 ? s.mirrored : s).turned(y: -out * dir * angle).moved(-dir * x, 0, out * max(0, t / 2 - 0.02))
      }
      m.add("leaf", place(leaf)); m.add("frame", place(handle))
    case .frenchDoor:
      // A pair of glazed doors, each with two by four panes.
      surround(sill: false)
      let leafW = x - 0.004, leafH = top - 0.008, out: Float = o.swing == .b ? 1 : -1, d: Float = 0.02
      let stile = min(0.1, leafW * 0.2), low: Float = min(0.24, leafH * 0.14), bar: Float = 0.022
      let x0 = stile, x1 = leafW - stile, y0 = low, y1 = leafH - stile
      var leaf = Solid.box([0, 0.006, -d], [x0, leafH, d], 0.003)
      leaf.append(.box([x1, 0.006, -d], [leafW, leafH, d], 0.003))
      leaf.append(.box([x0, 0.006, -d], [x1, y0, d], 0.003)); leaf.append(.box([x0, y1, -d], [x1, leafH, d], 0.003))
      for s in [Float(-1), 1] {
        let a = min(s * 0.003, s * 0.014), b = max(s * 0.003, s * 0.014), c = (x0 + x1) / 2
        leaf.append(.box([c - bar / 2, y0, a], [c + bar / 2, y1, b], 0))
        for k in 1...3 { let y = mix(y0, y1, Float(k) / 4); leaf.append(.box([x0, y - bar / 2, a], [x1, y + bar / 2, b], 0)) }
      }
      let glass = Solid.box([x0 - 0.004, y0 - 0.004, -0.003], [x1 + 0.004, y1 + 0.004, 0.003], 0)
      var handle = Solid()
      for s in [Float(-1), 1] {
        handle.append(.cylinder(0.024, y0: 0, y1: 0.01, 14).turned(x: s * .pi / 2).moved(leafW - stile / 2, 1, s * 0.019))
        handle.append(.tube([[leafW - stile / 2, 1, s * 0.025], [leafW - stile / 2, 1, s * 0.06], [leafW - stile / 2 - 0.02, 1, s * 0.068], [leafW - stile / 2 - 0.11, 1, s * 0.068]], 0.008, 8))
      }
      for dir in [Float(1), -1] {
        let place = { (s: Solid) -> Solid in (dir < 0 ? s.mirrored : s).turned(y: -out * dir * angle).moved(-dir * x, 0, out * max(0, t / 2 - 0.02)) }
        m.add("leaf", place(leaf)); m.add("glass", place(glass)); m.add("frame", place(handle))
      }
    }
    return m
  }
}
