import DesignCore
import GeometryKit

/// A styled version of a built-in type: same measurements and limits, different look.
struct Variant: Sendable {
  var id: String, name: String, type: String
  var options: [String: String] = [:], finishes: [String: Finish] = [:], size: Vec3?, tags: [String] = [], surface = false

  func apply(_ base: Asset) -> Asset {
    var a = base
    a.id = BuiltInCatalog.stableID(id); a.name = name
    if case .parametric(let t, let o) = base.source { a.source = .parametric(type: t, options: o.merging(options) { $1 }) }
    a.finishes.merge(finishes) { $1 }
    if let size {
      let centre = a.mountHeight + a.size.y / 2, top = a.mountHeight + a.size.y
      a.size = size.clamped(lowerBound: a.minSize, upperBound: a.maxSize)
      if a.support == .ceiling { a.mountHeight = max(0, top - a.size.y) } else if a.support == .wall { a.mountHeight = max(0, centre - a.size.y / 2) }
    }
    if !tags.isEmpty { a.tags = tags }
    // Feet need some depth. Finishes the style leaves unused stay, so switching style later still has a colour for each part.
    if surface { a.minSize.z = max(a.minSize.z, 0.05); a.support = .surface; a.mountHeight = 0; a.backToWall = false }
    return a
  }
  private static func v(_ id: String, _ name: String, _ type: String, _ options: [String: String], _ finishes: [String: Finish], _ tags: [String], _ size: Vec3? = nil, surface: Bool = false) -> Variant {
    Variant(id: "variant." + id, name: name, type: type, options: options, finishes: finishes, size: size, tags: tags, surface: surface)
  }
  static let all: [Variant] = [
    v("sofa.channel.teal", "Velvet channel-back sofa", "sofa_3seat", ["back": "channel", "arms": "round", "legs": "metal", "pillows": "no"], ["body": Tone.teal, "legs": Tone.brass], ["maximalist"]),
    v("sofa.leather.cognac", "Leather sofa", "sofa_3seat", ["back": "tight", "arms": "slim", "pillows": "no"], ["body": Tone.cognac, "legs": Tone.walnut], ["midCentury", "industrial"]),
    v("sofa.terracotta.small", "Color-pop small sofa", "sofa_apartment", ["arms": "round", "legs": "block"], ["body": Tone.terracotta, "accent": Tone.blush], ["bohemian", "modern"]),
    v("sectional.cream.left", "Cloud sectional", "sectional_l", ["side": "left", "arms": "round", "legs": "plinth"], ["body": Tone.snow, "accent": Tone.oat], ["scandinavian", "coastal"]),
    v("armchair.barrel.forest", "Barrel chair", "armchair", ["shape": "barrel", "legs": "plinth", "pillows": "no"], ["body": Tone.forest], ["maximalist", "modern"]),
    v("armchair.wing.plum", "Wing-back armchair", "armchair", ["shape": "wing", "pillows": "no"], ["body": Tone.plum, "legs": Tone.ebony], ["traditional", "maximalist"]),
    v("accent.slipper.blush", "Slipper chair", "accent_chair", ["shape": "slipper"], ["body": Tone.blush, "legs": Tone.oak], ["scandinavian", "maximalist"]),
    v("chair.spindle.black", "Spindle-back chair", "dining_chair", ["back": "spindle"], ["body": Tone.ebony], ["farmhouse", "scandinavian"]),
    v("chair.ladder.oak", "Ladder-back chair", "dining_chair", ["back": "ladder"], ["body": Tone.oak], ["farmhouse", "traditional"]),
    v("chair.padded.sage", "Upholstered dining chair", "dining_chair", ["back": "padded"], ["body": Tone.walnut, "seat": Tone.sage], ["modern", "midCentury"]),
    v("stool.backless.black", "Backless bar stool", "bar_stool", ["back": "none"], ["body": Tone.ebony], ["industrial", "minimalist"], Vec3(0.4, 0.75, 0.4)),
    v("coffee.drum.white", "Drum coffee table", "coffee_table_round", ["base": "drum"], ["body": Tone.cream], ["modern", "japandi"]),
    v("coffee.hairpin.walnut", "Hairpin coffee table", "coffee_table_rect", ["legs": "hairpin", "shelf": "no"], ["body": Tone.walnut], ["midCentury", "industrial"]),
    v("dining.tulip.marble", "Marble tulip table", "dining_table_round", ["base": "tulip"], ["body": Tone.marble], ["midCentury", "maximalist"]),
    v("dining.farmhouse.teak", "Farmhouse dining table", "dining_table_6", ["legs": "square", "corners": "square"], ["body": Tone.teak], ["farmhouse"]),
    v("bed.arch.terracotta", "Arched headboard bed", "bed_queen", ["headboard": "arch"], ["body": Tone.terracotta], ["bohemian", "modern"]),
    v("bed.panel.walnut", "Walnut panel bed", "bed_queen", ["headboard": "panel"], ["body": Tone.walnut], ["midCentury", "japandi"]),
    v("bed.slats.king", "Slatted oak bed", "bed_king", ["headboard": "slats"], ["body": Tone.oak], ["scandinavian", "farmhouse"]),
    v("dresser.shaker.blue", "Framed blue dresser", "dresser", ["front": "shaker", "handles": "knob"], ["body": Tone.bluePaint], ["farmhouse", "coastal"]),
    v("nightstand.fluted.walnut", "Fluted nightstand", "nightstand", ["front": "fluted", "legs": "plinth"], ["body": Tone.walnut], ["maximalist", "midCentury"]),
    v("wardrobe.mirror", "Mirrored wardrobe", "wardrobe", ["doors": "mirror"], ["body": Tone.birch], ["modern", "minimalist"]),
    v("sideboard.fluted.ebony", "Fluted sideboard", "sideboard", ["front": "fluted", "legs": "metal"], ["body": Tone.ebony], ["maximalist", "modern"]),
    v("tvstand.flat.white", "White media unit", "tv_stand", ["front": "flat", "legs": "plinth"], ["body": Tone.white], ["minimalist", "scandinavian"]),
    v("floorlamp.tripod", "Tripod floor lamp", "floor_lamp", ["base": "tripod"], ["body": Tone.oak], ["scandinavian", "midCentury"]),
    v("floorlamp.globe", "Globe floor lamp", "floor_lamp", ["shade": "globe"], ["body": Tone.brass], ["midCentury"]),
    v("tablelamp.globe", "Globe table lamp", "table_lamp", ["shade": "globe", "base": "column"], ["body": Tone.brass], ["modern", "midCentury"]),
    v("pendant.globe", "Glass globe pendant", "pendant", ["shade": "globe"], ["body": Tone.brass], ["midCentury", "modern"]),
    v("pendant.drum", "Drum pendant", "pendant", ["shade": "drum"], ["body": Tone.linen], ["traditional", "scandinavian"]),
    v("rug.fringe.navy", "Fringed navy rug", "rug_rect_large", ["border": "fringe"], ["body": Tone.navy], ["bohemian", "coastal"]),
    v("plant.snake", "Snake plant", "plant_medium", ["kind": "snake"], [:], ["modern", "minimalist"]),
    v("plant.palm", "Parlor palm", "plant_tree", ["kind": "palm"], [:], ["coastal", "bohemian"]),
    v("plant.olive", "Olive tree", "plant_tree", ["kind": "olive"], ["leaves": Tone.olive, "body": Tone.clay], ["coastal", "farmhouse"]),
    v("plant.succulent", "Succulent", "plant_small", ["kind": "succulent"], ["body": Tone.celadon], ["modern", "bohemian"]),
    v("vase.bottle", "Bottle vase", "vase", ["shape": "bottle", "stems": "no"], ["body": Tone.inkPot], ["japandi", "minimalist"]),
    v("island.drawn.navy", "Blue kitchen island", "kitchen_island", [:], ["body": Tone.bluePaint, "top": Tone.marble], ["coastal", "traditional"]),
    v("tv55.stand", "55 inch TV on feet", "tv_55", ["mount": "stand"], [:], ["modern"], Vec3(1.22, 0.73, 0.08), surface: true),
    v("tv65.stand", "65 inch TV on feet", "tv_65", ["mount": "stand"], [:], ["modern"], Vec3(1.45, 0.85, 0.10), surface: true),
    v("computer.tower", "Computer with tower", "desktop_computer", ["tower": "yes"], ["body": Tone.blackPlastic, "hardware": Finish(RGB("#4B4F54"), .plastic)], ["modern", "industrial"], Vec3(0.86, 0.48, 0.45)),
    v("console.box", "Box game console", "game_console", ["style": "box"], ["body": Tone.blackPlastic, "accent": Finish(RGB("#5FB65A"), .plastic)], ["modern"], Vec3(0.15, 0.30, 0.15)),
    v("controller.black", "Black game controller", "game_controller", [:], ["body": Tone.blackPlastic, "hardware": Finish(RGB("#55595E"), .plastic), "accent": Finish(RGB("#E9B949"), .plastic)], ["modern"]),
    v("vase.glass", "Glass vase with flowers", "vase", ["shape": "cylinder"], ["body": Tone.glass, "accent": Tone.blush], ["modern", "scandinavian"], Vec3(0.2, 0.36, 0.2)),
    v("vase.gourd", "Double-curve vase", "vase", ["shape": "gourd", "stems": "no"], ["body": Tone.celadon], ["japandi", "midCentury"], Vec3(0.14, 0.27, 0.14)),
    v("vase.round", "Round vase", "vase", ["shape": "round", "stems": "no"], ["body": Tone.clay], ["bohemian", "farmhouse"], Vec3(0.2, 0.2, 0.2)),
    v("vase.bud", "Small bud vase", "vase", ["shape": "bottle"], ["body": Tone.porcelain, "accent": Tone.mustard], ["scandinavian", "minimalist"], Vec3(0.11, 0.24, 0.11)),
    v("floorvase.branches", "Floor vase with branches", "vase_floor", ["filling": "branches"], ["body": Tone.inkPot, "leaves": Tone.olive], ["japandi", "modern"]),
    v("floorvase.empty", "Empty floor vase", "vase_floor", ["filling": "none"], ["body": Tone.clay], ["bohemian", "coastal"], Vec3(0.34, 0.6, 0.34)),
    v("candle.single", "Pillar candle", "candles", ["set": "one"], [:], ["minimalist", "scandinavian"], Vec3(0.12, 0.18, 0.12)),
    v("frame.brass", "Brass photo frame", "photo_frame", ["mat": "no"], ["body": Tone.brass], ["traditional", "maximalist"], Vec3(0.23, 0.18, 0.09)),
    v("sculpture.knot", "Knot sculpture", "sculpture", ["shape": "knot"], ["body": Tone.brass, "hardware": Tone.marble], ["modern", "maximalist"], Vec3(0.2, 0.24, 0.1)),
    v("sculpture.stones", "Stacked stones", "sculpture", ["shape": "stones"], ["body": Tone.granite, "hardware": Tone.oak], ["japandi", "coastal"], Vec3(0.12, 0.22, 0.1)),
    v("basket.empty", "Empty basket", "basket", ["filling": "none"], [:], ["scandinavian", "coastal"], Vec3(0.34, 0.3, 0.34)),
    v("doll.bun", "Rag doll with space buns", "doll", ["hair": "buns"], ["body": Finish(RGB("#F0B84A"), .velvet), "second": Finish(RGB("#FDF1DC"), .velvet), "accent": Finish(RGB("#D6604D"), .velvet), "skin": Finish(RGB("#9A6546"), .paint), "hair": Finish(RGB("#33241F"), .paint), "makeup": Finish(RGB("#C9694F"), .paint), "eyes": Finish(RGB("#7A4A2A"), .plastic)], ["bohemian", "traditional"], Vec3(0.176, 0.277, 0.214)),
    v("doll.waves", "Rag doll with long hair", "doll", ["hair": "long"], ["body": Finish(RGB("#C9A3D9"), .velvet), "accent": Finish(RGB("#8E5BB0"), .velvet), "hair": Finish(RGB("#F0C978"), .paint), "eyes": Finish(RGB("#5A86C4"), .plastic)], ["scandinavian", "modern"], Vec3(0.219, 0.265, 0.214)),
    v("fashiondoll.street", "Streetwear doll", "fashion_doll", ["hair": "ponytail", "outfit": "street"], ["body": Finish(RGB("#7B4FC9"), .velvet), "second": Finish(RGB("#C8A8F0"), .velvet), "accent": Finish(RGB("#3E2A78"), .plastic), "skin": Finish(RGB("#B87B55"), .plastic), "hair": Finish(RGB("#9A63E0"), .plastic), "makeup": Finish(RGB("#9B4F9E"), .plastic), "eyes": Finish(RGB("#8A5BD6"), .plastic)], ["modern", "industrial"], Vec3(0.096, 0.311, 0.102)),
    v("fashiondoll.popstar", "Pop star doll", "fashion_doll", ["hair": "pigtails", "outfit": "skirt"], ["body": Finish(RGB("#2FB7B0"), .velvet), "second": Finish(RGB("#F7F3E8"), .velvet), "accent": Finish(RGB("#167F8A"), .plastic), "skin": Finish(RGB("#F0C3A6"), .plastic), "hair": Finish(RGB("#45CFC4"), .plastic), "makeup": Finish(RGB("#E4736F"), .plastic), "eyes": Finish(RGB("#2E9C8F"), .plastic)], ["modern", "maximalist"], Vec3(0.151, 0.292, 0.083)),
    v("fashiondoll.redcarpet", "Red carpet doll", "fashion_doll", ["hair": "straight", "outfit": "gown"], ["body": Finish(RGB("#C9202F"), .velvet), "second": Finish(RGB("#E8505B"), .velvet), "accent": Finish(RGB("#7E1020"), .plastic), "skin": Finish(RGB("#D99F78"), .plastic), "hair": Finish(RGB("#2A1A1C"), .plastic), "makeup": Finish(RGB("#B81D33"), .plastic), "eyes": Finish(RGB("#7B4A26"), .plastic)], ["maximalist", "traditional"], Vec3(0.108, 0.282, 0.093)),
    v("fashiondoll.golden", "Golden hour doll", "fashion_doll", ["hair": "curls", "outfit": "party"], ["body": Finish(RGB("#F2A21F"), .velvet), "second": Finish(RGB("#FFD98A"), .velvet), "accent": Finish(RGB("#D9741A"), .plastic), "skin": Finish(RGB("#7F4D33"), .plastic), "hair": Finish(RGB("#3A2218"), .plastic), "makeup": Finish(RGB("#C4562F"), .plastic), "eyes": Finish(RGB("#A5682A"), .plastic)], ["bohemian", "midCentury"], Vec3(0.136, 0.306, 0.115)),
    v("fashiondoll.skater", "Skater doll", "fashion_doll", ["hair": "buns", "outfit": "street"], ["body": Finish(RGB("#F26A4B"), .velvet), "second": Finish(RGB("#3E5C86"), .fabric), "accent": Finish(RGB("#F5C33B"), .plastic), "skin": Finish(RGB("#F2C9A8"), .plastic), "hair": Finish(RGB("#F28A3A"), .plastic), "makeup": Finish(RGB("#E2664F"), .plastic), "eyes": Finish(RGB("#4D9A57"), .plastic)], ["industrial", "modern"], Vec3(0.096, 0.292, 0.083)),
    v("fashiondoll.preppy", "Preppy doll", "fashion_doll", ["hair": "bob", "outfit": "skirt"], ["body": Finish(RGB("#5FA564"), .velvet), "second": Finish(RGB("#F2E3B8"), .velvet), "accent": Finish(RGB("#2F6B43"), .plastic), "skin": Finish(RGB("#EDBE9C"), .plastic), "hair": Finish(RGB("#241C22"), .plastic), "makeup": Finish(RGB("#CF5C6B"), .plastic), "eyes": Finish(RGB("#5C3B24"), .plastic)], ["traditional", "scandinavian"], Vec3(0.106, 0.282, 0.090)),
    v("bear.grey", "Gray teddy bear", "teddy_bear", [:], ["body": Finish(RGB("#A5A29E"), .velvet), "accent": Finish(RGB("#E9E3DA"), .velvet), "second": Tone.navy], ["scandinavian", "modern"]),
    v("toaster.red", "Red toaster", "toaster", [:], ["body": Finish(RGB("#BF3B34"), .paint)], ["midCentury", "farmhouse"]),
  ]
}
