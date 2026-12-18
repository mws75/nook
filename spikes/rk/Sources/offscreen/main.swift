import RealityKit
import SpikeCore
import SwiftUI
let out = URL(fileURLWithPath: CommandLine.arguments[1])
func log(_ s: String) { print(s); fflush(stdout) }
let env = try await EnvironmentResource(equirectangular: studioEquirect())
log("environment from CGImage ok")
let s = try await SpikeScene()
let W = 1600, H = 1000, size = CGSize(width: W, height: H)
let o = try Offscreen(width: W, height: H, environment: env)
o.renderer.entities.append(s.root)
let cam = Entity(); o.renderer.entities.append(cam); o.renderer.activeCamera = cam
var oc = OrbitCamera(); oc.apply(to: cam)
for _ in 0..<5 { try await o.frame() }
try savePNG(o.texture, out.appending(path: "1-solid.png"))
// cutaway: fade walls between camera and room
s.walls[2].components.set(OpacityComponent(opacity: 0.15)); s.walls[3].components.set(OpacityComponent(opacity: 0.15))
for _ in 0..<3 { try await o.frame() }
try savePNG(o.texture, out.appending(path: "2-cutaway.png"))
// hit tests with no window
log("root.scene nil? \(s.root.scene == nil)")
@MainActor func cast(_ a: SIMD3<Float>, _ d: SIMD3<Float>) -> [String] { (s.root.scene?.raycast(origin: a, direction: d, length: 50) ?? []).map { "\($0.entity.name)@\($0.position)" } }
log("ray through window hole: \(cast([-1.15, 1.5, 5], [0,0,-1]))")
log("ray at solid north wall: \(cast([0.3, 1.5, 5], [0,0,-1]))")
// ray maths vs pixels: project sofa centre by brute inverse, hit it via our ray
let r = oc.ray(at: CGPoint(x: W/2, y: H/2), in: size); log("centre ray hits: \(cast(r.origin, r.direction))")
// runtime recolour + outline
for e in [s.sofa, s.sofa.children.first as! ModelEntity] { var m = e.model!.materials[0] as! PhysicallyBasedMaterial; m.baseColor.tint = NSColor(srgbRed: 0.8, green: 0.35, blue: 0.3, alpha: 1); e.model!.materials = [m] }
s.outline.isEnabled = true
// extruded SwiftUI Path wall with hole
var p = Path(CGRect(x: 0, y: 0, width: 1.2, height: 1)); p.addEllipse(in: CGRect(x: 0.35, y: 0.25, width: 0.5, height: 0.5))
var eo = MeshResource.ShapeExtrusionOptions(); eo.extrusionMethod = .linear(depth: 0.1)
let ext = try await MeshResource(extruding: p, extrusionOptions: eo); log("extruded path bounds \(ext.bounds.min) \(ext.bounds.max)")
let ee = ModelEntity(mesh: ext, materials: [SpikeScene.pbr(.systemBlue)]); ee.position = [1.2, 0.5, 1.2]; s.root.addChild(ee)
for _ in 0..<3 { try await o.frame() }
try savePNG(o.texture, out.appending(path: "3-recolor-outline-extrude.png"))
// ortho top view
oc.isOrtho = true; oc.pitch = .pi/2; oc.yaw = 0; oc.target = .zero; oc.distance = 10; oc.orthoHeight = 5; oc.apply(to: cam)
for _ in 0..<3 { try await o.frame() }
try savePNG(o.texture, out.appending(path: "4-ortho-top.png"))
let f = oc.floorPoint(at: CGPoint(x: 800, y: 500), in: size)!; log("ortho centre floor point \(f)")
let rr = oc.ray(at: CGPoint(x: 800 - 0.6*200, y: 500 - 0.6*200), in: size); log("ortho ray over sofa hits: \(cast(rr.origin, rr.direction))")
// 4K snapshot timing
let t0 = ContinuousClock.now
do { let big = try Offscreen(width: 3840, height: 2160, environment: env); s.root.removeFromParent(); big.renderer.entities.append(s.root); let c2 = Entity(); OrbitCamera().apply(to: c2); big.renderer.entities.append(c2); big.renderer.activeCamera = c2
  for _ in 0..<3 { try await big.frame() }; try savePNG(big.texture, out.appending(path: "5-4k.png")) }
log("4K snapshot incl. renderer setup + PNG: \(ContinuousClock.now - t0)")
// USDZ round trip
for ext in ["usdz", "usdc", "usda", "reality"] {
  let u = out.appending(path: "room.\(ext)"); try? FileManager.default.removeItem(at: u)
  do { try await s.root.write(to: u); let back = try await Entity(contentsOf: u); log("\(ext) write+load ok bytes=\((try? Data(contentsOf: u).count) ?? -1) bounds=\(back.visualBounds(relativeTo: nil).extents)") } catch { log("\(ext) FAILED \(error)") }
}
log("PhotogrammetrySession.isSupported = \(PhotogrammetrySession.isSupported)")
