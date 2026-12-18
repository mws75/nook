import AppKit
import DesignCore
import Foundation
import GeometryKit
import RealityKit
import simd

public enum PickTarget: Hashable, Sendable {
  case item(UUID, channel: String)
  case wall(UUID, WallSide)
  case floor(UUID?)
}
public struct PickHit: Sendable {
  public var target: PickTarget, point: SIMD3<Float>, normal: SIMD3<Float>, distance: Float
  public var item: UUID? { if case .item(let i, _) = target { i } else { nil } }
}
public enum FootprintStatus: Hashable, Sendable { case good, tight, bad }

/// The 3D picture of a project. Built only from the model, and changed only where the model changed.
@MainActor public final class SceneModel {
  let root = Entity()
  private let planRoot = Entity(), itemRoot = Entity(), overlay = Entity()
  let lights = LightRig(), materials: MaterialLibrary
  /// Something will look different on the next frame.
  public var onChange: () -> Void = {}

  public private(set) var plan = FloorPlan()
  public private(set) var design = Design(name: "")
  public private(set) var segments: [WallSegment] = []
  private(set) var walls: [UUID: WallNode] = [:]
  private var floors: [UUID: ModelEntity] = [:], grids: [ModelEntity] = [], ceilings: [ModelEntity] = []
  private(set) var nodes: [UUID: ItemNode] = [:]
  private var cutaway = CutawayRule()
  public private(set) var lowered: Set<UUID> = []
  private var view: ViewMode = .dollhouse, wallMode: WallMode = .cutaway, hour = -1.0, showGrid = false, gridUnits: UnitSystem = .imperial
  private var surfacePreview: (walls: Set<String>, floor: UUID?, finish: Finish)?
  private var footprint: Entity?, footprintKey: FootprintKey?
  private struct FootprintKey: Hashable { var size: Vec2, status: FootprintStatus }
  private var bounds: (center: F3, radius: Float) = ([0, 0, 0], 6)
  /// Counts rebuilt parts; read by tests and the benchmark.
  public private(set) var rebuilt = (walls: 0, items: 0)

  public init(vault: FileVault) {
    materials = MaterialLibrary(vault: vault)
    for e in [planRoot, itemRoot, overlay, lights.root] { root.addChild(e) }
    materials.onImage = { [weak self] in self?.imageArrived($0) }
  }
  /// Loads surface textures, then repaints. Call once before the first frame; safe to repeat.
  public func prepare() async {
    await SurfaceTextures.shared.load()
    repaintPlan()
    for n in nodes.values { let i = n.item; n.update(PlacedItem(asset: Asset(name: "", category: i.asset.category, source: i.asset.source, size: i.asset.size, finishes: i.asset.finishes), position: .zero), materials); n.update(i, materials) }
    onChange()
  }
  /// Waits for every image and imported model the project shows.
  func loadFiles() async {
    var names: Set<String> = []
    for f in Array(design.wallFinishes.values) + Array(design.floorFinishes.values) { if let i = f.image { names.insert(i) } }
    for i in design.items {
      names.formUnion(i.asset.finishes.values.compactMap(\.image))
      if case .model(let f) = i.asset.source { _ = await ModelStore.shared.model(materials.vault.url(f)) }
    }
    for n in names { await materials.load(n) }
    await Task.yield()
  }

  // MARK: sync

