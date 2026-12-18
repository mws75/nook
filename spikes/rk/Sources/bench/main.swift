import RealityKit
import SceneKit
import SpikeCore
import SwiftUI
import ModelIO
import SceneKit.ModelIO
@MainActor func log(_ s: String) { print(s); fflush(stdout) }
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let W = 2560, H = 1600
let env = try await EnvironmentResource(equirectangular: studioEquirect())
@MainActor func stats(_ t: [Double]) -> String { let s = t.sorted(); return String(format: "median %.2f ms  p95 %.2f ms", s[s.count/2]*1000, s[Int(Double(s.count)*0.95)]*1000) }
@MainActor func rk(_ label: String, _ build: (Entity) throws -> Void) async throws {
  let s = try await SpikeScene(); try build(s.root)
  let o = try Offscreen(width: W, height: H, environment: env); o.renderer.entities.append(s.root)
  let cam = Entity(); var oc = OrbitCamera(); oc.distance = 9; oc.apply(to: cam); o.renderer.entities.append(cam); o.renderer.activeCamera = cam
  var ts: [Double] = []
  for i in 0..<150 { oc.yaw += 0.01; oc.apply(to: cam); let a = CACurrentMediaTime(); try await o.frame(); if i >= 30 { ts.append(CACurrentMediaTime() - a) } }
  log("RealityKit \(label): \(stats(ts))"); if label.contains("instanced") || label.hasPrefix("3000") { try savePNG(o.texture, out.appending(path: "bench-\(label.replacingOccurrences(of: " ", with: "_")).png")) }
}
@MainActor func pos(_ i: Int) -> SIMD3<Float> { [Float(i % 25) * 0.19 - 2.3, 0.1 + 0.2 * Float(i / 400), Float((i/25) % 16) * 0.24 - 1.8] }
@MainActor func mat(_ i: Int) -> PhysicallyBasedMaterial { SpikeScene.pbr(NSColor(hue: CGFloat(i % 50)/50, saturation: 0.5, brightness: 0.8, alpha: 1)) }
let lowG = WallGeometry(length: 0.12, height: 0.12, thickness: 0.12, holes: []); let low = try lowG.mesh()
func tris(_ m: MeshResource) -> Int { m.contents.models.reduce(0) { $0 + $1.parts.reduce(0) { $0 + ($1.triangleIndices?.count ?? 0)/3 } } }
let round = MeshResource.generateBox(size: 0.12, cornerRadius: 0.02), plain = MeshResource.generateBox(size: 0.12)
log("triangles: custom \(tris(low)), generateBox \(tris(plain)), generateBox(cornerRadius) \(tris(round)), sphere \(tris(.generateSphere(radius: 0.1)))")
try await rk("base room") { _ in }
for (nm, m) in [("12-tri", low), ("rounded", round)] { for n in [300, 1000, 3000] {
  try await rk("\(n) \(nm) entities, 50 tints") { r in let ms = (0..<50).map(mat); for i in 0..<n { let e = ModelEntity(mesh: m, materials: [ms[i % 50]]); e.position = pos(i); r.addChild(e) } } } }
for (nm, m) in [("12-tri", low), ("rounded", round)] { for v in ["replace", "replace-part0"] {
try await rk("\(nm) instanced 3000 \(v)") { r in
  let d = try LowLevelInstanceData(instanceCount: 3000); d.replaceMutableTransforms { b in for i in 0..<3000 { b[i] = Transform(translation: pos(i)).matrix } }
  let e = ModelEntity(mesh: m, materials: [mat(7)])
  if v == "replace" { e.components.set(try MeshInstancesComponent(mesh: m, instances: d)) }
  else { var c = MeshInstancesComponent(); c[partIndex: 0] = .init(data: d, bounds: BoundingBox(min: [-3,0,-3], max: [3,3,3])); e.components.set(c) }
  r.addChild(e) } } }
