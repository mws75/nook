import DesignCore
import Foundation

enum AssetSearch {
  static func run(_ text: String, _ assets: [Asset]) -> [Asset] {
    let query = words(text).filter { !ignored.contains($0) }
    guard !query.isEmpty else { return text.contains(where: \.isLetter) ? [] : assets }
    let phrase = query.joined(separator: " ")
    return assets.enumerated().compactMap { (k, a) -> (Int, Double, Asset)? in
      let t = terms(a), name = words(a.name).joined(separator: " ")
      var score = 0.0
      for q in query {
        let s = t.reduce(0.0) { max($0, $1.weight * match(q, $1.word)) }
        if s == 0 { return nil }
        score += s
      }
      if name == phrase { score += 20 } else if name.hasPrefix(phrase) { score += 6 } else if name.contains(phrase) { score += 4 }
      if query.count > 1, let type = a.type, synonyms.contains(where: { type.hasPrefix($0.key) && words($0.value).joined(separator: " ").contains(phrase) }) { score += 8 }
      // "sofa" should rank a sofa above a sofa bed or a chair that merely belongs with one.
      if words(a.name).last == query.last { score += 3 }
      return (k, score, a)
    }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.map(\.2)
  }

  private static func match(_ q: String, _ w: String) -> Double {
    if q == w { return 1 }
    if w.hasPrefix(q) { return q.count >= 2 ? 0.8 : 0.5 }
    if q.count >= 4, w.contains(q) { return 0.5 }
    if q.count >= 5, abs(q.count - w.count) <= 1, oneSlip(Array(q), Array(w)) { return 0.4 }
    return 0
  }
  /// One wrong, missing, extra or swapped letter.
  private static func oneSlip(_ a: [Character], _ b: [Character]) -> Bool {
    var i = 0
    while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
    let x = a[i...], y = b[i...]
    if x.dropFirst().elementsEqual(y.dropFirst()) || x.dropFirst().elementsEqual(y) || x.elementsEqual(y.dropFirst()) { return true }
    return x.count > 1 && y.count > 1 && x.first == y.dropFirst().first && y.first == x.dropFirst().first && x.dropFirst(2).elementsEqual(y.dropFirst(2))
  }

