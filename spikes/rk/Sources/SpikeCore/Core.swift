import RealityKit
import SwiftUI
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public struct Hole { public var x, y, w, h: Float
  public init(x: Float, y: Float, w: Float, h: Float) { self.x=x; self.y=y; self.w=w; self.h=h } }

/// Pure geometry: straight wall along +X from 0...length, y 0...height, z centred on 0.
/// Tiles the face into a grid cut at hole edges, so no triangulator is needed. UVs are in metres.
public struct WallGeometry: Sendable {
  public var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = [], indices: [UInt32] = []
  /// solid cells, reused as collision boxes (min,max)
  public var solids: [(SIMD3<Float>, SIMD3<Float>)] = []
  public init(length L: Float, height H: Float, thickness T: Float, holes: [Hole]) {
    let xs = Array(Set([0, L] + holes.flatMap { [$0.x, $0.x + $0.w] })).filter { $0 >= 0 && $0 <= L }.sorted()
    let ys = Array(Set([0, H] + holes.flatMap { [$0.y, $0.y + $0.h] })).filter { $0 >= 0 && $0 <= H }.sorted()
    let nx = xs.count - 1, ny = ys.count - 1, z = T / 2
    func solid(_ i: Int, _ j: Int) -> Bool {
      guard i >= 0, j >= 0, i < nx, j < ny else { return false }
      let cx = (xs[i] + xs[i+1]) / 2, cy = (ys[j] + ys[j+1]) / 2
      return !holes.contains { cx > $0.x && cx < $0.x + $0.w && cy > $0.y && cy < $0.y + $0.h }
    }
    for i in 0..<nx { for j in 0..<ny where solid(i, j) {
      let (a, b, c, d) = (xs[i], xs[i+1], ys[j], ys[j+1])
      solids.append(([a, c, -z], [b, d, z]))
      quad([a,c,z],[b,c,z],[b,d,z],[a,d,z],[0,0,1], \.xy)
      quad([b,c,-z],[a,c,-z],[a,d,-z],[b,d,-z],[0,0,-1], \.xy)
      if !solid(i-1, j) { quad([a,c,-z],[a,c,z],[a,d,z],[a,d,-z],[-1,0,0], \.zy) }
      if !solid(i+1, j) { quad([b,c,z],[b,c,-z],[b,d,-z],[b,d,z],[1,0,0], \.zy) }
      if !solid(i, j-1) { quad([a,c,-z],[b,c,-z],[b,c,z],[a,c,z],[0,-1,0], \.xz) }
      if !solid(i, j+1) { quad([a,d,z],[b,d,z],[b,d,-z],[a,d,-z],[0,1,0], \.xz) }
    } }
  }
  mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: (SIMD3<Float>) -> SIMD2<Float>) {
    let o = UInt32(positions.count)
    for p in [a,b,c,d] { positions.append(p); normals.append(n); uvs.append(uv(p)) }
    indices += [o, o+1, o+2, o, o+2, o+3]
  }
  @MainActor public func mesh() throws -> MeshResource {
    var d = MeshDescriptor(name: "wall")
    d.positions = .init(positions); d.normals = .init(normals); d.textureCoordinates = .init(uvs)
    d.primitives = .triangles(indices)
    return try .generate(from: [d])
  }
  @MainActor public func collision() -> CollisionComponent {
    CollisionComponent(shapes: solids.map { .generateBox(size: $0.1 - $0.0).offsetBy(translation: ($0.0 + $0.1) / 2) })
  }
}
extension SIMD3<Float> {
  var xy: SIMD2<Float> { [x, y] }; var zy: SIMD2<Float> { [z, y] }; var xz: SIMD2<Float> { [x, z] }
}

public func woodImage(size n: Int = 512) -> CGImage {
  let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  for p in 0..<4 { let t = 0.45 + 0.08 * Double(p % 3)
    c.setFillColor(CGColor(srgbRed: t + 0.18, green: t, blue: t - 0.17, alpha: 1)); c.fill(CGRect(x: 0, y: p * n/4, width: n, height: n/4))
    c.setFillColor(CGColor(srgbRed: 0.25, green: 0.16, blue: 0.1, alpha: 1)); c.fill(CGRect(x: 0, y: p * n/4, width: n, height: 3))
    c.fill(CGRect(x: (p * 197) % n, y: p * n/4, width: 3, height: n/4)) }
  return c.makeImage()!
}
/// Soft studio environment made in code: no HDR asset needed.
public func studioEquirect() -> CGImage {
  let w = 512, h = 256
  let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [CGColor(srgbRed: 0.55, green: 0.5, blue: 0.46, alpha: 1), CGColor(srgbRed: 0.8, green: 0.8, blue: 0.8, alpha: 1), CGColor(srgbRed: 0.95, green: 0.97, blue: 1, alpha: 1)] as CFArray, locations: [0, 0.5, 1])!
  c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
  return c.makeImage()!
}

