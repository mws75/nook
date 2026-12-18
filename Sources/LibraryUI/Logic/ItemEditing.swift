import DesignCore
import Foundation
import GeometryKit
import simd

/// Edits to placed items that keep related things right: items on top follow, backs stay against walls.
enum ItemEditing {
  static func resize(_ id: UUID, to size: Vec3, in d: inout Design) {
    guard let i = d.items.firstIndex(where: { $0.id == id }) else { return }
    var asset = d.items[i].asset
    asset.size = size
    swap(i, to: asset, in: &d)
  }
  static func replace(_ id: UUID, with asset: Asset, in d: inout Design) {
    guard let i = d.items.firstIndex(where: { $0.id == id }) else { return }
    let old = d.items[i].asset
    swap(i, to: asset, in: &d)
    if asset.support != old.support { d.items[i].elevation = asset.mountHeight; d.items[i].parent = nil }
  }
  private static func swap(_ i: Int, to asset: Asset, in d: inout Design) {
    let old = d.items[i]
    d.items[i].asset = asset
    if old.asset.backToWall || old.asset.support == .wall {
      d.items[i].position += Geo.facing(old.rotation) * ((asset.size.z - old.asset.size.z) / 2)
    }
    // Hung from the ceiling: the top stays put.
    if old.asset.support == .ceiling, asset.support == .ceiling { d.items[i].elevation += old.asset.size.y - asset.size.y }
    let new = d.items[i], before = FurnitureBuilder.shape(old.asset).surfaces, after = FurnitureBuilder.shape(asset).surfaces
    let ratio = asset.size / simd_max(old.asset.size, Vec3(repeating: 1e-6))
    for child in d.items where child.parent == old.id {
      let local = Geo.rotate(child.position - old.position, -old.rotation), h = child.elevation - old.elevation
      var top = h * ratio.y
      if before.count == after.count, let k = before.indices.min(by: { abs(before[$0].max.y - h) < abs(before[$1].max.y - h) }) { top = after[k].max.y + h - before[k].max.y }
      let target = new.position + Geo.rotate(local * Vec2(ratio.x, ratio.z), new.rotation)
      shift(child.id, by: target - child.position, up: new.elevation + top - child.elevation, in: &d)
    }
  }
  /// Moves an item with everything resting on it.
  static func shift(_ id: UUID, by delta: Vec2, up: Double = 0, in d: inout Design) {
    let ids = Set(d.descendants(of: id).map(\.id)).union([id])
    for i in d.items.indices where ids.contains(d.items[i].id) { d.items[i].position += delta; d.items[i].elevation += up }
  }
  static func setElevation(_ id: UUID, to y: Double, in d: inout Design) {
    guard let item = d.item(id) else { return }
    shift(id, by: .zero, up: y - item.elevation, in: &d)
  }

  /// Turns the items as a group about their shared centre. One item turns on the spot.
  static func rotate(_ ids: Set<UUID>, by angle: Double, in d: inout Design) {
    let roots = roots(ids, in: d).filter { !$0.locked }
    guard !roots.isEmpty else { return }
    let pivot = roots.reduce(Vec2.zero) { $0 + $1.position } / Double(roots.count)
    let all = Set(roots.flatMap { r in [r.id] + d.descendants(of: r.id).map(\.id) })
    for i in d.items.indices where all.contains(d.items[i].id) {
      d.items[i].position = pivot + Geo.rotate(d.items[i].position - pivot, angle)
      d.items[i].rotation = Geo.normalized(angle: d.items[i].rotation + angle)
    }
  }
  /// The chosen items whose parents are not chosen too.
  static func roots(_ ids: Set<UUID>, in d: Design) -> [PlacedItem] {
    let covered = Set(ids.flatMap { id in d.descendants(of: id).map(\.id) })
    return d.items.filter { ids.contains($0.id) && !covered.contains($0.id) }
  }

  /// Copies items and everything on them, beside the originals when there is room. Returns the new top-level ids.
  static func duplicate(_ ids: Set<UUID>, plan: FloorPlan, in d: inout Design) -> Set<UUID> {
    let roots = roots(ids, in: d)
    guard let first = roots.first else { return [] }
    let points = roots.flatMap(\.footprint.corners), axes = first.footprint.axes
    func span(_ a: Vec2) -> Double { let v = points.map { simd_dot($0, a) }; return (v.max() ?? 0) - (v.min() ?? 0) }
    let right = axes.right * (span(axes.right) + 0.05), front = axes.front * (span(axes.front) + 0.05)
    let home = plan.room(at: first.position)?.id
    let tries = first.asset.support == .wall || first.asset.backToWall ? [right, -right] : [right, -right, front, -front]
    let clear = tries.first { o in
      roots.allSatisfy { r in
        var f = r.footprint; f.center += o
        return (home == nil || f.corners.allSatisfy { plan.room(at: $0)?.id == home }) && !d.items.contains { $0.asset.support == r.asset.support && $0.footprint.penetration(f) > 0.02 && abs($0.elevation - r.elevation) < 0.3 }
      }
    }
    let offset = clear ?? Vec2(0.2, 0.2)
    var made: Set<UUID> = []
    for r in roots {
      let family = [r] + d.descendants(of: r.id), map = Dictionary(uniqueKeysWithValues: family.map { ($0.id, UUID()) })
      for var c in family {
        let old = c.id
        c.id = map[old] ?? UUID(); c.position += offset; c.locked = false
        c.parent = c.parent.flatMap { map[$0] ?? (old == r.id ? $0 : nil) }
        // A copy pushed off its table stands on its own at the same height until moved.
        d.items.append(c)
      }
      if let id = map[r.id] { made.insert(id) }
    }
    return made
  }
  static func delete(_ ids: Set<UUID>, in d: inout Design) {
    let gone = ids.union(ids.flatMap { d.descendants(of: $0).map(\.id) })
    d.items.removeAll { gone.contains($0.id) }
  }

  /// Size after typing one dimension with proportions locked. Nil when another dimension would leave its limits.
  static func proportional(_ a: Asset, axis: Int, value: Double) -> Vec3? {
    let s = a.size * (value / max(a.size[axis], 1e-6))
    return (0..<3).allSatisfy { s[$0] >= a.minSize[$0] - 1e-4 && s[$0] <= a.maxSize[$0] + 1e-4 } ? simd_clamp(s, a.minSize, a.maxSize) : nil
  }
  /// Allowed range of one dimension, narrowed by the others when proportions are locked.
  static func range(_ a: Asset, axis: Int, locked: Bool) -> ClosedRange<Double> {
    var lo = a.minSize[axis], hi = a.maxSize[axis]
    if locked {
      for k in 0..<3 where a.size[k] > 1e-6 {
        lo = max(lo, a.size[axis] * a.minSize[k] / a.size[k]); hi = min(hi, a.size[axis] * a.maxSize[k] / a.size[k])
      }
    }
    lo = min(lo, a.size[axis]); hi = max(hi, a.size[axis])
    return lo...max(lo, hi)
  }
}
