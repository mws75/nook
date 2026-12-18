import DesignCore
import Foundation
import simd

/// Colours a design from a palette: roughly 60% walls and floor, 30% large furniture, 10% accents.
public enum PaletteApplier {
  /// Recolours walls, floors and unlocked items. `room` nil means the whole home.
  public static func apply(_ palette: Palette, to design: inout Design, plan: FloorPlan, room: UUID?) {
    guard !palette.swatches.isEmpty else { return }
    let scheme = Scheme(palette), rooms = plan.rooms.filter { room == nil || $0.id == room }
    guard room == nil || !rooms.isEmpty else { return }
    let polygons = rooms.map(plan.polygon)

    for s in plan.segments {
      for side in WallSide.allCases where faces(s, side, polygons) || plan.rooms.isEmpty {
        design.wallFinishes[Design.wallKey(s.id, side)] = Finish(scheme.walls, .paint)
      }
    }
    for r in rooms { design.floorFinishes[r.id.uuidString] = scheme.floor(r.kind, current: design.floorFinishes[r.id.uuidString]) }

    var variant = 0
    for i in design.items.indices where room == nil || polygons.contains(where: { Geo.contains($0, design.items[i].position) }) {
      if !design.items[i].locked { design.items[i].asset = scheme.recolour(design.items[i].asset, variant: variant) }
      variant += 1
    }
    if room == nil { design.palette = palette }
  }

  /// One asset in the palette's colours. `variant` alternates the two accents across small items.
  public static func recoloured(_ asset: Asset, with palette: Palette, variant: Int = 0) -> Asset {
    palette.swatches.isEmpty ? asset : Scheme(palette).recolour(asset, variant: variant)
  }

  /// True when this side of the wall looks into one of the rooms.
  private static func faces(_ s: WallSegment, _ side: WallSide, _ rooms: [[Vec2]]) -> Bool {
    let out = s.normal(side) * (s.thickness / 2 + 0.02)
    return [0.25, 0.5, 0.75].contains { t in let p = s.point(at: s.length * t) + out; return rooms.contains { Geo.contains($0, p) } }
  }
}

/// Palette colours adjusted so each surface stays believable and stands out from its neighbours.
struct Scheme {
  let walls: RGB, wood: RGB, floorBase: RGB, large: RGB, accent: RGB, second: RGB, rug: RGB, textile: RGB

  init(_ p: Palette) {
    let w = (p[.walls] ?? p.swatches.max { $0.color.oklab.x < $1.color.oklab.x }?.color ?? Design.defaultWall.color).oklab
    walls = RGB(oklab: w)
    let floor = Self.asWood((p[.floor] ?? Design.defaultFloor.color).oklab)
    floorBase = RGB(oklab: floor)
    // Furniture wood sits apart from the floor so it does not vanish into it.
    wood = RGB(oklab: Self.asWood([floor.x > 0.58 ? floor.x - 0.15 : floor.x + 0.15, floor.y, floor.z]))
    let l = Self.apart(Self.apart((p[.largeFurniture] ?? RGB(oklab: [w.x - 0.22, w.y, w.z])).oklab, from: w, by: 0.13), from: floor, by: 0.08)
    large = RGB(oklab: l)
    // With no accent in the palette, a deeper tone of the furniture colour keeps the room calm.
    let a = (p[.accent] ?? p[.secondAccent])?.oklab ?? Lab(l.x > 0.5 ? l.x - 0.2 : l.x + 0.2, l.y, l.z)
    accent = RGB(oklab: Self.apart(a, from: l, by: 0.1))
    second = RGB(oklab: Self.apart(p[.secondAccent]?.oklab ?? (a + l) / 2, from: l, by: 0.08))
    // Rugs cover a lot of floor, so they only hint at the second accent.
    let r = w * 0.65 + second.oklab * 0.35
    rug = RGB(oklab: Self.apart([r.x, r.y * 0.8, r.z * 0.8], from: floor, by: 0.12))
    textile = RGB(oklab: [min(0.95, max(0.8, w.x)), w.y * 0.7, w.z * 0.7])
  }

