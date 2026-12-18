import RealityKit
import SpikeCore
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let env = try await EnvironmentResource(equirectangular: studioEquirect()); let s = try await SpikeScene()
let o = try Offscreen(width: 1600, height: 1000, environment: env); o.renderer.entities.append(s.root); let cam = Entity(); o.renderer.entities.append(cam); o.renderer.activeCamera = cam
@MainActor func shot(_ n: String) async throws { for _ in 0..<4 { try await o.frame() }; try savePNG(o.texture, out.appending(path: n)) }
// hull whose bottom sits 4 mm ABOVE the floor, so the floor no longer hides it
s.outline.isEnabled = true; s.outline.model!.mesh = .generateBox(width: 1.86, height: 0.446, depth: 0.91, cornerRadius: 0.06); s.outline.position.y = 0.017
s.walls[2].components.set(OpacityComponent(opacity: 0.15)); s.walls[3].components.set(OpacityComponent(opacity: 0.15))
var oc = OrbitCamera(); oc.apply(to: cam); try await shot("q1-outline-fixed.png")
// do faded / disabled walls still cast sun shadows?
for w in [0, 1] { s.walls[w].components.set(OpacityComponent(opacity: 0.15)) }; try await shot("q2-faded-sun-walls.png")
for w in 0..<4 { s.walls[w].components.remove(OpacityComponent.self) }; s.outline.isEnabled = false
// eye level, ceiling on, warm lamp with shadow
let ceil = ModelEntity(mesh: .generateBox(width: 5.24, height: 0.1, depth: 4.24), materials: [SpikeScene.pbr(.white)]); ceil.position = [0, 2.65, 0]; s.root.addChild(ceil)
var e = OrbitCamera(); e.target = [-0.4, 1.0, -0.8]; e.distance = 2.9; e.yaw = 0.5; e.pitch = 0.12; e.fovY = 60; e.apply(to: cam); try await shot("q3-eye-level-ibl1.png")
o.renderer.lighting.intensityExponent = -1.2
let lamp = SpotLight(); lamp.light.intensity = 12000; lamp.light.color = NSColor(srgbRed: 1, green: 0.85, blue: 0.65, alpha: 1); lamp.light.outerAngleInDegrees = 75; lamp.light.innerAngleInDegrees = 30; lamp.light.attenuationRadius = 6; lamp.shadow = .init()
lamp.look(at: [0.2, 0, 0], from: [0.2, 2.5, 0.01], relativeTo: nil); s.root.addChild(lamp); try await shot("q4-eye-level-lamp.png")
