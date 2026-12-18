import DesignCore
import GeometryKit

/// Everything about a type that the measurement data does not cover.
struct TypeInfo: Sendable {
  var name: String?
  var rooms: [RoomKind] = []
  var tags: [String] = []
  var backToWall = false
  /// Height of the middle above the floor, for wall items hung by eye level.
  var centre: Double?
  /// Replaces the reference heights where the modelled item includes something the data leaves out, such as a lamp's cord or a tap.
  var height: (min: Double, typical: Double, max: Double)?
  var finishes: [String: Finish]
}

/// House colours. Warm neutrals with a few friendly accents, chosen to sit well together.
enum Tone {
  static let oak = Finish(RGB("#CFA97C"), .wood), walnut = Finish(RGB("#80553A"), .wood), birch = Finish(RGB("#E2C9A2"), .wood), ebony = Finish(RGB("#37302C"), .wood)
  static let teak = Finish(RGB("#A86F45"), .wood), white = Finish(RGB("#F4F1EA"), .paint), cream = Finish(RGB("#EBE2D0"), .paint), ink = Finish(RGB("#2D3136"), .paint)
  static let sagePaint = Finish(RGB("#9BAE94"), .paint), bluePaint = Finish(RGB("#54708A"), .paint), greenPaint = Finish(RGB("#47604F"), .paint), clayPaint = Finish(RGB("#C98667"), .paint)
  static let linen = Finish(RGB("#E7DECF"), .fabric), oat = Finish(RGB("#D5C6AF"), .fabric), snow = Finish(RGB("#F6F3EC"), .fabric), grey = Finish(RGB("#A4A6A6"), .fabric), charcoal = Finish(RGB("#4A4D52"), .fabric)
  static let sage = Finish(RGB("#93A88C"), .fabric), terracotta = Finish(RGB("#C9714F"), .fabric), mustard = Finish(RGB("#DDA63F"), .fabric), blush = Finish(RGB("#DFAFA0"), .fabric)
  static let sky = Finish(RGB("#8FAFC0"), .fabric), navy = Finish(RGB("#34495E"), .fabric), teal = Finish(RGB("#2F7472"), .velvet), forest = Finish(RGB("#3F6148"), .velvet), plum = Finish(RGB("#7C4A5E"), .velvet)
  static let cognac = Finish(RGB("#AD6B3E"), .leather), blackLeather = Finish(RGB("#2E2C2C"), .leather)
  static let black = Finish(RGB("#26282B"), .metal), brass = Finish(RGB("#CDA558"), .metal), steel = Finish(RGB("#C3C7CA"), .metal), bronze = Finish(RGB("#6E5540"), .metal)
  static let marble = Finish(RGB("#EDEAE5"), .stone), granite = Finish(RGB("#55585A"), .stone), sand = Finish(RGB("#D9CDBA"), .stone)
  static let porcelain = Finish(RGB("#F8F8F5"), .ceramic), clay = Finish(RGB("#C77B58"), .ceramic), celadon = Finish(RGB("#A9BFB0"), .ceramic), inkPot = Finish(RGB("#3C4A55"), .ceramic), chalk = Finish(RGB("#E9E2D6"), .ceramic)
  static let leaf = Finish(RGB("#4E8548"), .foliage), deepLeaf = Finish(RGB("#356B43"), .foliage), olive = Finish(RGB("#869A6C"), .foliage), soil = Finish(RGB("#6A4C38"), .wood)
  static let glass = Finish(RGB("#DCEBEE"), .glass), smoked = Finish(RGB("#23282C"), .glass), mirror = Finish(RGB("#E6ECEE"), .mirror), glow = Finish(RGB("#FFE2AE"), .glow)
  static let screen = Finish(RGB("#15191F"), .glass), blackPlastic = Finish(RGB("#2A2C2F"), .plastic), whitePlastic = Finish(RGB("#F2F3F2"), .plastic)
  static let aluminum = Finish(RGB("#C9CCCF"), .metal), skin = Finish(RGB("#EBC3A2"), .fabric), terracottaPaint = Finish(RGB("#CB6A48"), .paint)
  static let paper = Finish(RGB("#F7F2E8"), .paper), print = Finish(RGB("#D98E6A"), .paper)
}

