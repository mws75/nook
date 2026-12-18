import AppKit
import DesignCore
import Foundation
import RealityKit
import simd

/// Entities for one placed item.
@MainActor final class ItemNode {
  let root = Entity(), body = Entity()
  private(set) var item: PlacedItem
  private(set) var entry: GeometryCache.Entry
  /// Wall this item hangs on.
  var wall: UUID?
  private var models: [(channel: String, entity: ModelEntity)] = []
  private var contact: ModelEntity?, outline: ModelEntity?, outlineStyle: OutlineStyle?, outlineWidth: Float = 0
  private var imported: Entity?, importing: String?
  private var preview: (channel: String, finish: Finish)?
  private var lampsOn = false
  enum OutlineStyle: Hashable { case selected, hover, problem }
  var geometry: ItemGeometry { entry.geometry }

  init(_ item: PlacedItem, _ lib: MaterialLibrary) {
    self.item = item; entry = GeometryCache.shared.entry(item.asset)
    root.addChild(body)
    build(lib); move(to: item)
  }
  func update(_ next: PlacedItem, _ lib: MaterialLibrary) {
    let old = item
    if old.asset != next.asset {
      item = next
      if GeometryCache.key(old.asset) != GeometryCache.key(next.asset) { entry = GeometryCache.shared.entry(next.asset); build(lib) } else { paint(lib) }
    }
    move(to: next)
  }
  func move(to next: PlacedItem) {
    item.position = next.position; item.elevation = next.elevation; item.rotation = next.rotation; item.parent = next.parent; item.locked = next.locked
    root.position = F3(Float(next.position.x), Float(next.elevation), Float(next.position.y))
    root.orientation = simd_quatf(angle: Float(next.rotation), axis: [0, 1, 0])
  }
  private func build(_ lib: MaterialLibrary) {
    for c in Array(body.children) { c.removeFromParent() }
    contact?.removeFromParent(); contact = nil; outline = nil; outlineStyle = nil; models = []; imported = nil
    for m in entry.meshes {
      let e = ModelEntity(mesh: m.mesh, materials: [])
      body.addChild(e); models.append((m.channel, e))
    }
    let a = item.asset
    if a.support == .floor || a.support == .surface, let t = entry.shadow {
      let g = entry.geometry, w = g.hi.x - g.lo.x + ContactShadow.margin * 2, d = g.hi.z - g.lo.z + ContactShadow.margin * 2
      let e = ModelEntity(mesh: .generatePlane(width: w, depth: d), materials: [ShadowLook.dark(t, 0.62)])
      e.position = [(g.lo.x + g.hi.x) / 2, a.support == .surface ? 0.0015 : 0.004, (g.lo.z + g.hi.z) / 2]
      e.components.set(DynamicLightShadowComponent(castsShadow: false))
      root.addChild(e); contact = e
    }
    paint(lib)
    if case .model(let file) = a.source { load(file, lib) }
  }
  /// Rugs lie above the floor, so shadows of things on them must too.
  func raiseContact(to y: Float) { if item.asset.support == .floor { contact?.position.y = y } }
  /// Picked up slightly while being moved. Only the picture moves, never the model.
  func setLift(_ y: Float) { body.position.y = y }

  private func paint(_ lib: MaterialLibrary) {
    for m in models {
      var f = item.asset.finishes[m.channel] ?? Finish(RGB("#B9B2A8"), .paint)
      if let p = preview, p.channel == m.channel { f = p.finish }
      var look = lib.material(f, .item, uv: entry.geometry.uv[m.channel], lampsOn: lampsOn)
      if lampsOn, m.channel == "shade", f.kind != .metal {
        // Light shows through a shade; the light itself sits inside and only reaches its inner face.
        look.emissiveColor = .init(color: NSColor(f.color.mixed(with: RGB(1, 0.74, 0.42), 0.55))); look.emissiveIntensity = 0.85
      }
      m.entity.model?.materials = [look]
      // A lampshade must not black out its own bulb.
      let see = f.kind == .glass || f.kind == .glow
      m.entity.components.set(DynamicLightShadowComponent(castsShadow: !see && item.asset.support != .rug))
    }
  }
  func setPreview(_ p: (channel: String, finish: Finish)?, _ lib: MaterialLibrary) {
    if p == nil && preview == nil { return }
    preview = p; paint(lib)
  }
  func setLamps(_ on: Bool, _ lib: MaterialLibrary) { if on != lampsOn { lampsOn = on; if entry.geometry.glow != nil { paint(lib) } } }
  func imageArrived(_ name: String, _ lib: MaterialLibrary) {
    if item.asset.finishes.values.contains(where: { $0.image == name }) || preview?.finish.image == name { paint(lib) }
  }
  func setOpacity(_ o: Float) {
    if o >= 1 { root.components.remove(OpacityComponent.self) } else { root.components.set(OpacityComponent(opacity: o)) }
  }
  func setOutline(_ style: OutlineStyle?, width: Float) {
    let w = style == nil ? 0 : width
    guard style != outlineStyle || w != outlineWidth else { return }
    outlineWidth = w
    outline?.removeFromParent(); outline = nil; outlineStyle = style
    guard let style, let mesh = GeometryCache.shared.hull(item.asset, width: style == .hover ? width * 0.6 : width) else { return }
    var m = UnlitMaterial(applyPostProcessToneMap: false)
    m.color = .init(tint: NSColor(style == .problem ? RGB("#E2483D") : RGB("#2FB573"), 1))
    if style == .hover { m.blending = .transparent(opacity: 0.55) }
    m.faceCulling = .front
    let e = ModelEntity(mesh: mesh, materials: [m])
    e.components.set(DynamicLightShadowComponent(castsShadow: false))
    body.addChild(e); outline = e
  }

  // MARK: imported models

  private func load(_ file: String, _ lib: MaterialLibrary) {
    importing = file
    Task { [weak self] in
      let e = await ModelStore.shared.model(lib.vault.url(file))
      guard let self, self.importing == file, case .model(let now) = self.item.asset.source, now == file, let e else { return }
      let b = e.visualBounds(relativeTo: nil), s = F3(self.item.asset.size) / simd_max(b.extents, F3(repeating: 1e-4))
      let holder = Entity()
      holder.scale = s
      holder.position = [-b.center.x * s.x, -b.min.y * s.y, -b.center.z * s.z]
      holder.addChild(e); self.body.addChild(holder); self.imported = holder
      for m in self.models { m.entity.isEnabled = false }
      lib.onImage?(file)
    }
  }
}

/// Loads each imported file once and hands out copies.
@MainActor final class ModelStore {
  static let shared = ModelStore()
  private var loaded: [URL: Task<Entity?, Never>] = [:]
  func model(_ url: URL) async -> Entity? {
    if loaded[url] == nil { loaded[url] = Task { try? await Entity(contentsOf: url) } }
    return await loaded[url]?.value?.clone(recursive: true)
  }
}
