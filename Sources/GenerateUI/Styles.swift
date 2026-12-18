import CatalogKit
import DesignCore
import GeometryKit

extension DesignStyle {
  var title: String {
    switch self {
    case .modern: "Modern"; case .minimalist: "Minimalist"; case .scandinavian: "Scandinavian"; case .midCentury: "Mid-century"; case .industrial: "Industrial"; case .bohemian: "Bohemian"
    case .traditional: "Traditional"; case .farmhouse: "Farmhouse"; case .japandi: "Japandi"; case .coastal: "Coastal"; case .maximalist: "Maximalist"; case .eclectic: "Eclectic"
    }
  }
  /// Colours that suit the style when there is no moodboard: walls, floor, large furniture, accent, second accent.
  var palette: Palette {
    let c: [RGB] = switch self {
    case .modern: [RGB("#F0EEEA"), RGB("#B08D67"), RGB("#8C979B"), RGB("#C8663F"), RGB("#39505E")]
    case .minimalist: [RGB("#F5F3EF"), RGB("#CBB294"), RGB("#CFC8BC"), RGB("#8A8378"), RGB("#B9AE9D")]
    case .scandinavian: [RGB("#F4F2EC"), RGB("#D3B68C"), RGB("#A9B6B5"), RGB("#D9A441"), RGB("#5F7F8C")]
    case .midCentury: [RGB("#F2E9D8"), RGB("#9A6B43"), RGB("#4F7566"), RGB("#D98032"), RGB("#C9A227")]
    case .industrial: [RGB("#DEDAD4"), RGB("#7C5C45"), RGB("#5B5F63"), RGB("#A8552F"), RGB("#2F3A40")]
    case .bohemian: [RGB("#F3E7D6"), RGB("#B07F52"), RGB("#B9694C"), RGB("#2F7472"), RGB("#D9A13B")]
    case .traditional: [RGB("#EEE6D6"), RGB("#80553A"), RGB("#5F7459"), RGB("#8E3B3B"), RGB("#B99A5B")]
    case .farmhouse: [RGB("#F3EEE3"), RGB("#A97C50"), RGB("#B8BFB2"), RGB("#5E7488"), RGB("#B5654A")]
    case .japandi: [RGB("#EDE7DC"), RGB("#B99872"), RGB("#A59A88"), RGB("#5C6B5B"), RGB("#8C5E45")]
    case .coastal: [RGB("#F3F5F3"), RGB("#D6BF9B"), RGB("#9FBBC8"), RGB("#2F6690"), RGB("#E0A984")]
    case .maximalist: [RGB("#E7D3C4"), RGB("#7A4B32"), RGB("#1F6F68"), RGB("#D1495B"), RGB("#EDAE49")]
    case .eclectic: [RGB("#F0EADF"), RGB("#A87F58"), RGB("#6C5B7B"), RGB("#E08E45"), RGB("#3E8E7E")]
    }
    return Palette(name: "\(title) colors", swatches: zip(c, [ColorRole.walls, .floor, .largeFurniture, .accent, .secondAccent]).map { Swatch(color: $0, role: $1, weight: 0.2) })
  }
  /// Preferred look of parametric furniture, as option id to choice ids in order of liking.
  private var look: [String: [String]] {
    switch self {
    case .modern: ["arms": ["track"], "legs": ["metal", "square"], "front": ["flat"], "handles": ["bar"], "headboard": ["padded"], "shade": ["dome", "drum"], "border": ["band"]]
    case .minimalist: ["arms": ["slim", "track"], "legs": ["plinth", "square"], "back": ["tight", "panel"], "pillows": ["no"], "front": ["flat"], "handles": ["none"], "headboard": ["none", "panel"], "blanket": ["no"], "border": ["none"], "shade": ["globe"]]
    case .scandinavian: ["legs": ["tapered"], "back": ["cushions", "spindle"], "front": ["flat"], "handles": ["knob"], "headboard": ["slats", "panel"], "shade": ["cone", "drum"], "base": ["tripod", "legs"], "corners": ["round"]]
    case .midCentury: ["arms": ["slim"], "legs": ["tapered"], "back": ["channel", "panel"], "front": ["fluted"], "handles": ["none"], "headboard": ["panel"], "shade": ["globe"], "shape": ["shell"], "corners": ["round"], "base": ["tulip", "tripod"]]
    case .industrial: ["arms": ["track"], "legs": ["metal", "hairpin"], "front": ["flat"], "handles": ["bar"], "headboard": ["panel", "slats"], "shade": ["cone", "dome"], "corners": ["square"], "brackets": ["yes"], "border": ["none"]]
    case .bohemian: ["arms": ["round"], "legs": ["hairpin", "block"], "back": ["cushions", "spindle"], "headboard": ["arch"], "shade": ["drum", "dome"], "border": ["fringe"], "shape": ["knit", "arch"], "blanket": ["yes"]]
    case .traditional: ["arms": ["round"], "legs": ["block", "square"], "front": ["shaker"], "handles": ["knob"], "headboard": ["padded"], "shade": ["drum"], "back": ["cushions", "padded"], "shape": ["wing"], "style": ["freestanding"], "base": ["column", "pedestal"]]
    case .farmhouse: ["arms": ["round"], "legs": ["panel", "block", "square"], "front": ["shaker"], "handles": ["knob"], "headboard": ["slats", "panel"], "back": ["cushions", "ladder"], "shade": ["drum", "dome"], "corners": ["square"]]
    case .japandi: ["arms": ["track", "slim"], "legs": ["plinth", "square"], "pillows": ["no"], "front": ["fluted"], "handles": ["none"], "headboard": ["slats"], "back": ["tight", "spindle"], "shade": ["globe", "drum"], "border": ["none"], "corners": ["round"]]
    case .coastal: ["arms": ["round"], "legs": ["block", "tapered"], "front": ["shaker"], "handles": ["knob"], "headboard": ["panel"], "shade": ["drum"], "border": ["band"], "back": ["cushions", "ladder"]]
    case .maximalist: ["arms": ["round"], "legs": ["tapered"], "back": ["channel", "padded"], "front": ["fluted"], "handles": ["knob"], "headboard": ["arch"], "shade": ["globe"], "border": ["fringe"], "pillows": ["yes"], "shape": ["barrel", "arch"]]
    case .eclectic: ["arms": ["round"], "legs": ["tapered"], "back": ["cushions", "spindle"], "headboard": ["arch"], "shade": ["globe"], "border": ["fringe"], "shape": ["barrel", "arch"]]
    }
  }
  /// The catalog piece of this type that suits the style best, adjusted to it.
  func dress(_ type: String, from saved: [Asset]) -> Asset? {
    if let mine = saved.first(where: { $0.type == type && $0.tags.contains(rawValue) }) ?? saved.first(where: { $0.type == type }) { return mine }
    let all = BuiltInCatalog.assets.filter { $0.type == type && $0.support == BuiltInCatalog.asset(type: type)?.support }
    guard var a = all.first(where: { $0.tags.first == rawValue }) ?? all.first(where: { $0.tags.contains(rawValue) }) ?? BuiltInCatalog.asset(type: type) else { return nil }
    guard case .parametric(let t, var o) = a.source else { return a }
    // Pieces that were not made for the style are nudged towards it.
    if a.tags.first != rawValue {
      for option in FurnitureBuilder.options(for: t) { if let c = look[option.id]?.first(where: { c in option.choices.contains { $0.id == c } }) { o[option.id] = c } }
      a.source = .parametric(type: t, options: o)
    }
    return a
  }
}

extension RoomKind {
  var title: String {
    switch self { case .living: "Living room"; case .bedroom: "Bedroom"; case .dining: "Dining room"; case .kitchen: "Kitchen"; case .bathroom: "Bathroom"; case .office: "Office"; case .hallway: "Hallway"; case .closet: "Closet"; case .other: "Room" }
  }
  var icon: String {
    switch self { case .living: "sofa"; case .bedroom: "bed.double"; case .dining: "fork.knife"; case .kitchen: "refrigerator"; case .bathroom: "bathtub"; case .office: "desktopcomputer"; case .hallway: "door.left.hand.open"; case .closet: "hanger"; case .other: "square.dashed" }
  }
}
extension ColorRole {
  var title: String { switch self { case .walls: "Walls"; case .floor: "Floor"; case .largeFurniture: "Large furniture"; case .accent: "Accent"; case .secondAccent: "Second accent" } }
}