  public func apply(_ project: Project) {
    let d = project.design, planChanged = !samePlan(project.plan, plan)
    let finishChanged = d.wallFinishes != design.wallFinishes || d.floorFinishes != design.floorFinishes
    plan = project.plan
    let old = design
    design = d
    if planChanged { rebuildPlan() } else if finishChanged { repaintPlan() }
    if planChanged || d.items != old.items { syncItems(d.items, planChanged) }
    if gridUnits != project.units { gridUnits = project.units; if showGrid { setGrid(true) } }
    if planChanged || hour != d.timeOfDay { relight() }
    onChange()
  }
  private func samePlan(_ a: FloorPlan, _ b: FloorPlan) -> Bool {
    a.corners == b.corners && a.walls == b.walls && a.openings == b.openings && a.rooms == b.rooms
  }
  private func syncItems(_ items: [PlacedItem], _ planChanged: Bool) {
    var keep: Set<UUID> = []
    for i in items {
      keep.insert(i.id)
      if let n = nodes[i.id] {
        if n.item != i { if n.item.asset != i.asset { rebuilt.items += 1 }; n.update(i, materials); n.wall = wall(for: i) } else if planChanged { n.wall = wall(for: i) }
      } else { insert(i) }
    }
    for (id, n) in nodes where !keep.contains(id) { n.root.removeFromParent(); nodes[id] = nil }
    settleContacts(); refreshLamps(); showHungItems()
  }
  private func insert(_ i: PlacedItem) {
    let n = ItemNode(i, materials)
    n.wall = wall(for: i); n.setLamps(lights.day.lampsOn, materials)
    nodes[i.id] = n; itemRoot.addChild(n.root); rebuilt.items += 1
  }
  /// Moves items without touching the model, for drags. Unknown ids are added, so a carried catalog item shows too.
  public func place(_ items: [PlacedItem]) {
    for i in items {
      if nodes[i.id] == nil { insert(i) }
      guard let n = nodes[i.id] else { continue }
      if n.item.asset != i.asset { n.update(i, materials) }
      n.move(to: i); n.wall = wall(for: i)
    }
    settleContacts(); refreshLamps(); showHungItems(); onChange()
  }
  /// Puts everything back where the model says.
  public func revert() { syncItems(design.items, false); onChange() }
  public func setLift(_ ids: Set<UUID>, _ y: Float) { for id in ids { nodes[id]?.setLift(y) }; onChange() }

  private func wall(for i: PlacedItem) -> UUID? {
    guard i.asset.support == .wall else { return nil }
    let back = i.position - Geo.facing(i.rotation) * (i.asset.size.z / 2)
    return segments.map { ($0.id, simd_distance(Geo.closest(on: $0.a, $0.b, to: back).point, back) - $0.thickness / 2) }.filter { $0.1 < 0.12 }.min { $0.1 < $1.1 }?.0
  }
  private func settleContacts() {
    let rugs = nodes.values.filter { $0.item.asset.support == .rug }
    for n in nodes.values where n.item.asset.support == .floor {
      let top = rugs.filter { $0.item.footprint.penetration(n.item.footprint) > 0 }.map { $0.item.elevation + $0.item.asset.size.y }.max() ?? 0
      n.raiseContact(to: Float(top) + 0.004)
    }
  }
  private func refreshLamps(near p: F3? = nil) {
    let bulbs = nodes.values.compactMap { n -> (at: F3, color: RGB, size: Float)? in
      guard let g = n.geometry.glow, let f = n.item.asset.finishes.values.first(where: { $0.kind == .glow }) else { return nil }
      return (n.root.position + n.root.orientation.act(g), f.color, Float(min(1.4, max(0.6, n.item.asset.size.y + 0.3))))
    }
    lights.light(bulbs, near: p ?? lastFocus)
  }
  private var lastFocus: F3 = .zero

