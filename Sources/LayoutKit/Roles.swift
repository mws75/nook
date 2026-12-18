import DesignCore
import Foundation

/// What a piece does in a room, so rules can speak of "a chair at a table" whatever the catalog calls it.
enum Role: Sendable {
  case sofa, armchair, chair, stool, officeChair, ottoman, bench
  case coffeeTable, sideTable, nightstand, diningTable, desk, console
  case bed, crib, tvStand, tv, tallStorage, lowStorage, coatRack, divider
  case floorLamp, plant, floorMirror, speaker
  case counter, fridge, tallKitchen, island, toilet, tub, shower, vanity
  case rug, curtains, other

  static let byType: [String: Role] = [
    "sofa_3seat": .sofa, "sofa_4seat": .sofa, "sofa_apartment": .sofa, "loveseat": .sofa, "sectional_l": .sofa, "sofa_chaise": .sofa, "sofa_bed": .sofa,
    "daybed": .sofa, "armchair": .armchair, "accent_chair": .armchair, "recliner": .armchair, "chaise_lounge": .armchair, "rocking_chair": .armchair,
    "ottoman": .ottoman, "pouf": .ottoman, "bench_entry": .bench, "bench_dining": .chair, "dining_chair": .chair, "bar_stool": .stool, "office_chair": .officeChair,
    "coffee_table_rect": .coffeeTable, "coffee_table_round": .coffeeTable, "side_table": .sideTable, "console_table": .console,
    "dining_table_4": .diningTable, "dining_table_6": .diningTable, "dining_table_8": .diningTable, "dining_table_round": .diningTable,
    "desk": .desk, "desk_compact": .desk, "desk_standing": .desk, "desk_l": .desk,
    "bed_twin": .bed, "bed_full": .bed, "bed_queen": .bed, "bed_king": .bed, "bunk_bed": .bed, "crib": .crib, "nightstand": .nightstand,
    "dresser": .lowStorage, "chest_drawers": .lowStorage, "sideboard": .lowStorage, "filing_cabinet": .lowStorage, "shoe_cabinet": .lowStorage,
    "wardrobe": .tallStorage, "bookcase": .tallStorage, "cube_shelf": .tallStorage, "display_cabinet": .tallStorage, "tv_stand": .tvStand,
    "coat_rack": .coatRack, "room_divider": .divider, "floor_lamp": .floorLamp, "arc_lamp": .floorLamp, "plant_medium": .plant, "plant_tree": .plant,
    "floor_mirror": .floorMirror, "speaker_floor": .speaker, "base_cabinet": .counter, "sink_cabinet": .counter, "range": .counter, "dishwasher": .counter,
    "refrigerator": .fridge, "tall_cabinet": .tallKitchen, "kitchen_island": .island, "washer": .lowStorage, "dryer": .lowStorage,
    "toilet": .toilet, "bathtub": .tub, "shower": .shower, "bath_vanity": .vanity, "pedestal_sink": .vanity,
    "tv_55": .tv, "tv_65": .tv, "curtains": .curtains,
  ]
  /// Chairs people pull out: they tuck under tables and are never in the way of a walkway.
  var isMovableSeat: Bool { switch self { case .chair, .stool, .officeChair: true; default: false } }
  var isTable: Bool { switch self { case .diningTable, .desk, .island, .console: true; default: false } }
}

extension Asset {
  var role: Role {
    if support == .rug { return .rug }
    if let t = type, let r = Role.byType[t] { return r }
    guard support == .floor else { return .other }
    // Imported models: judge by category and size.
    switch category {
    case .seating: return size.x > 1.2 ? .sofa : .armchair
    case .beds: return .bed
    case .tables: return size.y < 0.55 ? .coffeeTable : max(size.x, size.z) < 0.7 ? .sideTable : .diningTable
    case .storage: return size.y > 1.25 ? .tallStorage : .lowStorage
    case .lighting: return .floorLamp
    case .plants: return .plant
    default: return .other
    }
  }
}
