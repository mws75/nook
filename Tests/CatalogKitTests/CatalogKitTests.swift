import DesignCore
import Foundation
import GeometryKit
import simd
import Testing
@testable import CatalogKit

@Suite struct Catalog {
  let assets = BuiltInCatalog.assets
  @Test func everyReferenceTypeIsThere() {
    #expect(Reference.all.count == 132)
    for r in Reference.all { #expect(BuiltInCatalog.asset(type: r.id) != nil, "\(r.id)") }
    #expect(Set(assets.map(\.id)).count == assets.count && Set(assets.map(\.name)).count == assets.count)
    #expect(BuiltInCatalog.stableID("sofa_3seat").uuidString == "A9F1B598-344A-84E3-851D-F249647D5243")
  }
  @Test func valuesAreSensible() {
    let variants = Set(Variant.all.map { BuiltInCatalog.stableID($0.id) })
    #expect(variants.count == Variant.all.count && assets.count == 132 + variants.count)
    for a in assets {
      #expect(a.minSize.min() > 0 && all(a.minSize .<= a.size) && all(a.size .<= a.maxSize), "\(a.name)")
      #expect((1...(a.type?.hasSuffix("doll") == true ? 9 : 4)).contains(a.finishes.count) && a.finishes["body"] != nil, "\(a.name)")
      #expect(a.mountHeight >= 0 && a.mountHeight + a.size.y < 2.61, "\(a.name)")
      for t in a.tags where variants.contains(a.id) { #expect(DesignStyle(rawValue: t) != nil, "\(a.name): \(t)") }
      #expect(a.files.isEmpty && a.frontClearance < 2)
      if case .parametric(let t, let o) = a.source { for (k, v) in o { #expect(FurnitureBuilder.choice(k, for: t, in: o) == v, "\(a.name) \(k) \(v)") } }
    }
    let sofa = BuiltInCatalog.asset(type: "sofa_3seat")!
    #expect(sofa.size == [2.13, 0.84, 0.89] && sofa.backToWall && sofa.frontClearance == 0.91)
  }
  @Test func survivesCoding() throws { #expect(try JSONDecoder().decode([Asset].self, from: JSONEncoder().encode(assets)) == assets) }
}

@Suite struct Search {
  private func find(_ t: String) -> [Asset] { BuiltInCatalog.search(t, in: BuiltInCatalog.assets) }
  @Test(arguments: [("couch", "sofa"), ("sofas", "sofa"), ("Sectional", "sectional"), ("fridge", "refrigerator"), ("bookshelf", "bookcase"), ("bedside table", "nightstand"), ("pillow", "cushion"), ("drapes", "curtains"),
                    ("desk", "desk"), ("coffee table", "coffee_table"), ("lamp", "lamp"), ("faucet", "sink"), ("wardrob", "wardrobe"), ("matress", "bed"), ("plant", "plant"), ("picture", "wall_art"), ("tv", "tv"), ("bed", "bed"), ("chair", "chair"), ("king bed", "bed_king"), ("computer", "computer"), ("vase", "vase"), ("game console", "game_console"), ("playstation", "game_console"), ("doll", "doll"), ("teddy bear", "teddy_bear"), ("toy", "toy"), ("candle", "candle"), ("turntable", "record_player")])
  func topResult(_ text: String, _ type: String) { #expect(find(text).first?.type?.contains(type) == true, "\(text): \(find(text).prefix(4).map(\.name))") }
  @Test func filters() {
    #expect(find("").count == BuiltInCatalog.assets.count && find("  ").count == BuiltInCatalog.assets.count)
    #expect(find("zzqx").isEmpty && find("sofa zzqx").isEmpty)
    #expect(find("bathroom").prefix(8).allSatisfy { $0.rooms.contains(.bathroom) })
    #expect(find("storage").prefix(8).allSatisfy { $0.category == .storage })
    let green = find("green sofa")
    #expect(green.count >= 2 && green.prefix(2).allSatisfy { $0.type?.contains("sofa") == true })
    #expect(find("couch").contains { $0.type == "loveseat" })
  }
  @Test func colourNames() {
    for (hex, name) in [("#FFFFFF", "white"), ("#222222", "black"), ("#808080", "grey"), ("#93A88C", "sage"), ("#34495E", "navy"), ("#DDA63F", "mustard"), ("#C9714F", "terracotta"), ("#DFAFA0", "blush"), ("#7C4A5E", "plum"), ("#80553A", "brown"), ("#CC2222", "red"), ("#2F7472", "teal"), ("#E7DECF", "beige"), ("#CFA97C", "tan"), ("#4E8548", "green")] {
      #expect(ColorName.names(RGB(hex: hex)!).contains(name), "\(hex) \(name): \(ColorName.names(RGB(hex: hex)!)) \(RGB(hex: hex)!.oklab)")
    }
  }
}