  static func words(_ s: String) -> [String] {
    s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en")).split { !$0.isLetter && !$0.isNumber }.map { w in
      let w = String(w)
      if let m = irregular[w] { return m }
      if w.count > 4, w.hasSuffix("ies") { return w.dropLast(3) + "y" }
      if w.count > 4, ["ches", "shes", "xes", "sses"].contains(where: w.hasSuffix) { return String(w.dropLast(2)) }
      return w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : w
    }
  }
  private static let irregular = ["shelves": "shelf", "knives": "knife", "gray": "grey", "colour": "color", "tv": "tv", "glass": "glass", "canvas": "canvas"]
  private static let ignored: Set<String> = ["a", "an", "the", "for", "with", "and", "of", "in", "my", "room", "color", "colored", "coloured"]

  private static func terms(_ a: Asset) -> [(word: String, weight: Double)] {
    var t = words(a.name).map { ($0, 10.0) }
    if let type = a.type {
      t += words(type.replacingOccurrences(of: "_", with: " ")).map { ($0, 7) }
      for (prefix, list) in synonyms where type.hasPrefix(prefix) { t += words(list).map { ($0, 8) } }
      if case .parametric(_, let o) = a.source { t += o.values.flatMap(words).map { ($0, 2) } }
    }
    t += words(categories[a.category] ?? "").map { ($0, 5) } + [(a.category.rawValue.hasSuffix("s") ? String(a.category.rawValue.dropLast()) : a.category.rawValue, 5)]
    for r in a.rooms { t += words(rooms[r] ?? "").map { ($0, 4) } }
    // "midCentury" should match "mid", "century" and "midcentury".
    for tag in a.tags { t += (words(tag) + words(tag.replacing(/([a-z])([A-Z])/) { "\($0.1) \($0.2)" })).map { ($0, 4) } }
    for (channel, f) in a.finishes {
      let w = channel == "body" ? 6.0 : channel == "picture" || channel == "screen" || channel == "glow" || channel == "soil" ? 0 : 2.0
      if w > 0 { t += ColorName.names(f.color).map { ($0, w) } + words(materials[f.kind] ?? f.kind.rawValue).map { ($0, w * 0.6) } }
    }
    return t
  }

  private static let categories: [AssetCategory: String] = [
    .seating: "seating seat sit", .tables: "table surface", .beds: "bed sleep", .storage: "storage organiser organizer", .lighting: "lighting light lamp", .rugs: "rug carpet", .plants: "plant greenery",
    .decor: "decor decoration accessory", .kitchen: "kitchen unit", .appliances: "appliance", .bath: "bath bathroom", .electronics: "electronics tech gadget",
  ]
  private static let rooms: [RoomKind: String] = [
    .living: "living lounge family", .bedroom: "bedroom", .dining: "dining", .kitchen: "kitchen", .bathroom: "bathroom bath", .office: "office study work", .hallway: "hallway hall entry entryway entrance foyer", .closet: "closet laundry utility",
  ]
  private static let materials: [MaterialKind: String] = [.wood: "wood wooden timber", .metal: "metal", .fabric: "fabric upholstered", .stone: "stone marble", .paint: "painted", .foliage: "green", .glow: "light"]
  /// Keyed by type prefix.
  private static let synonyms: [String: String] = [
    "sofa": "sofa couch settee", "loveseat": "sofa couch settee two seater", "sectional": "sofa couch corner sectional", "sofa_chaise": "chaise corner sectional", "sofa_bed": "futon pullout sleeper guest",
    "armchair": "chair easy club reading", "accent_chair": "chair occasional easy", "recliner": "chair lazy armchair", "chaise_lounge": "daybed longue lounger", "rocking_chair": "rocker nursery", "ottoman": "footstool footrest pouffe", "pouf": "pouffe footstool ottoman beanbag",
    "bench": "seat stool", "bar_stool": "barstool counter chair breakfast", "office_chair": "desk swivel computer chair", "dining_chair": "kitchen chair",
    "coffee_table": "cocktail table", "side_table": "end lamp table", "console": "hall entry table", "dining_table": "kitchen table", "desk": "workstation table writing", "desk_standing": "adjustable sit stand",
    "bed_": "bed frame mattress", "bed_twin": "single kids", "bed_full": "double", "bed_king": "super king", "bunk_bed": "kids children", "crib": "cot baby nursery", "daybed": "couch sofa guest",
    "nightstand": "bedside table cabinet", "dresser": "drawers bureau", "chest_drawers": "dresser bureau tallboy", "wardrobe": "closet armoire clothes", "bookcase": "bookshelf shelf shelves library", "cube_shelf": "bookcase bookshelf shelves kallax", "wall_shelf": "floating shelves ledge",
    "tv_stand": "media console unit entertainment television", "sideboard": "buffet credenza", "display_cabinet": "vitrine china hutch glass", "filing_cabinet": "file drawers", "shoe_cabinet": "shoes rack", "coat_rack": "hanger hat hooks stand",
    "floor_lamp": "standing light", "arc_lamp": "standing light floor", "table_lamp": "bedside light", "desk_lamp": "task light", "pendant": "hanging ceiling light lamp", "chandelier": "hanging ceiling light lamp", "ceiling_light": "flush lamp", "wall_sconce": "sconce lamp",
    "rug_runner": "hallway", "plant_tree": "ficus olive palm", "plant_hanging": "ivy pothos trailing", "plant": "pot houseplant green",
    "wall_art": "picture painting poster print frame photo", "wall_mirror": "looking glass", "floor_mirror": "full length standing", "curtains": "drapes blinds window", "vase": "flowers pot", "cushion": "pillow", "book_stack": "books", "room_divider": "screen partition",
    "base_cabinet": "cupboard counter worktop", "wall_cabinet": "cupboard upper", "tall_cabinet": "larder pantry cupboard", "kitchen_island": "counter breakfast bar", "sink_cabinet": "basin tap faucet", "refrigerator": "fridge freezer", "range": "cooker stove oven hob cooktop", "range_hood": "extractor vent", "washer": "washing laundry", "dryer": "tumble laundry",
    "toilet": "wc loo", "bathtub": "bath tub", "shower": "cubicle", "bath_vanity": "sink basin washbasin", "pedestal_sink": "basin washbasin", "medicine_cabinet": "mirror cupboard", "towel_rail": "towel rack bar",
    "tv_5": "television screen telly", "tv_6": "television screen telly", "monitor": "computer screen display", "laptop": "computer macbook notebook", "speaker": "hifi audio stereo", "soundbar": "speaker audio",
    "desktop_computer": "computer pc imac mac workstation", "pc_tower": "computer gaming pc case", "keyboard_mouse": "computer", "game_console": "gaming video games playstation xbox", "handheld_console": "gaming video games nintendo switch portable", "retro_console": "gaming video games nintendo nes cartridge",
    "game_controller": "gaming gamepad joystick video games", "headphones": "headset audio music", "record_player": "turntable vinyl music", "smart_speaker": "alexa homepod audio music", "arcade_cabinet": "gaming video games machine", "coffee_maker": "coffee machine", "toaster": "toast bread",
    "vase_floor": "pampas grass branches tall", "candles": "candle pillar wax", "candlesticks": "candle holder taper", "photo_frame": "picture family portrait", "sculpture": "statue figurine ornament art", "globe": "world earth map", "fruit_bowl": "apples oranges", "basket": "wicker laundry blanket bin hamper",
    "doll": "toy kids children figure", "fashion_doll": "toy kids children figure barbie bratz rainbow high glam", "teddy_bear": "toy stuffed animal plush kids children", "toy_robot": "toys kids children action figure collectible", "toy_blocks": "toys building kids children", "dollhouse": "toy doll house kids children", "board_games": "toys puzzle boxes", "chess_set": "board game", "guitar": "music instrument acoustic",
  ]
}

