import AppKit
import DesignCore
import Foundation
import ImageIO
import RealityKit

/// Where a finish is used. Wood is boards on a floor and grain on a table.
enum SurfaceUse: Hashable { case item, wall, floor }

/// UV rectangle that a stretched image should fill.
struct UVRect: Hashable, Sendable { var min: SIMD2<Float> = [0, 0], max: SIMD2<Float> = [1, 1] }

/// Turns finishes into RealityKit materials and keeps them for reuse. Image surfaces show their colour until the file has loaded.
@MainActor final class MaterialLibrary {
  struct Key: Hashable { var finish: Finish, use: SurfaceUse, uv: UVRect?, lit: Bool, ready: Bool }
  let vault: FileVault
  /// Called after an image arrives, with its blob name.
  var onImage: ((String) -> Void)?
  private var cache: [Key: PhysicallyBasedMaterial] = [:]
  private var images: [String: TextureResource] = [:]
  private var pending: [String: Task<Void, Never>] = [:]
  private var maps: [Surface: SurfaceMaps] { SurfaceTextures.shared.maps }
  init(vault: FileVault) { self.vault = vault }

  func load(_ name: String) async {
    if images[name] != nil { return }
    if pending[name] == nil {
      let url = vault.url(name)
      pending[name] = Task {
        let image = await Task.detached(priority: .userInitiated) { Self.decode(url) }.value
        if let image, let t = try? await TextureResource(image: image, options: .init(semantic: .color)) { images[name] = t; onImage?(name) }
      }
    }
    await pending[name]?.value
  }
  nonisolated static func decode(_ url: URL, pixels: Int = 2048) -> CGImage? {
    guard let s = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
  }

  func material(_ f: Finish, _ use: SurfaceUse, uv: UVRect? = nil, lampsOn: Bool = false) -> PhysicallyBasedMaterial {
    let stretch = f.image != nil && f.imageWidth == nil
    let key = Key(finish: f, use: use, uv: stretch ? uv : nil, lit: lampsOn && f.kind == .glow, ready: f.image.map { images[$0] != nil } ?? true)
    if let m = cache[key] { return m }
    if let n = f.image, images[n] == nil { Task { await load(n) } }
    let m = make(f, use, uv: uv, lampsOn: lampsOn)
    if !maps.isEmpty { cache[key] = m }
    return m
  }

  private func make(_ f: Finish, _ use: SurfaceUse, uv: UVRect?, lampsOn: Bool) -> PhysicallyBasedMaterial {
    var m = PhysicallyBasedMaterial()
    m.metallic = 0.0
    var surface: Surface?, rough: Float = 0.8, tint = f.color
    switch f.kind {
    case .paint: rough = use == .item ? 0.55 : 0.92; surface = use == .item ? nil : .plaster
    case .fabric: rough = 0.95; surface = .fabric
    case .velvet:
      rough = 0.75; surface = .velvet
      m.sheen = .init(tint: NSColor(f.color.mixed(with: RGB(1, 1, 1), 0.35)))
    case .leather: rough = 0.42; surface = .leather
    case .wood: rough = use == .floor ? 0.5 : 0.55; surface = use == .floor ? .planks : .grain
    case .metal: rough = 0.34; m.metallic = 1.0; tint = f.color.mixed(with: RGB(1, 1, 1), 0.12)
    case .glass:
      rough = 0.06; m.specular = 0.9
      m.blending = .transparent(opacity: .init(floatLiteral: 0.22)); m.faceCulling = .none
    case .ceramic: rough = 0.16; m.clearcoat = 0.6; m.clearcoatRoughness = 0.1
    case .stone: rough = 0.28; surface = .stone
    case .plastic: rough = 0.38
    case .foliage: rough = 0.6; surface = .foliage; m.faceCulling = .none
    case .carpet: rough = 1; surface = .carpet
    case .tile: rough = 0.22; surface = .tile
    case .mirror: rough = 0.03; m.metallic = 1.0; tint = RGB(0.92, 0.94, 0.95)
    case .glow:
      rough = 0.6; m.faceCulling = .none
      m.emissiveColor = .init(color: NSColor(f.color.mixed(with: RGB(1, 0.82, 0.55), 0.45)))
      m.emissiveIntensity = lampsOn ? 2.6 : 0.12
    case .paper: rough = 0.9
    }
    m.roughness = .init(floatLiteral: rough)
    if let n = f.image, let t = images[n] {
      m.baseColor = .init(tint: .white, texture: .init(t))
      if let w = f.imageWidth, w > 0.001 {
        let aspect = Float(t.height) / Float(max(1, t.width)), w = Float(w)
        m.textureCoordinateTransform = .init(scale: [1 / w, 1 / (w * max(0.01, aspect))])
      } else if let uv {
        let s = 1 / simd_max(uv.max - uv.min, SIMD2(repeating: 1e-4))
        m.textureCoordinateTransform = .init(offset: -uv.min * s, scale: s)
      }
    } else if let s = surface, let d = maps[s] {
      m.baseColor = .init(tint: NSColor(tint.brightened(1 / Double(d.mean))), texture: .init(d.color))
      m.normal = .init(texture: .init(d.normal))
      m.textureCoordinateTransform = .init(scale: SIMD2(repeating: 1 / s.metres))
    } else { m.baseColor = .init(tint: NSColor(tint)) }
    return m
  }
}

extension RGB {
  func mixed(with o: RGB, _ t: Double) -> RGB { RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t) }
  /// Scales light by `k`, keeping the hue when a channel would clip.
  func brightened(_ k: Double) -> RGB {
    let top = pow(Swift.max(r, g, b, 1e-3), 2.2), s = pow(Swift.min(k, 1 / top), 1 / 2.2)
    return RGB(r * s, g * s, b * s)
  }
}
extension NSColor { convenience init(_ c: RGB, _ a: Double = 1) { self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: a) } }
