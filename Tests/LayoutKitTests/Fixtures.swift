import DesignCore
import Foundation
import simd

/// Assets built from the reference data, so these tests do not depend on the catalog.
enum Fix {
  nonisolated(unsafe) static let reference: [String: [String: Any]] = {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard let d = try? Data(contentsOf: root.appending(path: "docs/research/furniture-reference.json")), let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [:] }
    return Dictionary(a.compactMap { r in (r["id"] as? String).map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
  }()
  static func asset(_ type: String, w: Double? = nil, d: Double? = nil, h: Double? = nil) -> Asset {
    guard let r = reference[type], let t = r["typical_cm"] as? [String: Double] else { fatalError("no \(type)") }
    func v(_ k: String, _ axis: String) -> Double { ((r[k] as? [String: Double])?[axis] ?? 10) / 100 }
    let place = r["placement"] as? String ?? "floor"
    let free: Set = ["dining_table_4", "dining_table_6", "dining_table_8", "dining_table_round", "coffee_table_rect", "coffee_table_round", "dining_chair", "office_chair", "bar_stool", "armchair", "accent_chair",
                     "ottoman", "pouf", "kitchen_island", "room_divider", "side_table", "floor_lamp", "arc_lamp", "plant_medium", "plant_tree", "bench_dining", "coat_rack", "rocking_chair", "recliner"]
    return Asset(name: r["name"] as? String ?? type, category: AssetCategory(rawValue: r["category"] as? String ?? "") ?? .decor, source: .parametric(type: type, options: [:]),
                 size: [w ?? (t["w"] ?? 50) / 100, h ?? (t["h"] ?? 50) / 100, d ?? (t["d"] ?? 50) / 100],
                 minSize: [v("min_cm", "w"), v("min_cm", "h"), v("min_cm", "d")], maxSize: [v("max_cm", "w"), v("max_cm", "h"), v("max_cm", "d")],
                 support: Support(rawValue: place) ?? .floor, mountHeight: (r["mount_bottom_cm"] as? Double ?? 0) / 100, backToWall: place == "floor" && !free.contains(type),
                 frontClearance: (r["front_clearance_cm"] as? Double ?? 0) / 100)
  }
  /// Tables are a top on legs, with a surface; low storage has a top surface.
  static let shape: ShapeProvider = { a in
    let x = a.size.x / 2, y = a.size.y, z = a.size.z / 2
    let top = LocalBox(min: [-x, y, -z], max: [x, y, z])
    switch a.type ?? "" {
    case let t where t.hasPrefix("dining_table") || t == "desk" || t == "desk_compact":
      let legs = [(-x, -z), (x - 0.05, -z), (-x, z - 0.05), (x - 0.05, z - 0.05)].map { LocalBox(min: [$0.0, 0, $0.1], max: [$0.0 + 0.05, y, $0.1 + 0.05]) }
      return ItemShape(boxes: [LocalBox(min: [-x, y - 0.05, -z], max: [x, y, z])] + legs, surfaces: [top])
    case "dining_chair", "office_chair":
      return ItemShape(boxes: [LocalBox(min: [-x, 0, -z], max: [x, 0.46, z]), LocalBox(min: [-x, 0, -z], max: [x, y, -z + 0.06])])
    case "sectional_l":
      return ItemShape(boxes: [LocalBox(min: [-x, 0, -z], max: [x, y, -z + 0.95]), LocalBox(min: [x - 0.95, 0, -z], max: [x, 0.45, z])])
    case "desk_l":
      return ItemShape(boxes: [LocalBox(min: [-x, 0, -z], max: [x, y, -z + 0.6]), LocalBox(min: [x - 0.6, 0, -z], max: [x, y, z])], surfaces: [LocalBox(min: [-x, y, -z], max: [x, y, -z + 0.6])])
    case "nightstand", "side_table", "dresser", "sideboard", "console_table", "tv_stand", "chest_drawers", "coffee_table_rect", "coffee_table_round", "base_cabinet", "bath_vanity", "kitchen_island":
      return ItemShape(boxes: ItemShape.bounding(a).boxes, surfaces: [top])
    default: return .bounding(a)
    }
  }

  struct Door { var wall: Int, at: Double, kind: Opening.Kind = .door, width: Double? = nil, inward = true }
  /// A plan from a ring of corners given clockwise on screen (y down), so inside is wall side B. `at` runs 0...1 along a wall.
  static func plan(_ ring: [Vec2], kind: RoomKind = .living, _ doors: [Door], turn: Double = 0) -> FloorPlan {
    var p = FloorPlan()
    p.corners = ring.map { Corner(Geo.rotate($0, turn)) }
    p.walls = ring.indices.map { Wall(start: p.corners[$0].id, end: p.corners[($0 + 1) % ring.count].id) }
    p.openings = doors.map { d in
      Opening(wall: p.walls[d.wall].id, kind: d.kind, offset: simd_distance(ring[d.wall], ring[(d.wall + 1) % ring.count]) * d.at, width: d.width, swing: d.inward ? .b : .a)
    }
    p.rooms = [Room(name: kind.rawValue.capitalized, kind: kind, corners: p.corners.map(\.id))]
    return p
  }
  static func rect(_ w: Double, _ d: Double, kind: RoomKind = .living, _ doors: [Door] = [.init(wall: 2, at: 0.85), .init(wall: 0, at: 0.5, kind: .window, width: 1.6)], turn: Double = 0) -> FloorPlan {
    plan([[0, 0], [w, 0], [w, d], [0, d]], kind: kind, doors, turn: turn)
  }
  static func ell(kind: RoomKind = .living) -> FloorPlan {
    plan([[0, 0], [6, 0], [6, 3.2], [3.4, 3.2], [3.4, 5.6], [0, 5.6]], kind: kind,
         [.init(wall: 4, at: 0.3), .init(wall: 0, at: 0.4, kind: .window, width: 1.8), .init(wall: 1, at: 0.5, kind: .window)])
  }
}
