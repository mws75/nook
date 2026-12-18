import CoreGraphics
import DesignCore
import Foundation
import Metal
import RealityKit

/// Draws a scene to a picture. Pictures are made one at a time.
@MainActor final class PictureMaker {
  static let shared = PictureMaker()
  private var last: Task<Void, Never>?

  /// Runs `body` after every earlier picture has finished.
  func queue<T: Sendable>(_ body: @escaping @MainActor () async -> T?) async -> T? {
    let before = last
    let t = Task { () -> T? in await before?.value; return Task.isCancelled ? nil : await body() }
    last = Task { _ = await t.value }
    return await withTaskCancellationHandler { await t.value } onCancel: { t.cancel() }
  }
  func draw(_ root: Entity, _ camera: StudioCamera, environment: EnvironmentResource?, ambient: Float, size: CGSize, background: CGColor, frames: Int = 2) async -> CGImage? {
    let w = min(8192, max(1, Int(size.width))), h = min(8192, max(1, Int(size.height)))
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead, .shaderWrite]; d.storageMode = .shared
    guard let t = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: d), let r = try? RealityRenderer(),
          let out = try? RealityRenderer.CameraOutput(.singleProjection(colorTexture: t)) else { return nil }
    let eye = Entity(); camera.apply(to: eye)
    r.entities.append(root); r.entities.append(eye); r.activeCamera = eye
    r.setLook(environment: environment, ambient: ambient, background: background)
    defer { r.entities.removeAll() }
    for _ in 0..<frames {
      let ok: Bool = await withCheckedContinuation { k in
        do { try r.updateAndRender(deltaTime: 1 / 60, cameraOutput: out, onComplete: { _ in k.resume(returning: true) }) } catch { k.resume(returning: false) }
      }
      if !ok { return nil }
    }
    return await Task.detached { [t = Shared(t)] in t.value.image() }.value
  }
}
struct Shared<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }

extension RealityRenderer {
  @MainActor func setLook(environment: EnvironmentResource?, ambient: Float, background: CGColor) {
    lighting.resource = environment; lighting.intensityExponent = ambient
    cameraSettings.antialiasing = .multisample4X
    cameraSettings.colorBackground = .color(background)
  }
}
extension StudioCamera {
  @MainActor func apply(to e: Entity) {
    e.transform = Transform(rotation: rotation, translation: position)
    if ortho {
      var o = OrthographicCameraComponent(); o.near = 0.01; o.far = 150; o.scale = viewHeight / 2; o.scaleDirection = .vertical
      // Keep the whole home in front of the camera at any zoom.
      e.position = target + rotation.act([0, 0, max(distance, 30)])
      e.components.remove(PerspectiveCameraComponent.self); e.components.set(o)
    } else {
      var c = PerspectiveCameraComponent(near: 0.05, far: 150, fieldOfViewInDegrees: fovY); c.fieldOfViewOrientation = .vertical
      e.components.remove(OrthographicCameraComponent.self); e.components.set(c)
    }
  }
}

@MainActor public enum Snapshots {
  private struct Key: Hashable { var source: AssetSource, size: Vec3, support: Support, finishes: [String: Finish], pixels: Int }
  private static var cache: [Key: CGImage] = [:], order: [Key] = []

  /// Asset on a transparent background, three-quarter view. Cached.
  public static func thumbnail(_ asset: Asset, vault: FileVault, pixels: Int) async -> CGImage? {
    let key = Key(source: asset.source, size: asset.size, support: asset.support, finishes: asset.finishes, pixels: pixels)
    if let i = cache[key] { return i }
    return await PictureMaker.shared.queue {
      if let i = cache[key] { return i }
      guard let i = await shoot(asset, vault, yaw: 0.6, pitch: asset.support == .rug ? 0.85 : asset.support == .wall ? 0.12 : 0.42, turn: asset.support == .wall ? 0.35 : 0, pixels: pixels, clear: true) else { return nil }
      cache[key] = i; order.append(key)
      if order.count > 800 { cache[order.removeFirst()] = nil }
      return i
    }
  }
  /// Asset from any side, in degrees. Not cached.
  public static func portrait(_ asset: Asset, vault: FileVault, yaw: Double, pitch: Double, pixels: Int, clear: Bool) async -> CGImage? {
    await PictureMaker.shared.queue { await shoot(asset, vault, yaw: Float(yaw * .pi / 180), pitch: Float(min(89, max(-40, pitch)) * .pi / 180), turn: 0, pixels: pixels, clear: clear) }
  }
  private static func shoot(_ asset: Asset, _ vault: FileVault, yaw: Float, pitch: Float, turn: Double, pixels: Int, clear: Bool) async -> CGImage? {
      let scene = SceneModel(vault: vault)
      var p = Project(name: ""), item = PlacedItem(asset: asset, position: .zero, elevation: 0)
      item.rotation = turn
      p.design.items = [item]
      await SurfaceTextures.shared.load()
      scene.apply(p); await scene.loadFiles(); scene.apply(p)
      var c = StudioCamera(); c.fovY = 24; c.yaw = yaw; c.pitch = pitch
      let s = F3(asset.size) / 2, q = simd_quatf(angle: Float(item.rotation), axis: [0, 1, 0])
      var corners: [F3] = []
      for x in [-s.x, s.x] { for y in [0, s.y * 2] { for z in [-s.z, s.z] { corners.append(q.act([x, y, z])) } } }
      c.frame(corners, CGSize(width: 1, height: 1), margin: 0.07)
      scene.lights.studio(radius: simd_length(s) + 0.3, center: [0, s.y, 0])
      return await PictureMaker.shared.draw(scene.root, c, environment: scene.lights.environment, ambient: 0.35, size: CGSize(width: pixels, height: pixels), background: clear ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0) : CGColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1))
  }
  /// Dollhouse view of the active design, framed on `room` or the whole plan.
  public static func design(_ project: Project, vault: FileVault, room: UUID?, size: CGSize) async -> CGImage? {
    var c = StudioCamera(); c.yaw = 0.5; c.pitch = 0.86
    let focus = room.flatMap(project.plan.room)
    let poly = focus.map(project.plan.polygon) ?? project.plan.corners.map(\.position)
    c.frame(poly.flatMap { $0.post(0, focus == nil ? 2.3 : 2.2) }, size, margin: 0.06)
    return await picture(project, vault: vault, camera: c, view: .dollhouse, walls: .cutaway, size: size)
  }
  /// The design from any camera, exactly as the studio shows it.
  public static func picture(_ project: Project, vault: FileVault, camera: StudioCamera, view: ViewMode, walls: WallMode, size: CGSize) async -> CGImage? {
    await PictureMaker.shared.queue {
      let scene = SceneModel(vault: vault)
      await SurfaceTextures.shared.load()
      scene.apply(project); await scene.loadFiles(); scene.apply(project)
      scene.look(camera, view: view, walls: walls, animated: false)
      return await PictureMaker.shared.draw(scene.root, camera, environment: scene.lights.environment, ambient: scene.ambient, size: size, background: scene.page(RGB("#E9EDEF")), frames: 3)
    }
  }
}
extension SceneModel {
  var ambient: Float { lights.day.ambient + (isWalking ? 0.3 : 0) }
  func page(_ canvas: RGB) -> CGColor { let c = lights.day.page(canvas); return CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1) }
}
