import DesignCore
import Foundation
import GeometryKit

/// Plain words and symbols for model values.
extension AssetCategory {
  var title: String {
    switch self {
    case .seating: "Seating"; case .tables: "Tables"; case .beds: "Beds"; case .storage: "Storage"; case .lighting: "Lighting"; case .rugs: "Rugs"
    case .plants: "Plants"; case .decor: "Decor"; case .kitchen: "Kitchen"; case .appliances: "Appliances"; case .bath: "Bath"; case .electronics: "Electronics"
    }
  }
  var icon: String {
    switch self {
    case .seating: "sofa"; case .tables: "table.furniture"; case .beds: "bed.double"; case .storage: "cabinet"; case .lighting: "lamp.desk"; case .rugs: "square.dashed"
    case .plants: "leaf"; case .decor: "photo.artframe"; case .kitchen: "sink"; case .appliances: "refrigerator"; case .bath: "bathtub"; case .electronics: "tv"
    }
  }
}
extension RoomKind {
  var title: String {
    switch self {
    case .living: "Living"; case .bedroom: "Bedroom"; case .dining: "Dining"; case .kitchen: "Kitchen"; case .bathroom: "Bathroom"
    case .office: "Office"; case .hallway: "Hallway"; case .closet: "Closet"; case .other: "Other"
    }
  }
  var icon: String {
    switch self {
    case .living: "sofa"; case .bedroom: "bed.double"; case .dining: "fork.knife"; case .kitchen: "frying.pan"; case .bathroom: "shower"
    case .office: "desktopcomputer"; case .hallway: "door.left.hand.open"; case .closet: "hanger"; case .other: "square.grid.2x2"
    }
  }
}
extension MaterialKind { var title: String { self == .glow ? "Light" : rawValue.capitalized } }
extension ColorRole {
  var title: String { switch self { case .walls: "Walls"; case .floor: "Floor"; case .largeFurniture: "Large furniture"; case .accent: "Accent"; case .secondAccent: "Second accent" } }
}
extension Support {
  var title: String { switch self { case .floor: "Floor"; case .surface: "On a table or shelf"; case .wall: "Wall"; case .ceiling: "Ceiling"; case .rug: "Flat on the floor, like a rug" } }
}

enum Words {
  /// "back_legs" or "backLegs" to "Back legs".
  static func plain(_ key: String) -> String {
    var s = ""
    for c in key { if c == "_" || c == "-" { s += " " } else if c.isUppercase { s += " " + c.lowercased() } else { s.append(c) } }
    return s.prefix(1).uppercased() + s.dropFirst()
  }
  static func size(_ s: Vec3, _ u: UnitSystem) -> String { [s.x, s.z, s.y].map { Length.format($0, u) }.joined(separator: " × ") }
  static func longSize(_ s: Vec3, _ u: UnitSystem) -> String {
    "\(Length.format(s.x, u)) wide, \(Length.format(s.z, u)) deep, \(Length.format(s.y, u)) high"
  }
  static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
  static func time(_ h: Double) -> String {
    let m = Int((h * 60).rounded()) % 1440
    return "\((m / 60 + 11) % 12 + 1):\(String(format: "%02d", m % 60)) \(m < 720 ? "AM" : "PM")"
  }
}

/// Material channels in a sensible order, most visible first.
enum Channels {
  private static let order = [Channel.picture, Channel.body, Channel.bedding, Channel.seat, Channel.top, Channel.shade, Channel.leaves, Channel.screen, Channel.mirror, Channel.glass,
                              Channel.accent, Channel.second, Channel.hair, Channel.eyes, Channel.makeup, Channel.skin, Channel.lashes, Channel.eyeWhite, Channel.linen, Channel.border, Channel.mat, Channel.books, Channel.paper, Channel.legs, Channel.hardware, Channel.soil, Channel.glow]
  static func ordered(_ a: Asset) -> [String] {
    // Finishes can include parts the current style doesn't have; only offer what is visible.
    let visible = Set(FurnitureBuilder.build(a).filter { !$0.indices.isEmpty }.map(\.channel))
    let keys = visible.isEmpty ? Array(a.finishes.keys) : a.finishes.keys.filter(visible.contains)
    return keys.sorted { (order.firstIndex(of: $0) ?? 9, $0) < (order.firstIndex(of: $1) ?? 9, $1) }
  }
  static func title(_ key: String, _ a: Asset) -> String {
    if let t = a.recipe?.titles[key] { return t }
    return switch key {
    case Channel.body where a.type == "doll" || a.type == "fashion_doll": "Outfit"
    case Channel.second where a.type == "doll" || a.type == "fashion_doll": "Second outfit color"
    case Channel.accent where a.type == "doll" || a.type == "fashion_doll": "Shoes and accessories"
    case Channel.eyeWhite: "Whites of the eyes"
    case Channel.second: "Second accent"
    case Channel.leaves where a.type == "globe": "Land"
    case Channel.body: ["wall_art", "photo_frame"].contains(a.type) ? "Frame" : a.category == .rugs ? "Rug" : a.category == .plants ? "Pot" : "Main"
    case Channel.accent: a.category == .beds ? "Blanket" : a.category == .seating ? "Cushions" : "Accent"
    case Channel.linen: "Sheets and pillows"
    case Channel.bedding: "Duvet"
    case Channel.hardware: "Handles and metal"
    case Channel.glow: "Light"
    default: Words.plain(key)
    }
  }
}

