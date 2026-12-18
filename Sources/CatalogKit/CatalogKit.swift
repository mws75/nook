import DesignCore
import Foundation
import GeometryKit
import simd

public enum BuiltInCatalog {
  /// Every built-in asset, with stable ids across launches. The plain version of each type comes first, then styled variants.
  public static let assets: [Asset] = {
    let basics = Reference.all.compactMap { r in TypeInfo.all[r.id].map { make(r, $0) } }
    let byType = Dictionary(basics.map { ($0.type ?? "", $0) }, uniquingKeysWith: { a, _ in a })
    return basics + Variant.all.compactMap { v in byType[v.type].map(v.apply) }
  }()
  private static let firstOfType = Dictionary(assets.map { ($0.type ?? "", $0) }, uniquingKeysWith: { a, _ in a })
  /// The plain version of a type.
  public static func asset(type: String) -> Asset? { firstOfType[type] }

  /// Channel that a photo should cover when an asset is made from a picture: the print on framed art, the pile of a rug, fabric elsewhere.
  public static func imageChannel(type: String) -> String { ["wall_art", "photo_frame"].contains(type) ? Channel.picture : Channel.body }

  /// Best matches first. Every word must match something: name, synonym, room, category, style, colour or material.
  public static func search(_ text: String, in assets: [Asset]) -> [Asset] { AssetSearch.run(text, assets) }

  private static func make(_ r: Reference, _ t: TypeInfo) -> Asset {
    var lo = r.min_cm.metres, size = r.typical_cm.metres, hi = r.max_cm.metres
    if let f = t.height { lo.y = f.min; size.y = f.typical; hi.y = f.max }
    let category = AssetCategory(rawValue: r.category) ?? .decor, support = Support(rawValue: r.placement) ?? .floor
    let defaults = Dictionary(FurnitureBuilder.options(for: r.id).map { ($0.id, $0.standard) }, uniquingKeysWith: { a, _ in a })
    let mount: Double = switch support {
    case .ceiling: max(0, ceiling - size.y)
    case .wall: t.centre.map { $0 - size.y / 2 } ?? (r.mount_bottom_cm ?? 120) / 100
    default: 0
    }
    return Asset(id: stableID(r.id), name: t.name ?? r.name, category: category, source: .parametric(type: r.id, options: defaults), size: size,
                 minSize: simd_min(lo, size), maxSize: simd_max(hi, size), support: support, mountHeight: mount,
                 backToWall: t.backToWall || support == .wall, frontClearance: (r.front_clearance_cm ?? 0) / 100, rooms: t.rooms, tags: t.tags, finishes: t.finishes)
  }
  /// Ceiling height that default ceiling mounts assume; `Wall` uses the same.
  static let ceiling = 2.6

  /// The same id for the same name, on every launch and every Mac.
  static func stableID(_ name: String) -> UUID {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in "nook.catalog.\(name)".utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
    var g = SplitMix64(seed: h)
    let a = g.next(), b = g.next()
    func byte(_ v: UInt64, _ k: Int) -> UInt8 { UInt8(truncatingIfNeeded: v >> (8 * UInt64(k))) }
    return UUID(uuid: (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6) & 0x0f | 0x80, byte(a, 7),
                       byte(b, 0) & 0x3f | 0x80, byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7)))
  }
}

/// One entry of furniture-reference.json.
struct Reference: Decodable {
  struct Size: Decodable { var w, d, h: Double
    var metres: Vec3 { [w / 100, h / 100, d / 100] } }
  var id, name, category, placement, footprint: String
  var typical_cm, min_cm, max_cm: Size
  var mount_bottom_cm, front_clearance_cm: Double?

  static let all: [Reference] = {
    let file = "furniture-reference.json", packaged = Bundle.main.resourceURL?.appending(path: "Nook_CatalogKit.bundle")
    // Bundle.module does not look inside a hand-made app's Contents/Resources, and traps when it finds nothing.
    let url = packaged.flatMap { b in [b.appending(path: file), b.appending(path: "Contents/Resources/\(file)")].first { FileManager.default.fileExists(atPath: $0.path) } }
      ?? Bundle.module.url(forResource: "furniture-reference", withExtension: "json")
    guard let url, let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([Reference].self, from: data) else {
      assertionFailure("Catalog data is missing"); return []
    }
    return list
  }()
}
