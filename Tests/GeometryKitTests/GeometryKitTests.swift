import DesignCore
import Foundation
import simd
import Testing
@testable import GeometryKit

func area(_ m: MeshPart) -> Double {
  stride(from: 0, to: m.indices.count, by: 3).reduce(0) { $0 + Double(simd_length(cross(m, $1))) / 2 }
}
func cross(_ m: MeshPart, _ t: Int) -> SIMD3<Float> {
  let (a, b, c) = (m.positions[Int(m.indices[t])], m.positions[Int(m.indices[t + 1])], m.positions[Int(m.indices[t + 2])])
  return simd_cross(b - a, c - a)
}
func volume(_ parts: [MeshPart]) -> Double {
  parts.reduce(0) { v, m in v + stride(from: 0, to: m.indices.count, by: 3).reduce(0.0) {
    let (a, b, c) = (m.positions[Int(m.indices[$1])], m.positions[Int(m.indices[$1 + 1])], m.positions[Int(m.indices[$1 + 2])])
    return $0 + Double(simd_dot(a, simd_cross(b, c))) / 6
  } }
}
/// Vertex counts match, values are finite, normals are unit length and agree with the winding.
func problems(_ m: MeshPart) -> [String] {
  var e: [String] = []
  if m.positions.count != m.normals.count || m.positions.count != m.uvs.count { e.append("counts") }
  if m.indices.isEmpty || m.indices.count % 3 != 0 || m.indices.contains(where: { $0 >= m.positions.count }) { e.append("indices") }
  if m.positions.contains(where: { !$0.x.isFinite || !$0.y.isFinite || !$0.z.isFinite }) || m.uvs.contains(where: { !$0.x.isFinite || !$0.y.isFinite }) { e.append("not finite") }
  if m.normals.contains(where: { abs(simd_length($0) - 1) > 0.01 }) { e.append("normal length") }
  if !e.isEmpty { return e }
  var wrong = 0
  for t in stride(from: 0, to: m.indices.count, by: 3) {
    let x = cross(m, t), l = simd_length(x)
    guard l > 1e-9 else { continue }
    for k in 0..<3 where simd_dot(x / l, m.normals[Int(m.indices[t + k])]) <= 0 { wrong += 1 }
  }
  if wrong > 0 { e.append("\(wrong) corners face inward") }
  return e
}
/// Every edge is shared by exactly two triangles running opposite ways.
func openEdges(_ parts: [MeshPart]) -> Int {
  var edges: [[SIMD3<Int>]: Int] = [:]
  func key(_ p: SIMD3<Float>) -> SIMD3<Int> { [Int((p.x * 1e4).rounded()), Int((p.y * 1e4).rounded()), Int((p.z * 1e4).rounded())] }
  for m in parts { for t in stride(from: 0, to: m.indices.count, by: 3) { for k in 0..<3 {
    let a = key(m.positions[Int(m.indices[t + k])]), b = key(m.positions[Int(m.indices[t + (k + 1) % 3])])
    edges[[a, b], default: 0] += 1; edges[[b, a], default: 0] -= 1
  } } }
  return edges.values.filter { $0 != 0 }.count
}

func near(_ a: Double, _ b: Double, _ e: Double = 1e-3) -> Bool { abs(a - b) < e }

struct Sketch {
  var plan = FloorPlan()
  mutating func wall(_ a: Vec2, _ b: Vec2, _ t: Double = 0.12, _ h: Double = 2.6) -> UUID {
    func corner(_ p: Vec2) -> UUID {
      if let c = plan.corners.first(where: { simd_distance($0.position, p) < 1e-6 }) { return c.id }
      let c = Corner(p); plan.corners.append(c); return c.id
    }
    let w = Wall(start: corner(a), end: corner(b), thickness: t, height: h); plan.walls.append(w); return w.id
  }
  mutating func loop(_ p: [Vec2], _ t: Double = 0.12) { for i in p.indices { _ = wall(p[i], p[(i + 1) % p.count], t) } }
}
private func shell(_ w: WallMesh) -> [MeshPart] { w.parts.filter { ["a", "b", "edge"].contains($0.channel) } }
private func part(_ w: WallMesh, _ c: String) -> MeshPart { w.parts.first { $0.channel == c } ?? MeshPart(channel: c) }