@MainActor public final class SpikeScene {
  public let root = Entity()
  public var walls: [ModelEntity] = []
  public let sofa: ModelEntity
  public let outline: ModelEntity
  public let floor: ModelEntity
  public let sun = DirectionalLight()
  public static func pbr(_ c: NSColor, rough: Float = 0.8, metal: Float = 0) -> PhysicallyBasedMaterial {
    var m = PhysicallyBasedMaterial(); m.baseColor = .init(tint: c); m.roughness = .init(floatLiteral: rough); m.metallic = .init(floatLiteral: metal); return m }

  public init() async throws {
    let W: Float = 5, D: Float = 4, H: Float = 2.6, T: Float = 0.12
    var fm = Self.pbr(.white, rough: 0.55)
    let tex = try await TextureResource(image: woodImage(), options: .init(semantic: .color))
    fm.baseColor = .init(tint: .white, texture: .init(tex)); fm.textureCoordinateTransform = .init(scale: [4, 4])
    floor = ModelEntity(mesh: .generatePlane(width: W, depth: D), materials: [fm]); floor.name = "floor"
    floor.collision = CollisionComponent(shapes: [.generateBox(width: W, height: 0.02, depth: D).offsetBy(translation: [0, -0.01, 0])])
    root.addChild(floor)
    let parent = root; var made: [ModelEntity] = []
    func wall(_ name: String, _ len: Float, _ holes: [Hole], _ pos: SIMD3<Float>, _ yaw: Float) throws {
      let g = WallGeometry(length: len, height: H, thickness: T, holes: holes)
      let e = ModelEntity(mesh: try g.mesh(), materials: [Self.pbr(NSColor(srgbRed: 0.93, green: 0.9, blue: 0.84, alpha: 1), rough: 0.95)])
      e.name = name; e.collision = g.collision(); e.position = pos; e.orientation = .init(angle: yaw, axis: [0,1,0]); parent.addChild(e); made.append(e)
    }
    try wall("north", W, [Hole(x: 0.6, y: 0.9, w: 1.5, h: 1.2), Hole(x: 3.4, y: 0, w: 0.9, h: 2.05)], [-W/2, 0, -D/2], 0)
    try wall("west", D, [Hole(x: 1.2, y: 0.9, w: 1.6, h: 1.2)], [-W/2, 0, D/2], .pi/2)
    try wall("south", W, [], [-W/2, 0, D/2], 0)
    try wall("east", D, [], [W/2, 0, D/2], .pi/2)
    sofa = ModelEntity(mesh: .generateBox(width: 1.8, height: 0.42, depth: 0.85, cornerRadius: 0.06), materials: [Self.pbr(NSColor(srgbRed: 0.2, green: 0.42, blue: 0.4, alpha: 1))])
    sofa.name = "sofa"; sofa.position = [-0.6, 0.21, -0.6]
    let back = ModelEntity(mesh: .generateBox(width: 1.8, height: 0.5, depth: 0.2, cornerRadius: 0.06), materials: sofa.model!.materials); back.position = [0, 0.35, -0.32]; sofa.addChild(back)
    sofa.collision = CollisionComponent(shapes: [.generateBox(width: 1.8, height: 0.85, depth: 0.85).offsetBy(translation: [0, 0.2, 0])])
    root.addChild(sofa)
    let ball = ModelEntity(mesh: .generateSphere(radius: 0.25), materials: [Self.pbr(.init(srgbRed: 0.9, green: 0.75, blue: 0.4, alpha: 1), rough: 0.15, metal: 1)]); ball.position = [1.3, 0.25, 0.2]; root.addChild(ball)
    var om = UnlitMaterial(color: NSColor(srgbRed: 1, green: 0.55, blue: 0.1, alpha: 1)); om.faceCulling = .front
    outline = ModelEntity(mesh: .generateBox(width: 1.86, height: 0.48, depth: 0.91, cornerRadius: 0.08), materials: [om])
    let ob = ModelEntity(mesh: .generateBox(width: 1.86, height: 0.56, depth: 0.26, cornerRadius: 0.08), materials: [om]); ob.position = back.position; outline.addChild(ob)
    outline.components.set(DynamicLightShadowComponent(castsShadow: false)); ob.components.set(DynamicLightShadowComponent(castsShadow: false))
    outline.isEnabled = false; sofa.addChild(outline)
    sun.light.intensity = 3500; sun.shadow = .init(maximumDistance: 14, depthBias: 2)
    walls = made
    sun.look(at: .zero, from: [-4, 6, -5], relativeTo: nil); root.addChild(sun)
  }
}