  private func rebuildPlan() {
    for w in walls.values { w.root.removeFromParent() }
    for c in Array(planRoot.children) { c.removeFromParent() }
    walls = [:]; floors = [:]; ceilings = []
    segments = plan.segments
    let low = Dictionary(PlanMesher.walls(plan, height: WallNode.stub).map { ($0.wall, $0) }, uniquingKeysWith: { a, _ in a })
    let trim = PlanTrim.walls(plan)
    let byID = Dictionary(segments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for m in PlanMesher.walls(plan) {
      guard let s = byID[m.wall] else { continue }
      let n = WallNode(s, m, low: low[m.wall], trim: trim[m.wall] ?? [], materials)
      walls[m.wall] = n; planRoot.addChild(n.root); rebuilt.walls += 1
    }
    let height = Float(segments.map(\.height).max() ?? 2.6)
    for r in plan.rooms {
      let part = PlanMesher.floor(plan, r)
      if let m = part.mesh() {
        let e = ModelEntity(mesh: m, materials: []); e.name = r.id.uuidString
        e.components.set(DynamicLightShadowComponent(castsShadow: false))
        floors[r.id] = e; planRoot.addChild(e)
      }
      if let m = PlanTrim.ceiling(part, height).mesh() {
        let e = ModelEntity(mesh: m, materials: [materials.material(Finish(RGB("#FBF9F5"), .paint), .wall)])
        e.isEnabled = view == .walk; ceilings.append(e); planRoot.addChild(e)
      }
    }
    if let m = PlanTrim.floor(plan).mesh() {
      let e = ModelEntity(mesh: m, materials: [ShadowLook.gradient(0.42)]); e.components.set(DynamicLightShadowComponent(castsShadow: false)); planRoot.addChild(e)
    }
    if let g = PlanTrim.ground(plan), let t = try? TextureResource(image: g.image, options: .init(semantic: .raw)) {
      let e = ModelEntity(mesh: .generatePlane(width: Float(g.size.x), depth: Float(g.size.y)), materials: [ShadowLook.dark(t, 0.34)])
      e.position = g.center.floor + [0, -0.02, 0]; e.components.set(DynamicLightShadowComponent(castsShadow: false)); planRoot.addChild(e)
    }
    if let b = plan.bounds { bounds = (((b.min + b.max) / 2).floor, Float(simd_distance(b.min, b.max) / 2) + 1) }
    cutaway = CutawayRule(); lowered = []
    setGrid(showGrid); repaintPlan()
  }
  private func repaintPlan() {
    for (id, w) in walls {
      w.paint { side in
        let key = Design.wallKey(id, side)
        if let p = surfacePreview, p.walls.contains(key) { return materials.material(p.finish, .wall) }
        return materials.material(design.wallFinish(id, side), .wall, uv: UVRect(min: .zero, max: [Float(w.segment.length), Float(w.segment.height)]))
      }
    }
    for (id, f) in floors {
      var finish = design.floorFinish(id)
      if let p = surfacePreview, p.floor == id { finish = p.finish }
      let poly = plan.room(id).map(plan.polygon) ?? [], lo = poly.reduce(Vec2(repeating: .infinity)) { simd_min($0, $1) }, hi = poly.reduce(Vec2(repeating: -.infinity)) { simd_max($0, $1) }
      f.model?.materials = [materials.material(finish, .floor, uv: poly.isEmpty ? nil : UVRect(min: [Float(lo.x), Float(lo.y)], max: [Float(hi.x), Float(hi.y)]))]
    }
  }
  /// Shows a finish on surfaces without changing the model.
  public func previewSurfaces(walls: Set<String>, floor: UUID?, finish: Finish?) {
    if finish == nil && surfacePreview == nil { return }
    if let p = surfacePreview, p.walls == walls, p.floor == floor, p.finish == finish { return }
    surfacePreview = finish.map { (walls, floor, $0) }
    repaintPlan(); onChange()
  }
  public func previewFinish(_ ids: Set<UUID>, _ p: (channel: String, finish: Finish)?) {
    for (id, n) in nodes { n.setPreview(ids.contains(id) ? p : nil, materials) }
    onChange()
  }
  private func imageArrived(_ name: String) {
    if design.wallFinishes.values.contains(where: { $0.image == name }) || design.floorFinishes.values.contains(where: { $0.image == name }) || surfacePreview?.finish.image == name { repaintPlan() }
    for n in nodes.values { n.imageArrived(name, materials) }
    onChange()
  }

  // MARK: view state

  var isWalking: Bool { view == .walk }

  private func relight() {
    hour = design.timeOfDay
    lights.set(hour: hour, center: bounds.center, radius: bounds.radius, walking: view == .walk)
    for n in nodes.values { n.setLamps(lights.day.lampsOn, materials) }
    refreshLamps()
  }
  public func setGrid(_ on: Bool) {
    showGrid = on
    for g in grids { g.removeFromParent() }
    grids = []
    guard on, let t = Self.gridTexture() else { onChange(); return }
    var m = UnlitMaterial(applyPostProcessToneMap: false)
    m.color = .init(tint: NSColor(RGB("#14324A")))
    m.blending = .transparent(opacity: .init(scale: 0.5, texture: .init(t))); m.writesDepth = false
    m.textureCoordinateTransform = .init(scale: SIMD2(repeating: 1 / Float(gridUnits == .imperial ? Length.foot : 0.5)))
    for f in floors.values {
      guard let mesh = f.model?.mesh else { continue }
      let e = ModelEntity(mesh: mesh, materials: [m]); e.position.y = 0.0055
      e.components.set(DynamicLightShadowComponent(castsShadow: false)); planRoot.addChild(e); grids.append(e)
    }
    onChange()
  }
  private static func gridTexture() -> TextureResource? {
    let n = 128, v = (0..<(n * n)).map { i -> Float in let x = i % n, y = i / n; return x < 2 || y < 2 || x >= n - 1 || y >= n - 1 ? 1 : 0 }
    return ContactShadow.alpha(v, n, n).flatMap { try? TextureResource(image: $0, options: .init(semantic: .raw)) }
  }
  /// Call whenever the camera, view or wall mode changes. `raised` keeps one wall up, for hanging things on it.
  public func look(_ camera: StudioCamera, view: ViewMode, walls mode: WallMode, raised: UUID? = nil, animated: Bool = true) {
    if view != self.view {
      self.view = view
      for c in ceilings { c.isEnabled = view == .walk }
      relight()
    }
    if simd_distance(camera.target, lastFocus) > 0.5 { lastFocus = camera.target; refreshLamps() }
    cutaway.update(plan: plan, segments: segments, camera: camera, mode: mode, view: view, raised: raised)
    if cutaway.lowered != lowered || mode != wallMode || !animated {
      lowered = cutaway.lowered; wallMode = mode
      for (id, w) in walls { w.set(lowered: lowered.contains(id), hidden: mode == .down, animated: animated) }
      showHungItems(); onChange()
    }
  }
  private var kept: Set<UUID> = []
  /// Things on a lowered wall fade with it, except those being worked on.
  private func showHungItems() {
    for (id, n) in nodes {
      let down = n.wall.map(lowered.contains) ?? false, keep = kept.contains(id)
      n.root.isEnabled = !down || keep || wallMode == .cutaway
      n.setOpacity(down && !keep ? 0.16 : 1)
      if n.item.asset.support == .ceiling { 
        // Flush lights seen from above are discs floating over the room, so they are only hinted at.
        let flush = n.item.asset.type == "ceiling_light"
        n.setOpacity(keep || view == .walk ? 1 : flush ? 0.12 : view == .top ? 0.35 : 1)
      }
    }
  }
  /// Advances wall movement. True while anything is still moving.
  public func step(_ dt: Float) -> Bool { walls.values.reduce(false) { $1.step(dt) || $0 } }

  static func outlineWidth(_ distance: Float) -> Float { distance < 0.5 ? 0.005 : distance < 4 ? 0.009 : distance < 9 ? 0.018 : 0.032 }
  public func highlight(selected: Set<UUID>, hover: UUID?, problems: Set<UUID> = [], cameraDistance: Float) {
    let width = Self.outlineWidth(cameraDistance)
    for (id, n) in nodes { n.setOutline(problems.contains(id) ? .problem : selected.contains(id) ? .selected : hover == id ? .hover : nil, width: width) }
    if kept != selected { kept = selected; showHungItems() }
    onChange()
  }
  /// Patch under the item being moved: plain green, hatched amber or hatched red.
  public func showFootprint(_ item: PlacedItem?, _ status: FootprintStatus) {
    guard let item, item.asset.support != .wall else { footprint?.isEnabled = false; onChange(); return }
    let key = FootprintKey(size: [item.asset.size.x, item.asset.size.z], status: status)
    if key != footprintKey { footprint?.removeFromParent(); footprint = FootprintMark.make(key.size, status); footprintKey = key; if let footprint { overlay.addChild(footprint) } }
    footprint?.isEnabled = true
    let y = item.asset.support == .ceiling ? 0 : item.elevation
    footprint?.position = F3(Float(item.position.x), Float(y) + (item.asset.support == .floor ? 0.016 : 0.008), Float(item.position.y))
    footprint?.orientation = simd_quatf(angle: Float(item.rotation), axis: [0, 1, 0])
    onChange()
  }

  // MARK: picking

  /// Nearest visible thing along a ray. Works with no window or renderer.
  public func pick(_ ray: Ray, ignoring: Set<UUID> = [], items: Bool = true, loweredWalls: Bool = false) -> PickHit? {
    var best = plane(ray)
    for w in walls.values {
      let down = lowered.contains(w.segment.id) && !loweredWalls
      if let h = wall(w, ray, down), h.distance < best?.distance ?? .infinity { best = h }
    }
    guard items else { return best }
    var near: PickHit?, loose: PickHit?
    for (id, n) in nodes where !ignoring.contains(id) && n.root.isEnabled {
      if let w = n.wall, lowered.contains(w), !kept.contains(id) { continue }
      let i = n.item, l = ray.local(to: F3(Float(i.position.x), Float(i.elevation), Float(i.position.y)), i.rotation), q = simd_quatf(angle: Float(i.rotation), axis: [0, 1, 0])
      if let h = n.geometry.hit(l) {
        if h.t < near?.distance ?? .infinity { near = PickHit(target: .item(id, channel: h.channel), point: ray.at(h.t), normal: q.act(h.normal), distance: h.t) }
      } else if i.asset.support != .rug {
        // Between the legs of a chair or the leaves of a plant still counts, if nothing solid is hit.
        for b in n.geometry.shape.boxes { if let h = l.box(F3(b.min), F3(b.max)), h.t < loose?.distance ?? .infinity {
          loose = PickHit(target: .item(id, channel: n.geometry.parts.first?.channel ?? "body"), point: ray.at(h.t), normal: q.act(h.normal), distance: h.t) } }
      }
    }
    if let n = near, n.distance <= (best?.distance ?? .infinity) + 0.03 { best = n }
    if let l = loose, best?.item == nil, l.distance < best?.distance ?? .infinity { best = l }
    return best
  }
  private func plane(_ ray: Ray) -> PickHit? {
    guard let p = ray.plane(y: 0) else { return nil }
    return PickHit(target: .floor(plan.room(at: p.plan)?.id), point: p, normal: [0, 1, 0], distance: simd_distance(p, ray.origin))
  }
  private func wall(_ w: WallNode, _ ray: Ray, _ down: Bool) -> PickHit? {
    let s = w.segment
    // Wall space: x along the wall, y up, z towards side A.
    let d = s.direction, n = s.normal(.a), ex = F3(Float(d.x), 0, Float(d.y)), ez = F3(Float(n.x), 0, Float(n.y)), o = ray.origin - s.a.floor
    let l = Ray(origin: [simd_dot(o, ex), o.y, simd_dot(o, ez)], direction: [simd_dot(ray.direction, ex), ray.direction.y, simd_dot(ray.direction, ez)])
    var best: PickHit?
    for b in w.mesh.solids {
      var hi = F3(b.max)
      if down { if b.min.y >= WallNode.stub { continue }; hi.y = min(hi.y, Float(WallNode.stub)) }
      if let h = l.box(F3(b.min), hi), h.t < best?.distance ?? .infinity {
        let z = l.at(h.t).z
        best = PickHit(target: .wall(s.id, z >= 0 ? .a : .b), point: ray.at(h.t), normal: ex * h.normal.x + F3(0, h.normal.y, 0) + ez * h.normal.z, distance: h.t)
      }
    }
    return best
  }
  /// Wall face under a ray, ignoring furniture. For hanging things.
  public func face(_ ray: Ray, loweredToo: Bool = false) -> (wall: UUID, side: WallSide, point: SIMD3<Float>)? {
    var best: (wall: UUID, side: WallSide, point: F3, t: Float)?
    for s in segments where loweredToo || !lowered.contains(s.id) {
      for side in WallSide.allCases {
        let n2 = s.normal(side), n = F3(Float(n2.x), 0, Float(n2.y)), p0 = (s.a + n2 * (s.thickness / 2)).floor
        let k = simd_dot(ray.direction, n); if k > -1e-5 { continue }
        let t = simd_dot(p0 - ray.origin, n) / k, q = ray.at(t), x = simd_dot(q.plan - s.a, s.direction)
        guard t > 0, x >= 0, x <= s.length, q.y >= 0, q.y <= Float(s.height) else { continue }
        if t < best?.t ?? .infinity { best = (s.id, side, q, t) }
      }
    }
    return best.map { ($0.wall, $0.side, $0.point) }
  }
}

@MainActor enum FootprintMark {
  private static var hatch: TextureResource?
  static func make(_ size: Vec2, _ status: FootprintStatus) -> Entity {
    let e = Entity(), x = Float(size.x / 2) + 0.03, z = Float(size.y / 2) + 0.03, w: Float = 0.028
    let color = switch status { case .good: RGB("#27B36B"); case .tight: RGB("#E39A1C"); case .bad: RGB("#E2483D") }
    var line = MeshPart(channel: "line"), fill = MeshPart(channel: "fill")
    func rect(_ m: inout MeshPart, _ a: SIMD2<Float>, _ b: SIMD2<Float>) {
      PlanTrim.strip(&m, [a.x, 0, a.y], [b.x, 0, a.y], [b.x, 0, b.y], [a.x, 0, b.y], toward: [0, 1, 0], [a, [b.x, a.y], b, [a.x, b.y]])
    }
    rect(&fill, [-x, -z], [x, z])
    rect(&line, [-x - w, -z - w], [x + w, -z]); rect(&line, [-x - w, z], [x + w, z + w]); rect(&line, [-x - w, -z], [-x, z]); rect(&line, [x, -z], [x + w, z])
    var solid = UnlitMaterial(applyPostProcessToneMap: false); solid.color = .init(tint: NSColor(color))
    var soft = solid
    if status == .good { soft.blending = .transparent(opacity: 0.2) } else {
      if hatch == nil {
        let n = 64, v = (0..<(n * n)).map { i -> Float in (i % n + i / n) % n < n / 2 ? 0.75 : 0.22 }
        hatch = ContactShadow.alpha(v, n, n).flatMap { try? TextureResource(image: $0, options: .init(semantic: .raw)) }
      }
      if let hatch { soft.blending = .transparent(opacity: .init(scale: 0.8, texture: .init(hatch))); soft.textureCoordinateTransform = .init(scale: [9, 9]) }
    }
    soft.writesDepth = false
    for (p, m) in [(fill, soft), (line, solid)] {
      guard let mesh = p.mesh() else { continue }
      let k = ModelEntity(mesh: mesh, materials: [m]); k.components.set(DynamicLightShadowComponent(castsShadow: false)); e.addChild(k)
    }
    return e
  }
}
