import Testing
import RealityKit
@testable import SpikeCore
@Test func wallAreaExcludesHole() {
  let g = WallGeometry(length: 4, height: 2.5, thickness: 0.1, holes: [Hole(x: 1, y: 1, w: 1, h: 1)]); var a: Float = 0
  for k in stride(from: 0, to: g.indices.count, by: 3) { let p = (0..<3).map { g.positions[Int(g.indices[k+$0])] }; let c = cross(p[1]-p[0], p[2]-p[0]); #expect(dot(c, g.normals[Int(g.indices[k])]) > 0); if c.z > 0 { a += c.z/2 } }
  #expect(abs(a - 9) < 1e-3) }
@MainActor @Test func renderAndPickHeadless() async throws {
  let s = try await SpikeScene(); let o = try Offscreen(width: 320, height: 200, environment: nil); o.renderer.entities.append(s.root); let c = Entity(); let oc = OrbitCamera(); oc.apply(to: c); o.renderer.entities.append(c); o.renderer.activeCamera = c
  for _ in 0..<2 { try await o.frame() }
  let r = oc.ray(at: .init(x: 160, y: 100), in: .init(width: 320, height: 200)); #expect(s.root.scene!.raycast(origin: r.origin, direction: r.direction).contains { $0.entity.name == "sofa" }) }