@Suite struct Walls {
  @Test func roomCornersAreMitred() {
    var s = Sketch(); s.loop([[0, 0], [4, 0], [4, 3], [0, 3]])
    let w = PlanMesher.walls(s.plan)
    #expect(w.count == 4)
    for m in w { #expect(openEdges(shell(m)) == 0); for p in m.parts { #expect(problems(p) == []) } }
    // The walls together are the outer box minus the inner box, so nothing overlaps and nothing is missing.
    let total: Double = w.map { volume(shell($0)) }.reduce(0, +), want: Double = (4.12 * 3.12 - 3.88 * 2.88) * 2.6
    #expect(abs(total - want) < 1e-3)
    // Top wall runs +x, so side A faces -y, which is outdoors.
    #expect(near(area(part(w[0], "a")), 4.12 * 2.6)); #expect(near(area(part(w[0], "b")), 3.88 * 2.6))
    #expect(part(w[0], "a").normals.allSatisfy { $0.z == -1 })
  }
  @Test(arguments: [15.0, 30, 45, 90, 120, 179, 180, 200, 270, 330]) func anyAngle(_ degrees: Double) {
    var s = Sketch(); let a = degrees * .pi / 180
    _ = s.wall([0, 0], [3, 0]); _ = s.wall([0, 0], Vec2(cos(a), sin(a)) * 3)
    let w = PlanMesher.walls(s.plan)
    for m in w { #expect(openEdges(shell(m)) == 0); for p in m.parts { #expect(problems(p) == []) }; #expect(volume(shell(m)) > 0.5) }
    let reach = w.flatMap { shell($0).flatMap(\.positions) }.map { Double(simd_length(SIMD2($0.x, $0.z))) }.max()!
    #expect(reach < 3.1)
  }
  @Test func junctions() {
    var s = Sketch()
    _ = s.wall([0, 0], [2, 0]); _ = s.wall([2, 0], [5, 0]); _ = s.wall([2, 0], [2, 3], 0.2); _ = s.wall([5, 0], [5, -2], 0.3, 2)
    let w = PlanMesher.walls(s.plan)
    for m in w { #expect(openEdges(shell(m)) == 0) }
    let total = w.prefix(3).reduce(0) { $0 + volume(shell($1)) }
    // T: run of 0.12 thickness from 0 to the mitre at 5, plus the 0.2 stem below it.
    #expect(near(total, (5 * 0.12 + (3 - 0.06) * 0.2) * 2.6, 2e-3))
  }
  @Test(arguments: [(0.0, 2.03, 0.81, Opening.Kind.door), (0.9, 1.2, 1.2, .window), (0, 2.03, 1.6, .slidingDoor), (0, 2.03, 1.52, .frenchDoor), (0, 2.1, 1, .passage)])
  func openingsAreCut(_ sill: Double, _ high: Double, _ wide: Double, _ kind: Opening.Kind) {
    var s = Sketch(); let id = s.wall([0, 0], [0, 5])
    s.plan.openings = [Opening(wall: id, kind: kind, offset: 2, width: wide, height: high, sill: sill), Opening(wall: id, kind: .window, offset: 4)]
    let w = PlanMesher.walls(s.plan)[0], gone = wide * high + 1.2 * 1.2
    let left: Double = 5 * 2.6 - gone
    #expect(near(area(part(w, "a")), left)); #expect(near(area(part(w, "b")), left))
    #expect(openEdges(shell(w)) == 0)
    #expect(w.parts.contains { $0.channel == "leaf" } == (kind == .door || kind == .frenchDoor) && w.parts.contains { $0.channel == "glass" })
    for p in w.parts { #expect(problems(p) == [], "\(p.channel)") }
    let y = sill + 0.5
    #expect(!w.solids.contains { (b: LocalBox) -> Bool in b.min.x < 2 && b.max.x > 2 && b.min.y < y && b.max.y > y })
    let picked: Double = w.solids.map { ($0.max.x - $0.min.x) * ($0.max.y - $0.min.y) }.reduce(0, +)
    #expect(near(picked, left))
    let low = PlanMesher.walls(s.plan, height: 0.3)[0]
    #expect(low.parts.flatMap(\.positions).allSatisfy { $0.y <= 0.3001 } && openEdges(shell(low)) == 0)
    #expect(!low.parts.contains { ["frame", "leaf", "glass"].contains($0.channel) })
  }
  @Test func doorSwingsTheRightWay() {
    for hinge in [true, false] { for swing in WallSide.allCases {
      var s = Sketch(); let id = s.wall([0, 0], [4, 0])
      s.plan.openings = [Opening(wall: id, kind: .door, offset: 2, hingeAtStart: hinge, swing: swing)]
      let leaf = part(PlanMesher.walls(s.plan)[0], "leaf").positions
      let tip = leaf.max { abs($0.z) < abs($1.z) }!
      #expect((tip.z < 0) == (swing == .a) && abs(tip.z) > 0.6 && (tip.x < 2) == hinge)
    } }
  }
  @Test func frenchDoorsAreAPairThatOpensOneWay() {
    for swing in WallSide.allCases {
      var s = Sketch(); let id = s.wall([0, 0], [4, 0])
      s.plan.openings = [Opening(wall: id, kind: .frenchDoor, offset: 2, swing: swing)]
      let leaf = part(PlanMesher.walls(s.plan)[0], "leaf").positions, open = leaf.filter { abs($0.z) > 0.3 }
      #expect(open.allSatisfy { ($0.z < 0) == (swing == .a) } && open.contains { $0.x < 2 } && open.contains { $0.x > 2 })
      #expect(leaf.allSatisfy { abs($0.z) < 0.9 })
    }
  }
  @Test func awkwardOpeningsStayClosed() {
    var s = Sketch(); s.loop([[0, 0], [2, 0], [2, 2], [0, 2]])
    let w = s.plan.walls[0].id
    s.plan.openings = [Opening(wall: w, kind: .door, offset: 0.1), Opening(wall: w, kind: .window, offset: 0.4, width: 1), Opening(wall: w, kind: .passage, offset: 9, width: 1), Opening(wall: w, kind: .window, offset: 1.5, width: 0.6, height: 3)]
    for m in PlanMesher.walls(s.plan) { #expect(openEdges(shell(m)) == 0); for p in m.parts { #expect(problems(p) == []) } }
  }
}

@Suite struct Floors {
  static let shapes: [[Vec2]] = [
    [[0, 0], [4, 0], [4, 3], [0, 3]],
    [[0, 0], [5, 0], [5, 2], [2, 2], [2, 4], [0, 4]],
    [[0, 0], [5, 0], [5, 4], [4, 4], [4, 1], [1, 1], [1, 4], [0, 4]],
    [[0, 0], [2, 0], [4, 0], [4, 3], [2, 3], [0, 3]],
    [[0, 0], [2, 1], [4, 0], [3, 2], [4, 4], [2, 3], [0, 4], [1, 2]],
    [[0, 0], [6, 0], [6, 1], [2, 1], [2, 3], [5, 3], [5, 2], [6, 2], [6, 4], [0, 4]],
  ]
  @Test(arguments: shapes) func coversExactly(_ p: [Vec2]) {
    for q in [p, Array(p.reversed()), p.map { Geo.rotate($0, 0.7) }] {
      let m = PlanMesher.floor(q)
      #expect(abs(area(m) - abs(Geo.signedArea(p))) < 1e-4 && problems(m) == [] && m.normals.allSatisfy { $0.y == 1 })
    }
  }
  @Test func badPolygonsDoNotHang() {
    #expect(PlanMesher.floor([[0, 0], [1, 0]]).indices.isEmpty)
    _ = PlanMesher.floor([[0, 0], [2, 2], [2, 0], [0, 2]]); _ = PlanMesher.floor([[0, 0], [1, 0], [2, 0], [3, 0]]); _ = PlanMesher.floor([[0, 0], [0, 0], [1, 0], [1, 0], [1, 1]])
  }
}

@Suite struct Primitives {
  private func part(_ s: Solid) -> MeshPart { var m = Model(); m.add("x", s); return m.parts[0] }
  @Test func solidsAreClosedAndFaceOut() {
    // Expected volumes are worked out by hand; the pillow's is the numerical integral of its thickness formula.
    let list: [(String, Solid, Double)] = [
      ("box", .box([0, 0, 0], [1, 2, 3], 0.01), 6), ("sharp", .box([0, 0, 0], [1, 2, 3], 0), 6), ("soft", .soft([0, 0, 0], [1, 1, 1], r: 0.1), 0.97),
      ("puffed", .soft([0, 0, 0], [1, 0.3, 1], r: 0.08, puff: [0, 0.05, 0]), 0.24), ("cylinder", .cylinder(0.5, y0: 0, y1: 1, 48), .pi / 4), ("ball", .ball([1, 1, 1], 32), 4.1),
      ("slab", .slab(Solid.roundRect(2, 1, r: 0.2, 8), y0: 0, y1: 0.5), 0.98), ("plate", .plate(Solid.roundRect(2, 1, r: 0.2), z0: 0, z1: 0.5), 0.98),
      ("tube", .tube([[0, 0, 0], [0, 1, 0], [0.5, 1.5, 0], [1, 1.5, 0.5]], 0.1, 16), 0.07), ("pillow", .pillow(w: 1, h: 1, d: 0.3), 0.1771),
      ("L", .slab([[0, 0], [0, 2], [1, 2], [1, 1], [2, 1], [2, 0]], y0: 0, y1: 1, bevel: 0), 3),
    ]
    for (name, s, v) in list {
      let m = part(s), got = volume([m])
      #expect(problems(m) == [], "\(name)"); #expect(abs(got - v) < 0.1 * v, "\(name) volume \(got)")
      #expect(openEdges([m]) == 0, "\(name)")
    }
    #expect(Solid.box([0, 0, 0], [1, 1, 1]).i.count / 3 == 44)
    let b = Solid.soft([0, 0, 0], [1, 0.3, 1], r: 0.08, puff: [0, 0.05, 0]).bounds
    #expect(simd_distance(b.lo, .zero) < 1e-3 && simd_distance(b.hi, [1, 0.3, 1]) < 1e-3)
    #expect(problems(part(Solid.box([0, 0, 0], [1, 2, 3]).mirrored)) == [])
  }
}
