import DesignCore

/// A style choice for one furniture type, such as which legs a sofa has. Stored in `AssetSource.parametric(options:)`.
public struct StyleOption: Hashable, Sendable, Identifiable {
  public struct Choice: Hashable, Sendable, Identifiable {
    public var id: String, title: String
  }
  /// Key in the options dictionary.
  public var id: String
  public var title: String
  public var choices: [Choice]
  public var standard: String { choices[0].id }
}

public extension FurnitureBuilder {
  /// Choices offered for a type, the first of each being the default. Empty for types with one look.
  static func options(for type: String) -> [StyleOption] { styleTable[type] ?? [] }
  /// The choice in effect, falling back to the default for missing or unknown values.
  static func choice(_ key: String, for type: String, in options: [String: String]) -> String? {
    guard let o = styleTable[type]?.first(where: { $0.id == key }) else { return nil }
    return o.choices.contains { $0.id == options[key] } ? options[key] : o.standard
  }
}

private func option(_ id: String, _ title: String, _ choices: KeyValuePairs<String, String>) -> StyleOption {
  StyleOption(id: id, title: title, choices: choices.map { .init(id: $0.key, title: $0.value) })
}
private extension StyleOption {
  /// Same option with a different default.
  func first(_ c: String) -> StyleOption { var o = self; o.choices.sort { a, b in a.id == c && b.id != c }; return o }
}

