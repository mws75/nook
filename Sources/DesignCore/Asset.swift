import Foundation
import simd

public enum AssetCategory: String, Codable, Sendable, CaseIterable {
  case seating, tables, beds, storage, lighting, rugs, plants, decor, kitchen, appliances, bath, electronics
}

/// What an item rests on.
public enum Support: String, Codable, Sendable, CaseIterable { case floor, surface, wall, ceiling, rug }

public enum AssetSource: Hashable, Codable, Sendable {
  /// `type` is a furniture-reference.json id such as "sofa_3seat". `options` picks variants, e.g. ["arms": "track"].
  case parametric(type: String, options: [String: String])
  /// Imported USDZ, scaled to the asset's size.
  case model(file: String)
  /// Built from simple parts, as made from photos. Stretched to the asset's size.
  case recipe(Recipe)
}

/// A piece of furniture or decor. A value: placing one copies it, so later library edits never reach placed items.
public struct Asset: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var name: String
  public var category: AssetCategory
  public var source: AssetSource
  /// Width, height, depth in metres.
  public var size: Vec3
  public var minSize: Vec3
  public var maxSize: Vec3
  public var support: Support
  /// Default height of the base above the floor, for wall and ceiling items.
  public var mountHeight: Double
  public var backToWall: Bool
  /// Free depth wanted in front, in metres.
  public var frontClearance: Double
  /// Rooms it belongs in; empty means any.
  public var rooms: [RoomKind]
  public var tags: [String]
  /// Material channels, usually at most four: "body", "legs", "fabric"...
  public var finishes: [String: Finish]
  public var price: Double?
  public var link: String?
  public var notes: String

  public init(id: UUID = UUID(), name: String, category: AssetCategory, source: AssetSource, size: Vec3, minSize: Vec3? = nil, maxSize: Vec3? = nil,
              support: Support = .floor, mountHeight: Double = 0, backToWall: Bool = false, frontClearance: Double = 0,
              rooms: [RoomKind] = [], tags: [String] = [], finishes: [String: Finish] = [:], price: Double? = nil, link: String? = nil, notes: String = "") {
    self.id = id; self.name = name; self.category = category; self.source = source; self.size = size
    self.minSize = minSize ?? size * 0.5; self.maxSize = maxSize ?? size * 2
    self.support = support; self.mountHeight = mountHeight; self.backToWall = backToWall; self.frontClearance = frontClearance
    self.rooms = rooms; self.tags = tags; self.finishes = finishes; self.price = price; self.link = link; self.notes = notes
  }
  /// Parametric type id, or nil for imported models.
  public var type: String? { if case .parametric(let t, _) = source { t } else { nil } }
  public var recipe: Recipe? { if case .recipe(let r) = source { r } else { nil } }
  /// Kitchen, bath and laundry things that belong on a floor plan.
  public var isFixture: Bool { [.kitchen, .appliances, .bath].contains(category) && (support == .floor || support == .wall) }
  /// Every blob this asset refers to.
  public var files: Set<String> {
    var f = Set(finishes.values.compactMap(\.image))
    if case .model(let file) = source { f.insert(file) }
    if let m = recipe?.mesh { f.insert(m) }
    return f
  }
}

public struct PlacedItem: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var asset: Asset
  /// Centre of the footprint on the plan.
  public var position: Vec2
  /// Height of the item's base above the floor.
  public var elevation: Double
  /// Radians; see `Geo.rotate`.
  public var rotation: Double
  /// Item this one sits on. It moves with its parent; its own position is still absolute.
  public var parent: UUID?
  public var locked: Bool
  /// Put there as part of the floor plan. Generating a room works around it. Missing in older files.
  public var builtIn: Bool?
  public init(id: UUID = UUID(), asset: Asset, position: Vec2, elevation: Double? = nil, rotation: Double = 0, parent: UUID? = nil, locked: Bool = false) {
    self.id = id; self.asset = asset; self.position = position; self.elevation = elevation ?? asset.mountHeight
    self.rotation = rotation; self.parent = parent; self.locked = locked
  }
  public var footprint: Footprint { Footprint(center: position, half: [asset.size.x / 2, asset.size.z / 2], rotation: rotation) }
}

/// Axis-aligned box in item space: origin at the footprint centre on the base, +z is the front.
public struct LocalBox: Hashable, Codable, Sendable {
  public var min: Vec3, max: Vec3
  public init(min: Vec3, max: Vec3) { self.min = min; self.max = max }
}

/// Collision boxes and the flat tops things can be put on. Produced by GeometryKit, consumed by LayoutKit.
public struct ItemShape: Hashable, Sendable {
  public var boxes: [LocalBox]
  /// Flat boxes: `min.y == max.y` is the surface height.
  public var surfaces: [LocalBox]
  public init(boxes: [LocalBox], surfaces: [LocalBox] = []) { self.boxes = boxes; self.surfaces = surfaces }
  /// One box filling the asset's size.
  public static func bounding(_ a: Asset) -> ItemShape {
    ItemShape(boxes: [LocalBox(min: [-a.size.x / 2, 0, -a.size.z / 2], max: [a.size.x / 2, a.size.y, a.size.z / 2])])
  }
}
public typealias ShapeProvider = @Sendable (Asset) -> ItemShape