@MainActor public func savePNG(_ t: MTLTexture, _ url: URL) throws {
  let bpr = t.width * 4; var b = [UInt8](repeating: 0, count: bpr * t.height)
  t.getBytes(&b, bytesPerRow: bpr, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
  let c = CGContext(data: &b, width: t.width, height: t.height, bitsPerComponent: 8, bytesPerRow: bpr, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
  let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(d, c.makeImage()!, nil); guard CGImageDestinationFinalize(d) else { throw CocoaError(.fileWriteUnknown) }
}

@MainActor public final class Offscreen {
  public let renderer: RealityRenderer, texture: MTLTexture, output: RealityRenderer.CameraOutput
  public let device = MTLCreateSystemDefaultDevice()!
  public init(width: Int, height: Int, environment: EnvironmentResource?) throws {
    renderer = try RealityRenderer()
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead, .shaderWrite]; d.storageMode = .shared
    texture = device.makeTexture(descriptor: d)!
    output = try .init(.singleProjection(colorTexture: texture))
    if let environment { renderer.lighting.resource = environment }
    renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0.86, green: 0.88, blue: 0.9, alpha: 1))
    renderer.cameraSettings.antialiasing = .multisample4X
  }
  public func frame(_ dt: Double = 1/60) async throws {
    try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
      do { try renderer.updateAndRender(deltaTime: dt, cameraOutput: output, onComplete: { _ in k.resume() }) } catch { k.resume(throwing: error) }
    }
  }
}

/// Camera maths owned by us: same ray for every renderer, unit-testable with no window.
public struct OrbitCamera: Sendable {
  public var target: SIMD3<Float> = [0, 0.8, 0], distance: Float = 7.5, yaw: Float = 0.6, pitch: Float = 0.75
  public var fovY: Float = 45, orthoHeight: Float = 6, isOrtho = false
  public init() {}
  public var rotation: simd_quatf { simd_quatf(angle: yaw, axis: [0,1,0]) * simd_quatf(angle: -pitch, axis: [1,0,0]) }
  public var position: SIMD3<Float> { target + rotation.act([0, 0, distance]) }
  /// point: top-left origin, in points
  public func ray(at p: CGPoint, in size: CGSize) -> (origin: SIMD3<Float>, direction: SIMD3<Float>) {
    let nx = Float(p.x / size.width) * 2 - 1, ny = 1 - Float(p.y / size.height) * 2, asp = Float(size.width / size.height)
    if isOrtho { let h = orthoHeight / 2; return (position + rotation.act([nx*h*asp, ny*h, 0]), rotation.act([0,0,-1])) }
    let t = tan(fovY * .pi / 360); return (position, normalize(rotation.act([nx*t*asp, ny*t, -1])))
  }
  public func floorPoint(at p: CGPoint, in size: CGSize, y: Float = 0) -> SIMD3<Float>? {
    let r = ray(at: p, in: size); guard abs(r.direction.y) > 1e-5 else { return nil }
    let t = (y - r.origin.y) / r.direction.y; return t > 0 ? r.origin + r.direction * t : nil
  }
  @MainActor public func apply(to e: Entity) {
    e.transform = Transform(rotation: rotation, translation: position)
    if isOrtho { var o = OrthographicCameraComponent(); o.near = 0.01; o.far = 100; o.scale = orthoHeight / 2; o.scaleDirection = .vertical
      e.components.remove(PerspectiveCameraComponent.self); e.components.set(o)
    } else { var c = PerspectiveCameraComponent(near: 0.05, far: 100, fieldOfViewInDegrees: fovY); c.fieldOfViewOrientation = .vertical
      e.components.remove(OrthographicCameraComponent.self); e.components.set(c) }
  }
}