private let styleTable: [String: [StyleOption]] = {
  let arms = option("arms", "Arms", ["track": "Square", "round": "Rounded", "slim": "Slim"])
  let sofaLegs = option("legs", "Legs", ["tapered": "Wood, tapered", "block": "Wood, block", "metal": "Metal", "plinth": "To the floor"])
  let back = option("back", "Back", ["cushions": "Loose cushions", "channel": "Channelled", "tight": "Plain"])
  let pillows = option("pillows", "Throw pillows", ["yes": "Yes", "no": "No"])
  let side = option("side", "Long side", ["right": "Right", "left": "Left"])
  let tableLegs = option("legs", "Legs", ["tapered": "Tapered", "square": "Square", "hairpin": "Hairpin", "panel": "Panel ends"])
  let corners = option("corners", "Corners", ["soft": "Soft", "round": "Round", "square": "Square"])
  let shelf = option("shelf", "Lower shelf", ["yes": "Yes", "no": "No"])
  let headboard = option("headboard", "Headboard", ["padded": "Padded", "panel": "Wood panel", "slats": "Slats", "arch": "Arched"])
  let blanket = option("blanket", "Blanket", ["yes": "Yes", "no": "No"])
  let front = option("front", "Fronts", ["flat": "Flat", "shaker": "Framed", "fluted": "Fluted"])
  let handles = option("handles", "Handles", ["bar": "Bar", "knob": "Knob", "none": "None"])
  let boxLegs = option("legs", "Base", ["tapered": "Tapered legs", "metal": "Metal frame", "plinth": "Plinth"])
  let shade = option("shade", "Shade", ["drum": "Drum", "cone": "Cone", "globe": "Globe"])
  let border = option("border", "Edge", ["band": "Border", "fringe": "Fringe", "none": "Plain"])
  let fridge = option("doors", "Doors", ["bottom": "Freezer below", "top": "Freezer above", "side": "Side by side"])
  let tv = option("mount", "Mounting", ["wall": "On the wall", "stand": "On feet"])
  let hair = option("hair", "Hair", ["long": "Long waves", "straight": "Long and straight", "ponytail": "High ponytail", "pigtails": "High pigtails", "buns": "Space buns", "bob": "Bob", "curls": "Natural curls"])
  let bed = [headboard, blanket]
  let sofa = [arms, back, sofaLegs, pillows]
  let dining = [tableLegs, corners]
  return [
    "sofa_3seat": sofa, "sofa_4seat": sofa, "sofa_apartment": [arms.first("slim"), back, sofaLegs, pillows], "loveseat": [arms.first("round"), back, sofaLegs, pillows],
    "sectional_l": [side] + sofa, "sofa_chaise": [side] + sofa, "sofa_bed": [arms, back, sofaLegs.first("plinth"), pillows],
    "armchair": [option("shape", "Shape", ["classic": "Classic", "barrel": "Barrel", "wing": "Wing back"]), sofaLegs, pillows],
    "accent_chair": [option("shape", "Shape", ["shell": "Curved shell", "slipper": "Straight back"]), sofaLegs.first("tapered")],
    "chaise_lounge": [sofaLegs, pillows], "ottoman": [sofaLegs],
    "pouf": [option("shape", "Shape", ["knit": "Ribbed", "plain": "Smooth"])],
    "bench_entry": [tableLegs], "bench_dining": [tableLegs.first("panel")],
    "dining_chair": [option("back", "Back", ["panel": "Curved panel", "spindle": "Spindles", "ladder": "Ladder", "padded": "Padded"])],
    "bar_stool": [option("back", "Back", ["low": "Low back", "none": "None"])], "office_chair": [option("arms", "Arms", ["yes": "Yes", "no": "No"])],
    "coffee_table_rect": [tableLegs, corners, shelf], "side_table": [tableLegs, corners, shelf], "console_table": [tableLegs.first("square"), corners, shelf],
    "coffee_table_round": [option("base", "Base", ["legs": "Three legs", "drum": "Drum", "pedestal": "Pedestal"])],
    "dining_table_4": dining, "dining_table_6": dining, "dining_table_8": [tableLegs.first("panel"), corners],
    "dining_table_round": [option("base", "Base", ["pedestal": "Pedestal", "tulip": "Tulip", "legs": "Four legs"])],
    "desk": [option("drawers", "Drawers", ["right": "Right", "left": "Left", "no": "None"]), tableLegs, corners], "desk_compact": [tableLegs, corners], "desk_l": [side, tableLegs.first("square")],
    "bed_twin": bed, "bed_full": bed, "bed_queen": bed, "bed_king": bed, "daybed": [pillows], "bunk_bed": [option("side", "Ladder", ["right": "Right", "left": "Left"])],
    "nightstand": [front, handles.first("knob"), boxLegs], "dresser": [front, handles, boxLegs], "chest_drawers": [front, handles, boxLegs.first("plinth")],
    "wardrobe": [option("doors", "Doors", ["hinged": "Hinged", "sliding": "Sliding", "mirror": "Mirrored"]), front.first("shaker"), handles],
    "bookcase": [option("books", "Books", ["yes": "Yes", "no": "Empty"])], "cube_shelf": [option("bins", "Filled", ["yes": "Yes", "no": "Empty"])],
    "tv_stand": [front.first("fluted"), handles.first("none"), boxLegs], "sideboard": [front, handles.first("knob"), boxLegs], "display_cabinet": [handles.first("knob"), boxLegs.first("plinth")],
    "filing_cabinet": [handles], "shoe_cabinet": [handles],
    "wall_shelf": [option("brackets", "Brackets", ["no": "Hidden", "yes": "Visible"])],
    "floor_lamp": [shade, option("base", "Base", ["disc": "Disc", "tripod": "Tripod"])], "table_lamp": [shade, option("base", "Base", ["gourd": "Rounded", "column": "Column", "tripod": "Tripod"])],
    "pendant": [option("shade", "Shade", ["dome": "Dome", "globe": "Globe", "cone": "Cone", "drum": "Drum"])], "wall_sconce": [shade.first("cone")],
    "rug_rect_small": [border], "rug_rect_large": [border], "rug_round": [border], "rug_runner": [border.first("fringe")],
    "plant_small": [option("kind", "Plant", ["pilea": "Round leaves", "snake": "Snake plant", "succulent": "Succulent"])],
    "plant_medium": [option("kind", "Plant", ["monstera": "Monstera", "snake": "Snake plant", "palm": "Palm"]), option("stand", "Stand", ["yes": "Yes", "no": "No"])],
    "plant_tree": [option("kind", "Plant", ["fiddle": "Fiddle-leaf fig", "olive": "Olive tree", "palm": "Palm"])],
    "wall_art": [option("mat", "Mount", ["yes": "Yes", "no": "No"]), option("frame", "Frame", ["thin": "Thin", "wide": "Wide"])],
    "wall_mirror": [option("shape", "Shape", ["round": "Round", "arch": "Arched", "rect": "Rectangular"])], "floor_mirror": [option("shape", "Shape", ["arch": "Arched", "rect": "Rectangular"])],
    "curtains": [option("drawn", "Curtains", ["open": "Open", "closed": "Closed"])],
    "vase": [option("shape", "Shape", ["classic": "Classic", "bottle": "Bottle", "round": "Round", "gourd": "Double curve", "cylinder": "Straight"]), option("stems", "Stems", ["yes": "Yes", "no": "None"])],
    "cushion": [option("edge", "Edge", ["piped": "Piped", "plain": "Plain"])],
    "base_cabinet": [option("layout", "Layout", ["doors": "Doors", "drawers": "Drawers"]), front.first("shaker"), handles], "wall_cabinet": [front.first("shaker"), handles],
    "tall_cabinet": [front.first("shaker"), handles], "kitchen_island": [front.first("shaker"), handles], "sink_cabinet": [front.first("shaker"), handles], "bath_vanity": [front, handles],
    "refrigerator": [fridge], "bathtub": [option("style", "Style", ["freestanding": "Freestanding", "built": "Built in"])],
    "tv_55": [tv], "tv_65": [tv],
    "desktop_computer": [option("tower", "Computer case", ["no": "None", "yes": "Beside the screen"])], "game_console": [option("style", "Style", ["shell": "Curved", "box": "Box"])],
    "vase_floor": [option("filling", "Filling", ["pampas": "Pampas grass", "branches": "Leafy branches", "none": "None"])], "candles": [option("set", "Candles", ["three": "Three on a tray", "one": "One"])],
    "photo_frame": [option("mat", "Mount", ["yes": "Yes", "no": "No"])], "sculpture": [option("shape", "Shape", ["arches": "Arches", "knot": "Knot", "stones": "Stacked stones"])],
    "basket": [option("filling", "Filling", ["blanket": "Blanket", "none": "Empty"])], "doll": [hair.first("pigtails")], "fashion_doll": [hair, option("outfit", "Outfit", ["party": "Party dress", "street": "Jacket and flares", "skirt": "Sweater and skirt", "gown": "Evening gown"])],
  ]
}()
