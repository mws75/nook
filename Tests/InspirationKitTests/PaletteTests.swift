import CoreGraphics
import DesignCore
import Foundation
import Testing
import simd
@testable import InspirationKit

@Suite struct PaletteTests {
  static let board: [(RGB, Double)] = [(RGB("#F2EDE4"), 0.45), (RGB("#8A9A86"), 0.25), (RGB("#B07A4A"), 0.18), (RGB("#2F3437"), 0.08), (RGB("#D1495B"), 0.04)]
  let images = [Draw.bands(board)]

  @Test func findsKnownColours() {
    let found = PaletteExtractor.clusters(images.map { Pixels.oklab($0, side: 160) })
    for (c, share) in Self.board {
      // The shading darkens every band by 5% on average.
      let truth = RGB(c.r * 0.95, c.g * 0.95, c.b * 0.95).oklab
      let best = found.min { simd_distance($0.color, truth) < simd_distance($1.color, truth) }!
      #expect(simd_distance(best.color, truth) < 0.02)
      #expect(abs(best.weight - share) < 0.02)
    }
  }
  @Test func assignsRoles() throws {
    let p = PaletteExtractor.extract(images, name: "Board")
    #expect((5...8).contains(p.swatches.count))
    #expect(Set(p.swatches.compactMap(\.role)) == Set(ColorRole.allCases))
    #expect(try #require(p[.walls]).oklab.x > 0.85)
    #expect(Lab.hueGap(try #require(p[.accent]).oklab.hue, RGB("#D1495B").oklab.hue) < 12)
    #expect(try #require(p[.floor]).oklab.isWoody)
    #expect(Lab.hueGap(try #require(p[.largeFurniture]).oklab.hue, RGB("#8A9A86").oklab.hue) < 15)
    #expect(!PaletteExtractor.isNeutral(p))
  }
  @Test func deterministic() {
    let a = PaletteExtractor.extract(images, name: ""), b = PaletteExtractor.extract(images, name: "")
    #expect(a.swatches.map(\.color.hex) == b.swatches.map(\.color.hex))
    #expect(a.swatches.map(\.role) == b.swatches.map(\.role))
  }
  @Test func neutralBoardSaysSo() {
    let p = PaletteExtractor.extract([Draw.bands([(RGB("#EDE9E2"), 0.5), (RGB("#A9825C"), 0.2), (RGB("#8C8880"), 0.2), (RGB("#37261C"), 0.1)])], name: "")
    #expect(PaletteExtractor.isNeutral(p))
    #expect(p[.accent] == nil && p[.walls] != nil && p[.floor] != nil && p[.largeFurniture] != nil)
    #expect(PaletteExtractor.suggestedAccents(for: p).count == 4)
  }
  @Test func eachImageCountsEqually() throws {
    // A small bright accent in one of five pale pictures survives.
    let pale = Draw.bands([(RGB("#EFEBE4"), 0.7), (RGB("#B9B4AA"), 0.3)])
    let blue = Draw.bands([(RGB("#EFEBE4"), 0.8), (RGB("#2F6DB5"), 0.2)])
    let p = PaletteExtractor.extract([pale, pale, pale, pale, blue], name: "")
    #expect(Lab.hueGap(try #require(p[.accent]).oklab.hue, RGB("#2F6DB5").oklab.hue) < 12)
  }
  @Test func flatAndEmptyBoards() {
    #expect(PaletteExtractor.extract([], name: "x").swatches.isEmpty)
    #expect(!PaletteExtractor.isNeutral(Palette(name: "", swatches: [])))
    for c in [RGB("#FFFFFF"), RGB("#000000"), RGB("#E02020")] {
      let p = PaletteExtractor.extract([Draw.bands([(c, 1)])], name: "")
      #expect((5...8).contains(p.swatches.count))
      #expect(p[.walls] != nil && p[.largeFurniture] != nil)
    }
    let clear = Draw.canvas(40, 40, alpha: true) { _ in }
    #expect(PaletteExtractor.extract([clear], name: "").swatches.isEmpty)
  }
}

@Suite struct ApplyTests {
  let palette = Palette(name: "Test", swatches: [
    Swatch(color: RGB("#F2EDE4"), role: .walls), Swatch(color: RGB("#B07A4A"), role: .floor), Swatch(color: RGB("#8A9A86"), role: .largeFurniture),
    Swatch(color: RGB("#D1495B"), role: .accent), Swatch(color: RGB("#2F6DB5"), role: .secondAccent)])