// SceneKit comparison, similar settings
@MainActor func sk(_ n: Int) throws {
  let dev = MTLCreateSystemDefaultDevice()!, q = dev.makeCommandQueue()!, r = SCNRenderer(device: dev), sc = SCNScene(); r.scene = sc
  sc.lightingEnvironment.contents = studioEquirect()
  let fl = SCNNode(geometry: SCNBox(width: 5, height: 0.02, length: 4, chamferRadius: 0)); fl.geometry!.firstMaterial!.lightingModel = .physicallyBased; sc.rootNode.addChildNode(fl)
  let g = SCNGeometry(sources: [SCNGeometrySource(vertices: lowG.positions.map { SCNVector3($0.x, $0.y, $0.z) }), SCNGeometrySource(normals: lowG.normals.map { SCNVector3($0.x, $0.y, $0.z) })], elements: [SCNGeometryElement(indices: lowG.indices, primitiveType: .triangles)])
  let gs = (0..<50).map { i -> SCNGeometry in let c = g.copy() as! SCNGeometry; let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = NSColor(hue: CGFloat(i)/50, saturation: 0.5, brightness: 0.8, alpha: 1); c.materials = [m]; return c }
  for i in 0..<n { let e = SCNNode(geometry: gs[i % 50]); e.simdPosition = pos(i); sc.rootNode.addChildNode(e) }
  let l = SCNNode(); l.light = SCNLight(); l.light!.type = .directional; l.light!.castsShadow = true; l.simdPosition = [-4,6,-5]; l.simdLook(at: .zero); sc.rootNode.addChildNode(l)
  let cam = SCNNode(); cam.camera = SCNCamera(); sc.rootNode.addChildNode(cam); r.pointOfView = cam; var oc = OrbitCamera(); oc.distance = 9
  func tx(_ f: MTLPixelFormat, _ s: Int) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false); d.usage = .renderTarget; d.storageMode = .private; if s > 1 { d.textureType = .type2DMultisample; d.sampleCount = s }; return dev.makeTexture(descriptor: d)! }
  let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: W, height: H, mipmapped: false); cd.usage = .renderTarget; cd.storageMode = .shared; let c = dev.makeTexture(descriptor: cd)!, ms = tx(.bgra8Unorm_srgb, 4), dp = tx(.depth32Float, 4); var ts: [Double] = []
  for i in 0..<150 { oc.yaw += 0.01; cam.simdPosition = oc.position; cam.simdOrientation = oc.rotation; let a = CACurrentMediaTime(); let cb = q.makeCommandBuffer()!; let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = ms; p.colorAttachments[0].resolveTexture = c; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .multisampleResolve; p.depthAttachment.texture = dp; p.depthAttachment.loadAction = .clear
    r.render(atTime: Double(i)/60, viewport: CGRect(x: 0, y: 0, width: W, height: H), commandBuffer: cb, passDescriptor: p); cb.commit(); cb.waitUntilCompleted(); if i >= 30 { ts.append(CACurrentMediaTime() - a) } }
  try savePNG(c, out.appending(path: "bench-scenekit-\(n).png"))
  log("SceneKit 12-tri \(n) nodes, 50 tints (no walls): \(stats(ts))")
}
for n in [300, 1000, 3000] { try sk(n) }