  /// Moves lightness away from `other` until the two are at least `gap` apart.
  static func apart(_ c: Lab, from other: Lab, by gap: Double) -> Lab {
    guard simd_distance(c, other) < gap else { return c }
    let flat = (c.y - other.y) * (c.y - other.y) + (c.z - other.z) * (c.z - other.z)
    let need = max(0, gap * gap - flat).squareRoot()
    let up = other.x + need, down = other.x - need
    let goUp = c.x >= other.x ? up <= 0.95 : down < 0.18
    return [goUp ? up : down, c.y, c.z]
  }

  /// Nearest colour that could be real timber, from pale ash to dark walnut.
  static func asWood(_ c: Lab) -> Lab {
    let hue = c.chroma < 0.012 ? 70 : min(82, max(48, c.hue > 260 ? 48 : c.hue)), chroma = min(0.095, max(0.028, c.chroma))
    return [min(0.84, max(0.34, c.x)), chroma * cos(hue * .pi / 180), chroma * sin(hue * .pi / 180)]
  }

  func floor(_ kind: RoomKind, current: Finish?) -> Finish {
    let w = walls.oklab, f = floorBase.oklab
    switch current?.kind ?? (kind == .bathroom ? .tile : .wood) {
    case .wood: return Finish(floorBase, .wood)
    case .carpet: return Finish(rug, .carpet)
    case let k where [.tile, .stone, .ceramic].contains(k):
      let mix = w * 0.5 + f * 0.5
      return Finish(RGB(oklab: [min(0.88, max(0.45, mix.x)), mix.y * 0.4, mix.z * 0.4]), k)
    case let k: return Finish(floorBase, k)
    }
  }

  /// Toys and the like look wrong in two palette colours.
  private static let ownColors: Set = ["doll", "fashion_doll", "teddy_bear", "toy_robot", "toy_blocks", "dollhouse", "board_games", "chess_set", "guitar", "globe", "fruit_bowl", "candles", "candlesticks"]
  func recolour(_ asset: Asset, variant: Int) -> Asset {
    // Their real colours are white goods, screens and leaves, not decor.
    if asset.recipe != nil { return asset } // made to match something real
    if [.appliances, .bath, .electronics].contains(asset.category) || Self.ownColors.contains(asset.type ?? "") { return asset }
    var a = asset
    for channel in a.finishes.keys.sorted() {
      guard let f = a.finishes[channel], f.image == nil, let c = color(asset, channel.lowercased(), f, variant) else { continue }
      a.finishes[channel]?.color = c
    }
    return a
  }

  /// Nil leaves the channel as it is.
  private func color(_ a: Asset, _ channel: String, _ f: Finish, _ variant: Int) -> RGB? {
    func has(_ words: String...) -> Bool { words.contains { channel.contains($0) } }
    let type = a.type ?? "", pop = variant.isMultiple(of: 2) ? accent : second
    switch f.kind {
    case .wood: return wood
    case .metal, .glass, .mirror, .glow, .foliage, .stone, .tile: return nil
    case .fabric, .velvet, .leather, .carpet, .paper, .paint, .plastic, .ceramic: break
    }
    if has("screen", "soil", "bulb") { return nil }
    switch a.category {
    case .rugs: return has("border", "accent", "pattern", "stripe") ? second : rug
    case .plants: return has("pot", "planter", "body") ? pop : nil
    case .lighting: return has("shade") ? textile : has("body", "base") ? pop : nil
    case .beds:
      if has("throw", "blanket", "accent") { return accent }
      return has("bedding", "duvet", "linen", "sheet", "pillow", "mattress") ? textile : large
    case .seating:
      if has("pillow", "cushion_accent", "throw") { return accent }
      if f.kind == .paint || f.kind == .plastic { return has("leg", "base", "frame") ? nil : large }
      if type.contains("accent") || type == "pouf" || type == "ottoman" { return accent }
      if type == "armchair" || type == "rocking_chair" || type.contains("bench") { return second }
      return large
    case .decor:
      if type == "curtains" { return textile }
      if type == "room_divider" || has("mat", "page", "face") { return textile }
      return pop
    case .storage, .kitchen, .tables:
      // Painted cabinets cover a lot of wall: a quiet tone between the walls and the furniture.
      return RGB(oklab: Self.apart(walls.oklab * 0.6 + large.oklab * 0.4, from: walls.oklab, by: 0.06))
    case .appliances, .bath, .electronics: return nil
    }
  }
}