  /// Two 4 x 3 m rooms side by side, sharing the middle wall.
  static func plan() -> FloorPlan {
    var p = FloorPlan()
    p.corners = [[0, 0], [4, 0], [8, 0], [8, 3], [4, 3], [0, 3]].map { Corner($0) }
    let c = p.corners.map(\.id)
    p.walls = [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 0), (1, 4)].map { Wall(start: c[$0.0], end: c[$0.1]) }
    p.rooms = [Room(name: "Living", kind: .living, corners: [c[0], c[1], c[4], c[5]]), Room(name: "Bedroom", kind: .bedroom, corners: [c[1], c[2], c[3], c[4]])]
    return p
  }
  static func asset(_ type: String, _ category: AssetCategory, _ finishes: [String: Finish]) -> Asset {
    Asset(name: type, category: category, source: .parametric(type: type, options: [:]), size: [1, 1, 1], finishes: finishes)
  }
  static func design() -> Design {
    var d = Design(name: "d")
    let grey = RGB("#808080")
    let sofa = asset("sofa_3seat", .seating, ["fabric": Finish(grey, .fabric), "legs": Finish(RGB("#222222"), .metal)])
    d.items = [PlacedItem(asset: sofa, position: [2, 1.5]), PlacedItem(asset: sofa, position: [6, 1.5]), PlacedItem(asset: sofa, position: [2, 2], locked: true),
               PlacedItem(asset: asset("coffee_table_rect", .tables, ["body": Finish(grey, .wood)]), position: [2, 1]),
               PlacedItem(asset: asset("cushion", .decor, ["fabric": Finish(grey, .fabric)]), position: [1, 1]),
               PlacedItem(asset: asset("wall_art", .decor, ["art": Finish(grey, .paper, image: "a.png")]), position: [1, 1])]
    return d
  }

  @Test func wholeHome() {
    let plan = Self.plan(); var d = Self.design()
    PaletteApplier.apply(palette, to: &d, plan: plan, room: nil)
    #expect(d.palette == palette)
    #expect(d.wallFinishes.count == 8) // six outer walls on their inner side, the shared wall on both
    #expect(d.wallFinishes.values.allSatisfy { $0.color == RGB(oklab: palette[.walls]!.oklab) })
    #expect(d.floorFinishes.count == 2 && d.floorFinishes.values.allSatisfy { $0.kind == .wood && $0.color.oklab.isWoody })
    let a = d.items.map(\.asset.finishes)
    #expect(a[0]["fabric"]?.color.hex == "#8A9A86" && a[0]["legs"]?.color.hex == "#222222")
    #expect(a[2]["fabric"]?.color.hex == "#808080", "locked items stay as they are")
    #expect(a[3]["body"]!.color.oklab.isWoody)
    #expect(abs(a[3]["body"]!.color.oklab.x - d.floorFinishes.values.first!.color.oklab.x) > 0.1, "table stands out from the floor")
    #expect([palette[.accent]!.hex, palette[.secondAccent]!.hex].contains(a[4]["fabric"]!.color.hex))
    #expect(a[5]["art"]?.color.hex == "#808080", "photos keep their own colours")
  }
  @Test func oneRoomOnly() {
    let plan = Self.plan(); var d = Self.design()
    PaletteApplier.apply(palette, to: &d, plan: plan, room: plan.rooms[0].id)
    #expect(d.wallFinishes.count == 4 && d.floorFinishes.count == 1 && d.palette == nil)
    #expect(d.items[0].asset.finishes["fabric"]?.color.hex == "#8A9A86")
    #expect(d.items[1].asset.finishes["fabric"]?.color.hex == "#808080")
    var same = Self.design()
    PaletteApplier.apply(palette, to: &same, plan: plan, room: UUID())
    PaletteApplier.apply(Palette(name: "", swatches: []), to: &same, plan: plan, room: nil)
    #expect(same.wallFinishes.isEmpty && same.floorFinishes.isEmpty)
  }
  /// Any palette, however odd, must leave sofa, wall and floor distinguishable and the floor looking like wood.
  @Test func contrastForRandomPalettes() {
    var rng = SplitMix64(seed: 11)
    for _ in 0..<500 {
      func c() -> RGB { RGB(.random(in: 0...1, using: &rng), .random(in: 0...1, using: &rng), .random(in: 0...1, using: &rng)) }
      let s = Scheme(Palette(name: "", swatches: ColorRole.allCases.shuffled(using: &rng).prefix(.random(in: 1...5, using: &rng)).map { Swatch(color: c(), role: $0) }))
      #expect(simd_distance(s.large.oklab, s.walls.oklab) > 0.05)
      #expect(simd_distance(s.large.oklab, s.floorBase.oklab) > 0.05)
      #expect(abs(s.wood.oklab.x - s.floorBase.oklab.x) > 0.08)
      #expect((0.3...0.9).contains(s.floorBase.oklab.x) && s.floorBase.oklab.chroma < 0.11)
    }
  }
}