/// Ready-made finishes offered for each material.
enum FinishPresets {
  static func all(_ k: MaterialKind) -> [(name: String, finish: Finish)] {
    let c: [(String, String)] = switch k {
    case .paint: [("Warm white", "#F4F0E8"), ("Linen", "#E8DFD0"), ("Greige", "#CFC6B8"), ("Sage", "#A9B79C"), ("Dusty blue", "#9DB2BF"), ("Clay", "#C98E6D"), ("Forest", "#3F5B4B"), ("Navy", "#2E3F56"), ("Blush", "#E5C4B8"), ("Mustard", "#D3A63C"), ("Plum", "#6A4559"), ("Charcoal", "#3B3F42")]
    case .fabric, .velvet, .carpet: [("Oatmeal", "#DCD2C0"), ("Cream", "#F0E9DC"), ("Stone", "#B7B1A6"), ("Slate", "#6B747B"), ("Olive", "#7C7F55"), ("Teal", "#3E7C7C"), ("Rust", "#B4593A"), ("Ochre", "#CF9B3B"), ("Rose", "#C98D8B"), ("Forest", "#37543F"), ("Navy", "#2D3E59"), ("Charcoal", "#3C3E42")]
    case .leather: [("Cognac", "#A35F33"), ("Tan", "#C08A58"), ("Chestnut", "#6F4029"), ("Cream", "#E7DCC9"), ("Olive", "#5F6143"), ("Black", "#2A2725")]
    case .wood: [("Birch", "#E3CCA6"), ("Oak", "#C19A6B"), ("Ash", "#D6C3A5"), ("Teak", "#A8713F"), ("Cherry", "#8E4B32"), ("Walnut", "#6B4A34"), ("Wenge", "#3F2F28"), ("Painted white", "#F1EEE8"), ("Black stain", "#2B2927")]
    case .metal: [("Brass", "#C6A052"), ("Brushed steel", "#B4B8BB"), ("Chrome", "#D9DDE0"), ("Copper", "#B8734A"), ("Bronze", "#6E5638"), ("Black", "#26282A"), ("White", "#EEEEEC")]
    case .glass: [("Clear", "#DCEAEC"), ("Smoke", "#6F777A"), ("Amber", "#C98B3F"), ("Green", "#8FB39D")]
    case .ceramic, .tile: [("White", "#F3F2EE"), ("Sand", "#D9CBB4"), ("Terracotta", "#BF6E4B"), ("Sage", "#9DAF97"), ("Ink blue", "#34495E"), ("Gray", "#A8ACAD"), ("Black", "#2D2E30")]
    case .stone: [("Carrara", "#E8E7E3"), ("Travertine", "#D8C8AE"), ("Concrete", "#A9A8A3"), ("Slate", "#565C60"), ("Green marble", "#3D5A4C"), ("Black", "#2A2A2B")]
    case .plastic: [("White", "#F2F2F0"), ("Gray", "#9A9EA1"), ("Black", "#2A2C2E"), ("Red", "#BF3B34"), ("Yellow", "#E2B53A"), ("Blue", "#3C6E9F")]
    case .foliage: [("Leaf", "#5B7F4A"), ("Deep green", "#34573B"), ("Olive", "#87905A"), ("Silver green", "#9CAD97"), ("Burgundy", "#6E3540")]
    case .mirror: [("Silver", "#E4E9EB"), ("Bronze", "#B79E82"), ("Smoke", "#7B8286")]
    case .glow: [("Candle", "#FFC98A"), ("Warm", "#FFE0B5"), ("Neutral", "#FFF1DE"), ("Daylight", "#EAF2FF")]
    case .paper: [("White", "#FAF8F3"), ("Natural", "#EADFC9"), ("Kraft", "#C7A57C"), ("Blush", "#EBCFC4"), ("Black", "#2C2B2A")]
    }
    return c.compactMap { n, h in RGB(hex: h).map { (n, Finish($0, k)) } }
  }
  static let walls: [MaterialKind] = [.paint, .paper, .wood, .tile, .stone]
  static let floors: [MaterialKind] = [.wood, .carpet, .tile, .stone, .paint]
}