extension TypeInfo {
  private typealias T = Tone
  static let all: [String: TypeInfo] = Dictionary(list, uniquingKeysWith: { a, _ in a })
  private static func info(_ id: String, _ rooms: [RoomKind], _ tags: String = "", wall: Bool = false, centre: Double? = nil, height: (Double, Double, Double)? = nil,
                           name: String? = nil, _ finishes: [String: Finish]) -> (String, TypeInfo) {
    (id, TypeInfo(name: name, rooms: rooms, tags: tags.split(separator: " ").map(String.init), backToWall: wall, centre: centre, height: height.map { (min: $0.0, typical: $0.1, max: $0.2) }, finishes: finishes))
  }
  private static let list: [(String, TypeInfo)] = seating + tables + beds + storage + lighting + soft + plants + decor + kitchen + bath + electronics

  private static let seating: [(String, TypeInfo)] = [
    info("sofa_3seat", [.living], "modern scandinavian", wall: true, [Channel.body: T.sage, Channel.legs: T.oak, Channel.accent: T.linen]),
    info("sofa_4seat", [.living], "modern traditional", wall: true, [Channel.body: T.linen, Channel.legs: T.walnut, Channel.accent: T.terracotta]),
    info("sofa_apartment", [.living, .office], "modern scandinavian japandi", wall: true, [Channel.body: T.oat, Channel.legs: T.oak, Channel.accent: T.sage]),
    info("loveseat", [.living, .bedroom, .office], "scandinavian coastal", wall: true, [Channel.body: T.sky, Channel.legs: T.oak, Channel.accent: T.snow]),
    info("sectional_l", [.living], "modern minimalist", wall: true, [Channel.body: T.grey, Channel.legs: T.ebony, Channel.accent: T.mustard]),
    info("sofa_chaise", [.living], "modern scandinavian", wall: true, [Channel.body: T.oat, Channel.legs: T.walnut, Channel.accent: T.terracotta]),
    info("sofa_bed", [.living, .office, .bedroom], "modern", wall: true, [Channel.body: T.charcoal, Channel.legs: T.ebony, Channel.accent: T.mustard]),
    info("armchair", [.living, .bedroom, .office], "modern midCentury", [Channel.body: T.terracotta, Channel.legs: T.walnut, Channel.accent: T.linen]),
    info("accent_chair", [.living, .bedroom, .office], "midCentury modern", [Channel.body: T.mustard, Channel.legs: T.walnut]),
    info("recliner", [.living], "traditional", [Channel.body: T.cognac, Channel.legs: T.ebony]),
    info("chaise_lounge", [.bedroom, .living], "traditional maximalist", [Channel.body: T.blush, Channel.legs: T.walnut, Channel.accent: T.snow]),
    info("rocking_chair", [.bedroom, .living], "farmhouse traditional", [Channel.body: T.teak, Channel.seat: T.linen]),
    info("ottoman", [.living, .bedroom], "modern traditional", [Channel.body: T.oat, Channel.legs: T.walnut]),
    info("pouf", [.living, .bedroom], "bohemian scandinavian", [Channel.body: T.terracotta]),
    info("bench_entry", [.hallway, .bedroom], "scandinavian farmhouse", wall: true, [Channel.body: T.oak, Channel.seat: T.linen]),
    info("bench_dining", [.dining, .kitchen], "farmhouse scandinavian japandi", [Channel.body: T.oak, Channel.legs: T.oak]),
    info("dining_chair", [.dining, .kitchen], "scandinavian midCentury", [Channel.body: T.oak, Channel.seat: T.linen]),
    info("bar_stool", [.kitchen, .dining], "modern industrial", [Channel.body: T.oak, Channel.seat: T.cognac, Channel.hardware: T.black]),
    info("office_chair", [.office], "modern", [Channel.body: T.charcoal, Channel.legs: T.steel]),
  ]
  private static let tables: [(String, TypeInfo)] = [
    info("coffee_table_rect", [.living], "scandinavian modern", [Channel.body: T.oak, Channel.legs: T.oak]),
    info("coffee_table_round", [.living], "scandinavian midCentury", [Channel.body: T.walnut, Channel.legs: T.walnut]),
    info("side_table", [.living, .bedroom], "scandinavian modern", [Channel.body: T.oak, Channel.legs: T.oak]),
    info("console_table", [.hallway, .living], "modern", wall: true, [Channel.body: T.oak, Channel.legs: T.black]),
    info("dining_table_4", [.dining, .kitchen], "scandinavian", [Channel.body: T.oak, Channel.legs: T.oak]),
    info("dining_table_6", [.dining], "midCentury", [Channel.body: T.walnut, Channel.legs: T.walnut]),
    info("dining_table_8", [.dining], "farmhouse", [Channel.body: T.teak, Channel.legs: T.teak]),
    info("dining_table_round", [.dining, .kitchen], "midCentury modern", [Channel.body: T.oak, Channel.legs: T.white]),
    info("desk", [.office, .bedroom], "modern midCentury", wall: true, [Channel.body: T.walnut, Channel.legs: T.walnut, Channel.hardware: T.brass]),
    info("desk_compact", [.office, .bedroom, .living], "scandinavian minimalist", wall: true, [Channel.body: T.birch, Channel.legs: T.birch, Channel.hardware: T.black]),
    info("desk_standing", [.office], "modern", wall: true, [Channel.body: T.oak, Channel.legs: T.white]),
    info("desk_l", [.office], "modern industrial", wall: true, [Channel.body: T.walnut, Channel.legs: T.black]),
  ]
  private static let beds: [(String, TypeInfo)] = [
    info("bed_twin", [.bedroom], "scandinavian", wall: true, [Channel.body: T.birch, Channel.bedding: T.sky, Channel.linen: T.snow, Channel.accent: T.mustard]),
    info("bed_full", [.bedroom], "modern", wall: true, [Channel.body: T.oat, Channel.bedding: T.snow, Channel.linen: T.linen, Channel.accent: T.terracotta]),
    info("bed_queen", [.bedroom], "modern scandinavian", wall: true, [Channel.body: T.sage, Channel.bedding: T.snow, Channel.linen: T.snow, Channel.accent: T.oat]),
    info("bed_king", [.bedroom], "modern traditional", wall: true, [Channel.body: T.oat, Channel.bedding: T.snow, Channel.linen: T.snow, Channel.accent: T.navy]),
    info("bunk_bed", [.bedroom], "scandinavian kids", wall: true, [Channel.body: T.birch, Channel.bedding: T.sky, Channel.linen: T.snow]),
    info("daybed", [.bedroom, .office, .living], "scandinavian coastal", wall: true, [Channel.body: T.white, Channel.bedding: T.linen, Channel.accent: T.sage]),
    info("crib", [.bedroom], "scandinavian kids nursery", wall: true, [Channel.body: T.white, Channel.linen: T.snow]),
  ]
  private static let storage: [(String, TypeInfo)] = [
    info("nightstand", [.bedroom], "scandinavian modern", wall: true, [Channel.body: T.oak, Channel.legs: T.oak, Channel.hardware: T.brass]),
    info("dresser", [.bedroom], "scandinavian modern", wall: true, [Channel.body: T.oak, Channel.legs: T.oak, Channel.hardware: T.brass]),
    info("chest_drawers", [.bedroom], "traditional scandinavian", wall: true, [Channel.body: T.white, Channel.legs: T.white, Channel.hardware: T.brass]),
    info("wardrobe", [.bedroom, .closet], "scandinavian traditional", wall: true, [Channel.body: T.white, Channel.hardware: T.brass, Channel.mirror: T.mirror]),
    info("bookcase", [.living, .office, .bedroom], "scandinavian", wall: true, [Channel.body: T.oak, Channel.accent: T.terracotta, Channel.books: T.navy, Channel.paper: T.linen]),
    info("cube_shelf", [.living, .office, .bedroom], "modern kids", wall: true, [Channel.body: T.white, Channel.accent: T.oat, Channel.books: T.sage]),
    info("wall_shelf", [], "modern minimalist", [Channel.body: T.oak, Channel.hardware: T.black]),
    info("tv_stand", [.living, .bedroom], "midCentury japandi", wall: true, [Channel.body: T.walnut, Channel.legs: T.walnut, Channel.hardware: T.brass]),
    info("sideboard", [.dining, .living, .hallway], "midCentury scandinavian", wall: true, [Channel.body: T.oak, Channel.legs: T.oak, Channel.hardware: T.brass]),
    info("display_cabinet", [.dining, .living], "traditional", wall: true, [Channel.body: T.greenPaint, Channel.glass: T.glass, Channel.hardware: T.brass, Channel.accent: T.chalk]),
    info("filing_cabinet", [.office], "modern industrial", wall: true, [Channel.body: Finish(RGB("#E4E5E2"), .metal), Channel.hardware: T.steel]),
    info("shoe_cabinet", [.hallway, .closet], "modern minimalist", wall: true, [Channel.body: T.white, Channel.hardware: T.oak]),
    info("coat_rack", [.hallway, .bedroom], "midCentury scandinavian", [Channel.body: T.walnut]),
  ]
  private static let lighting: [(String, TypeInfo)] = [
    info("floor_lamp", [.living, .bedroom, .office], "modern scandinavian", [Channel.body: T.brass, Channel.shade: T.linen, Channel.glow: T.glow]),
    info("arc_lamp", [.living], "midCentury modern", [Channel.body: T.brass, Channel.shade: T.white, Channel.glow: T.glow]),
    info("table_lamp", [.living, .bedroom, .office, .hallway], "traditional modern", [Channel.body: T.celadon, Channel.shade: T.linen, Channel.glow: T.glow]),
    info("desk_lamp", [.office, .bedroom], "modern industrial", [Channel.body: T.ink, Channel.glow: T.glow]),
    info("pendant", [.dining, .kitchen, .living], "scandinavian industrial modern", height: (0.4, 1.0, 2.0), [Channel.body: T.ink, Channel.hardware: T.black, Channel.glow: T.glow]),
    info("chandelier", [.dining, .living], "traditional modern", height: (0.55, 0.9, 1.5), [Channel.body: T.brass, Channel.glow: T.glow]),
    info("ceiling_light", [], "minimalist modern", [Channel.body: T.brass, Channel.glow: T.glow]),
    info("wall_sconce", [.bedroom, .living, .hallway, .bathroom], "modern traditional", [Channel.body: T.brass, Channel.shade: T.linen, Channel.glow: T.glow]),
  ]
  private static let soft: [(String, TypeInfo)] = [
    info("rug_rect_small", [.living, .bedroom, .office], "modern scandinavian", [Channel.body: Finish(RGB("#D9C7B0"), .carpet), Channel.border: Finish(RGB("#B9694C"), .carpet)]),
    info("rug_rect_large", [.living, .bedroom, .dining], "modern traditional", [Channel.body: Finish(RGB("#E3DACB"), .carpet), Channel.border: Finish(RGB("#7F957F"), .carpet)]),
    info("rug_round", [.living, .bedroom, .dining], "bohemian scandinavian", [Channel.body: Finish(RGB("#DCCBB2"), .carpet), Channel.border: Finish(RGB("#C08A5B"), .carpet)]),
    info("rug_runner", [.hallway, .kitchen, .bedroom], "bohemian traditional", [Channel.body: Finish(RGB("#B5654A"), .carpet), Channel.border: Finish(RGB("#EADFCB"), .carpet)]),
  ]
  private static let plants: [(String, TypeInfo)] = [
    info("plant_small", [], "bohemian scandinavian", [Channel.body: T.clay, Channel.leaves: T.leaf, Channel.soil: T.soil]),
    info("plant_medium", [.living, .bedroom, .office, .dining], "bohemian scandinavian", [Channel.body: T.porcelain, Channel.leaves: T.deepLeaf, Channel.soil: T.soil, Channel.legs: T.oak]),
    info("plant_tree", [.living, .bedroom, .office, .dining], "bohemian modern", [Channel.body: T.chalk, Channel.leaves: T.deepLeaf, Channel.soil: T.soil]),
    info("plant_hanging", [.living, .bedroom, .kitchen, .bathroom], "bohemian", [Channel.body: T.clay, Channel.leaves: T.leaf, Channel.soil: T.soil, Channel.hardware: Finish(RGB("#D9C6A5"), .fabric)]),
  ]
  private static let decor: [(String, TypeInfo)] = [
    info("wall_art", [], "modern", centre: 1.45, [Channel.body: T.oak, Channel.mat: T.paper, Channel.picture: T.print]),
    info("wall_mirror", [.hallway, .bathroom, .living, .bedroom], "modern", centre: 1.5, [Channel.body: T.brass, Channel.mirror: T.mirror]),
    info("floor_mirror", [.bedroom, .hallway, .closet], "modern", wall: true, [Channel.body: T.oak, Channel.mirror: T.mirror]),
    info("curtains", [.living, .bedroom, .dining, .office], "modern traditional", [Channel.body: T.linen, Channel.hardware: T.brass]),
    info("vase", [], "modern bohemian", [Channel.body: T.chalk, Channel.leaves: T.olive, Channel.accent: T.terracotta]),
    info("cushion", [.living, .bedroom], "modern bohemian", [Channel.body: T.mustard, Channel.accent: T.snow]),
    info("book_stack", [.living, .office, .bedroom], "modern traditional", [Channel.body: T.terracotta, Channel.accent: T.navy, Channel.paper: T.paper]),
    info("wall_clock", [.kitchen, .living, .office, .dining], "modern scandinavian", [Channel.body: T.oak, Channel.mat: T.paper, Channel.hardware: T.black]),
    info("room_divider", [.bedroom, .living, .office], "japandi bohemian", [Channel.body: T.walnut, Channel.mat: T.paper]),
    info("vase_floor", [.living, .bedroom, .hallway, .dining], "bohemian modern", [Channel.body: T.chalk, Channel.leaves: Finish(RGB("#D9C39A"), .foliage)]),
    info("candles", [.living, .bedroom, .dining, .bathroom], "scandinavian modern", [Channel.body: Finish(RGB("#F3E9D6"), .paint), Channel.hardware: T.brass, Channel.glow: T.glow]),
    info("candlesticks", [.dining, .living], "traditional midCentury", [Channel.body: T.brass, Channel.accent: Finish(RGB("#F3E9D6"), .paint), Channel.glow: T.glow]),
    info("photo_frame", [], "traditional modern", [Channel.body: T.walnut, Channel.mat: T.paper, Channel.picture: T.print]),
    info("sculpture", [.living, .office, .hallway], "modern japandi", [Channel.body: T.chalk, Channel.hardware: T.walnut]),
    info("globe", [.office, .living, .bedroom], "traditional", [Channel.body: Finish(RGB("#5E93A8"), .paint), Channel.leaves: Finish(RGB("#C9B27A"), .foliage), Channel.hardware: T.brass, Channel.legs: T.walnut]),
    info("fruit_bowl", [.kitchen, .dining], "farmhouse modern", [Channel.body: T.chalk, Channel.accent: Finish(RGB("#C23B34"), .plastic), Channel.second: Finish(RGB("#EC9138"), .plastic), Channel.leaves: Finish(RGB("#86A94B"), .foliage)]),
    info("basket", [.living, .bedroom, .bathroom, .closet], "bohemian scandinavian", [Channel.body: Finish(RGB("#C9A877"), .fabric), Channel.hardware: T.cognac, Channel.accent: T.snow]),
    info("doll", [.bedroom, .living], "traditional bohemian", [Channel.body: Finish(RGB("#8FB9D6"), .velvet), Channel.second: Finish(RGB("#FBF4E9"), .velvet), Channel.accent: Finish(RGB("#E5737A"), .velvet), Channel.skin: Finish(RGB("#F5CFB2"), .paint), Channel.hair: Finish(RGB("#A85F3A"), .paint), Channel.makeup: Finish(RGB("#F2A091"), .paint), Channel.eyes: Finish(RGB("#5B8C6E"), .plastic), Channel.eyeWhite: Finish(RGB("#FFFFFF"), .plastic), Channel.lashes: Finish(RGB("#3B2723"), .paint)]),
    info("fashion_doll", [.bedroom, .living], "modern maximalist", [Channel.body: Finish(RGB("#EE5FA0"), .velvet), Channel.second: Finish(RGB("#F9BFD8"), .velvet), Channel.accent: Finish(RGB("#D92B7E"), .plastic), Channel.skin: Finish(RGB("#F3C6A5"), .plastic), Channel.hair: Finish(RGB("#F3D28A"), .plastic), Channel.makeup: Finish(RGB("#E0568F"), .plastic), Channel.eyes: Finish(RGB("#3FA7D6"), .plastic), Channel.eyeWhite: Finish(RGB("#FFFFFF"), .plastic), Channel.lashes: Finish(RGB("#33221F"), .plastic)]),
    info("teddy_bear", [.bedroom, .living], "traditional", [Channel.body: Finish(RGB("#B98253"), .velvet), Channel.accent: Finish(RGB("#EBCFA6"), .velvet), Channel.hardware: T.blackPlastic, Channel.second: Finish(RGB("#C4473F"), .fabric)]),
    info("toy_robot", [.bedroom, .living, .office], "midCentury", [Channel.body: Finish(RGB("#6FA5B5"), .metal), Channel.accent: Finish(RGB("#D5503F"), .plastic), Channel.hardware: Finish(RGB("#4A4D52"), .metal), Channel.second: Finish(RGB("#F0C04A"), .plastic)]),
    info("toy_blocks", [.bedroom, .living], "scandinavian", [Channel.body: Finish(RGB("#D5574A"), .paint), Channel.accent: Finish(RGB("#4E8FB5"), .paint), Channel.second: Finish(RGB("#E9B949"), .paint), Channel.border: Finish(RGB("#78A56B"), .paint)]),
    info("dollhouse", [.bedroom, .living], "farmhouse traditional", wall: true, [Channel.body: T.cream, Channel.accent: Finish(RGB("#C4645A"), .paint), Channel.second: Finish(RGB("#7FA8B8"), .paint), Channel.hardware: T.birch]),
    info("board_games", [.living, .bedroom], "modern traditional", [Channel.body: Finish(RGB("#35586E"), .paper), Channel.accent: Finish(RGB("#C9503F"), .paper), Channel.second: Finish(RGB("#E5B64C"), .paper), Channel.border: Finish(RGB("#5E8B6C"), .paper)]),
    info("chess_set", [.living, .office], "traditional", [Channel.body: T.walnut, Channel.accent: T.birch, Channel.hardware: T.ebony]),
    info("guitar", [.living, .bedroom, .office], "bohemian industrial", [Channel.body: Finish(RGB("#CE8E4E"), .wood), Channel.legs: T.walnut, Channel.hardware: T.black]),
  ]
  private static let kitchen: [(String, TypeInfo)] = [
    info("base_cabinet", [.kitchen], "modern traditional", wall: true, name: "Kitchen base cabinet", [Channel.body: T.sagePaint, Channel.top: T.marble, Channel.hardware: T.brass]),
    info("wall_cabinet", [.kitchen], "modern traditional", [Channel.body: T.sagePaint, Channel.hardware: T.brass]),
    info("tall_cabinet", [.kitchen], "modern traditional", wall: true, [Channel.body: T.sagePaint, Channel.hardware: T.brass]),
    info("kitchen_island", [.kitchen], "modern farmhouse", [Channel.body: T.sagePaint, Channel.top: T.oak, Channel.hardware: T.brass]),
    info("sink_cabinet", [.kitchen], "modern traditional", wall: true, height: (1.12, 1.17, 1.2), [Channel.body: T.sagePaint, Channel.top: T.marble, Channel.hardware: T.steel]),
    info("refrigerator", [.kitchen], "modern", wall: true, [Channel.body: Finish(RGB("#D3D6D8"), .metal), Channel.hardware: T.steel]),
    info("range", [.kitchen], "modern", wall: true, name: "Cooker with oven", [Channel.body: Finish(RGB("#D3D6D8"), .metal), Channel.glass: T.smoked, Channel.hardware: T.black]),
    info("range_hood", [.kitchen], "modern", name: "Cooker hood", [Channel.body: Finish(RGB("#D3D6D8"), .metal)]),
    info("dishwasher", [.kitchen], "modern", wall: true, [Channel.body: Finish(RGB("#D3D6D8"), .metal), Channel.hardware: T.black]),
    info("microwave", [.kitchen], "modern", [Channel.body: T.whitePlastic, Channel.glass: T.smoked, Channel.hardware: T.steel]),
    info("washer", [.bathroom, .closet, .kitchen], "modern", wall: true, [Channel.body: T.whitePlastic, Channel.glass: T.smoked, Channel.hardware: T.steel]),
    info("dryer", [.bathroom, .closet, .kitchen], "modern", wall: true, [Channel.body: T.whitePlastic, Channel.glass: T.smoked, Channel.hardware: T.steel]),
    info("coffee_maker", [.kitchen, .office], "modern", [Channel.body: T.blackPlastic, Channel.glass: T.smoked, Channel.hardware: T.steel]),
    info("toaster", [.kitchen], "modern midCentury", [Channel.body: T.steel, Channel.hardware: T.blackPlastic]),
  ]
  private static let bath: [(String, TypeInfo)] = [
    info("toilet", [.bathroom], "modern", wall: true, [Channel.body: T.porcelain, Channel.hardware: T.steel]),
    info("bathtub", [.bathroom], "modern traditional", wall: true, [Channel.body: T.porcelain, Channel.hardware: T.brass]),
    info("shower", [.bathroom], "modern", wall: true, [Channel.body: T.porcelain, Channel.glass: T.glass, Channel.hardware: T.steel]),
    info("bath_vanity", [.bathroom], "modern scandinavian", wall: true, height: (0.93, 0.98, 1.03), [Channel.body: T.oak, Channel.top: T.porcelain, Channel.hardware: T.brass]),
    info("pedestal_sink", [.bathroom], "traditional", wall: true, [Channel.body: T.porcelain, Channel.hardware: T.steel]),
    info("medicine_cabinet", [.bathroom], "modern", [Channel.body: T.oak, Channel.mirror: T.mirror]),
    info("towel_rail", [.bathroom], "modern", centre: 0.95, height: (0.3, 0.5, 0.7), name: "Towel rail with towel", [Channel.body: T.brass, Channel.accent: T.sage]),
  ]
  private static let electronics: [(String, TypeInfo)] = [
    info("tv_55", [.living, .bedroom], "modern", centre: 1.1, [Channel.body: T.blackPlastic, Channel.screen: T.screen]),
    info("tv_65", [.living], "modern", centre: 1.1, [Channel.body: T.blackPlastic, Channel.screen: T.screen]),
    info("monitor", [.office], "modern", [Channel.body: T.blackPlastic, Channel.screen: T.screen]),
    info("laptop", [.office, .living], "modern", [Channel.body: Finish(RGB("#BFC3C6"), .metal), Channel.screen: T.screen, Channel.hardware: T.blackPlastic]),
    info("speaker_floor", [.living], "modern midCentury", [Channel.body: T.walnut, Channel.hardware: T.blackPlastic]),
    info("soundbar", [.living], "modern", [Channel.body: T.charcoal, Channel.hardware: T.blackPlastic]),
    info("desktop_computer", [.office, .bedroom], "modern", [Channel.body: T.aluminum, Channel.screen: T.screen, Channel.hardware: T.whitePlastic]),
    info("pc_tower", [.office, .bedroom], "modern industrial", [Channel.body: T.blackPlastic, Channel.glass: T.smoked, Channel.hardware: Finish(RGB("#45494E"), .metal), Channel.glow: Finish(RGB("#7FD6FF"), .glow)]),
    info("keyboard_mouse", [.office, .bedroom], "modern", [Channel.body: T.aluminum, Channel.hardware: T.whitePlastic]),
    info("game_console", [.living, .bedroom], "modern", [Channel.body: T.whitePlastic, Channel.hardware: T.blackPlastic, Channel.accent: Finish(RGB("#4C9BE8"), .plastic)]),
    info("handheld_console", [.living, .bedroom], "modern", [Channel.body: T.blackPlastic, Channel.screen: T.screen, Channel.accent: Finish(RGB("#2FB4D9"), .plastic), Channel.second: Finish(RGB("#F0564A"), .plastic)]),
    info("retro_console", [.living, .bedroom], "midCentury", [Channel.body: Finish(RGB("#D6D3CC"), .plastic), Channel.hardware: Finish(RGB("#56575B"), .plastic), Channel.accent: Finish(RGB("#C6403A"), .plastic), Channel.second: Finish(RGB("#8B8D92"), .plastic)]),
    info("game_controller", [.living, .bedroom], "modern", [Channel.body: T.whitePlastic, Channel.hardware: T.blackPlastic, Channel.accent: Finish(RGB("#4C9BE8"), .plastic)]),
    info("headphones", [.office, .living, .bedroom], "modern", [Channel.body: T.blackPlastic, Channel.hardware: T.oak, Channel.accent: T.cognac]),
    info("record_player", [.living, .bedroom], "midCentury modern", [Channel.body: T.walnut, Channel.hardware: T.blackPlastic, Channel.accent: T.terracottaPaint, Channel.glass: T.glass]),
    info("smart_speaker", [.living, .kitchen, .bedroom], "modern", [Channel.body: T.charcoal, Channel.hardware: T.blackPlastic, Channel.accent: Finish(RGB("#5CC3E6"), .plastic)]),
    info("printer", [.office], "modern", [Channel.body: T.whitePlastic, Channel.hardware: Finish(RGB("#5A5E63"), .plastic), Channel.paper: T.paper, Channel.screen: T.screen]),
    info("arcade_cabinet", [.living, .bedroom], "industrial maximalist", wall: true, [Channel.body: T.blackPlastic, Channel.accent: Finish(RGB("#D2483F"), .paint), Channel.screen: T.screen, Channel.glow: Finish(RGB("#FFD36B"), .glow)]),
  ]
}