/// Plain names people would use for a colour.
enum ColorName {
  static func names(_ c: RGB) -> [String] {
    let o = c.oklab, chroma = (o.y * o.y + o.z * o.z).squareRoot()
    var out: [String] = []
    if chroma < 0.035 {
      out = o.x > 0.9 ? ["white"] : o.x > 0.42 ? ["grey"] : ["black"]
      if o.x > 0.82, o.z > 0.012 { out += ["cream", "beige", "neutral"] } else if o.x < 0.5, o.x > 0.36 { out.append("charcoal") }
      return out
    }
    var hue = atan2(o.z, o.y) * 180 / .pi
    if hue < 0 { hue += 360 }
    switch hue {
    case 20..<52 where o.x > 0.75 && chroma < 0.09: out = ["pink", "blush"]
    case 52..<100 where chroma < 0.06 && o.x > 0.7: out = ["beige", "neutral", "tan"]
    case 35..<85 where o.x < 0.62 && chroma < 0.13: out = ["brown"]
    case 330... where o.x < 0.5 && chroma < 0.11: out = ["purple", "plum"]
    case 0..<30, 345...: out = o.x > 0.7 ? ["pink"] : ["red"]
    case 30..<65: out = ["orange", "terracotta", "rust"]
    case 65..<80: out = chroma < 0.1 ? ["tan", "brown", "beige"] : ["orange", "mustard"]
    case 80..<110: out = ["yellow", "mustard", "gold"]
    case 110..<165: out = chroma < 0.07 ? ["green", "sage", "olive"] : ["green"]
    case 165..<215: out = ["teal", "green", "turquoise"]
    case 215..<285: out = o.x < 0.45 ? ["blue", "navy"] : ["blue"]
    default: out = ["purple", "plum", "violet"]
    }
    if hue > 130, hue < 165, chroma < 0.06 { out.append("sage") }
    return out
  }
}