if CommandLine.arguments.contains("--noexport") { exit(0) }
// ---- export / import
log("MDLAsset canExport usdz=\(MDLAsset.canExportFileExtension("usdz")) usdc=\(MDLAsset.canExportFileExtension("usdc")) usda=\(MDLAsset.canExportFileExtension("usda")) obj=\(MDLAsset.canExportFileExtension("obj")); canImport obj=\(MDLAsset.canImportFileExtension("obj")) glb=\(MDLAsset.canImportFileExtension("glb")) fbx=\(MDLAsset.canImportFileExtension("fbx"))")
let g = WallGeometry(length: 4, height: 2.6, thickness: 0.12, holes: [Hole(x: 1, y: 0.9, w: 1.5, h: 1.2)])
let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: g.positions.map { SCNVector3($0.x, $0.y, $0.z) }), SCNGeometrySource(normals: g.normals.map { SCNVector3($0.x, $0.y, $0.z) }), SCNGeometrySource(textureCoordinates: g.uvs.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })], elements: [SCNGeometryElement(indices: g.indices, primitiveType: .triangles)])
let sm = SCNMaterial(); sm.lightingModel = .physicallyBased; sm.diffuse.contents = woodImage(); geo.materials = [sm]
let sc = SCNScene(); let n = SCNNode(geometry: geo); n.name = "wall"; sc.rootNode.addChildNode(n)
@MainActor func tryLoad(_ u: URL, _ how: String) async { do { let e = try await Entity(contentsOf: u); let b = e.visualBounds(relativeTo: nil).extents; log("\(how): RealityKit loads it, extents \(b), \((try? Data(contentsOf: u).count) ?? 0) bytes, magic \(String(decoding: (try? Data(contentsOf: u).prefix(4)) ?? Data(), as: UTF8.self))") } catch { log("\(how): LOAD FAILED \(error)") } }
let u1 = out.appending(path: "scnkit-wall.usdz"); log("SCNScene.write usdz -> \(sc.write(to: u1, options: nil, delegate: nil, progressHandler: nil))"); await tryLoad(u1, "SceneKit-written USDZ")
let asset = MDLAsset(scnScene: sc); let u2 = out.appending(path: "mdl-wall.usdc"); do { try asset.export(to: u2); await tryLoad(u2, "ModelIO-written USDC") } catch { log("mdl usdc \(error)") }
var objText = "mtllib a.mtl\nusemtl red\n"
for p in g.positions { objText += "v \(p.x) \(p.y) \(p.z)\n" }
for p in g.normals { objText += "vn \(p.x) \(p.y) \(p.z)\n" }
for k in stride(from: 0, to: g.indices.count, by: 3) { let (a, b, c) = (g.indices[k]+1, g.indices[k+1]+1, g.indices[k+2]+1); objText += "f \(a)//\(a) \(b)//\(b) \(c)//\(c)\n" }
let u3 = out.appending(path: "hand.obj"); try objText.write(to: u3, atomically: true, encoding: .utf8); try "newmtl red\nKd 0.8 0.1 0.1\n".write(to: out.appending(path: "a.mtl"), atomically: true, encoding: .utf8)
await tryLoad(u3, "OBJ direct")
do { let back = MDLAsset(url: u3); log("OBJ in ModelIO bounds \(back.boundingBox.maxBounds - back.boundingBox.minBounds)"); let so = SCNScene(mdlAsset: back); let u4 = out.appending(path: "obj-to.usdz"); log("obj->scn->usdz \(so.write(to: u4, options: nil, delegate: nil, progressHandler: nil))"); await tryLoad(u4, "OBJ -> ModelIO -> SceneKit -> USDZ") }
// hand-written USDA
let f3 = { (v: SIMD3<Float>) in "(\(v.x),\(v.y),\(v.z))" }
let usda = """
#usda 1.0
(
  defaultPrim = "Room"
  metersPerUnit = 1
  upAxis = "Y"
)
def Xform "Room" {
  def Mesh "Wall" ( prepend apiSchemas = ["MaterialBindingAPI"] ) {
    int[] faceVertexCounts = [\(Array(repeating: "3", count: g.indices.count/3).joined(separator: ","))]
    int[] faceVertexIndices = [\(g.indices.map(String.init).joined(separator: ","))]
    point3f[] points = [\(g.positions.map(f3).joined(separator: ","))]
    normal3f[] normals = [\(g.normals.map(f3).joined(separator: ","))] ( interpolation = "vertex" )
    uniform token subdivisionScheme = "none"
    rel material:binding = </Room/Paint>
  }
  def Material "Paint" { token outputs:surface.connect = </Room/Paint/S.outputs:surface>
    def Shader "S" { uniform token info:id = "UsdPreviewSurface"
      color3f inputs:diffuseColor = (0.8, 0.3, 0.2)
      float inputs:roughness = 0.9
      token outputs:surface
    }
  }
}
"""
let u5 = out.appending(path: "hand.usda"); try usda.write(to: u5, atomically: true, encoding: .utf8); await tryLoad(u5, "Hand-written USDA")
// Path hole variants: area check through triangle normals facing +z
for (nm, p) in [("addEllipse", { () -> Path in var p = Path(CGRect(x: 0, y: 0, width: 2, height: 1)); p.addRect(CGRect(x: 0.5, y: 0.25, width: 1, height: 0.5)); return p }()), ("subtracting", Path(CGRect(x: 0, y: 0, width: 2, height: 1)).subtracting(Path(CGRect(x: 0.5, y: 0.25, width: 1, height: 0.5)))), ("eoFill-normalized", { () -> Path in var p = Path(CGRect(x: 0, y: 0, width: 2, height: 1)); p.addRect(CGRect(x: 0.5, y: 0.25, width: 1, height: 0.5)); return p.normalized(eoFill: true) }())] {
  var o = MeshResource.ShapeExtrusionOptions(); o.extrusionMethod = .linear(depth: 0.1); let m = try await MeshResource(extruding: p, extrusionOptions: o); var area: Float = 0
  for model in m.contents.models { for part in model.parts { let ps = part.positions.elements, ix = part.triangleIndices!.elements; for t in stride(from: 0, to: ix.count, by: 3) { let c = cross(ps[Int(ix[t+1])] - ps[Int(ix[t])], ps[Int(ix[t+2])] - ps[Int(ix[t])]); if c.z > 0 && abs(c.x) + abs(c.y) < 1e-5 { area += c.z / 2 } } } }
  log("Path \(nm): front area \(area) (solid=2.0, with hole=1.5)") }
