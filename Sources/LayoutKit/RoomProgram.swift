import DesignCore
import Foundation

/// What a room usually needs, as catalog type ids in order of importance.
public enum RoomProgram {
  /// `area` is in square metres.
  public static func types(kind: RoomKind, area: Double, style: DesignStyle?) -> [String] {
    var p = Program(area: area, style: style)
    switch kind {
    case .living: p.living()
    case .bedroom: p.bedroom()
    case .dining: p.dining()
    case .kitchen: p.kitchen()
    case .bathroom: p.bathroom()
    case .office: p.office()
    case .hallway: p.hallway()
    case .closet: p.closet()
    case .other: if area > 8 { p.living() } else { p.hallway() }
    }
    return p.out
  }
  /// For a room in a real plan: adds curtains for each window, and a table to the living room when the home has no dining room.
  public static func types(plan: FloorPlan, room: UUID, style: DesignStyle?) -> [String] {
    guard let r = plan.room(room), let s = RoomSpace(plan, room) else { return [] }
    let eatsElsewhere = plan.rooms.contains { $0.kind == .dining } || plan.rooms.contains { $0.id != room && $0.kind == .kitchen && (RoomSpace(plan, $0.id)?.area ?? 0) > 12 }
    let largest = plan.rooms.filter { $0.kind == .living }.max { abs(Geo.signedArea(plan.polygon($0))) < abs(Geo.signedArea(plan.polygon($1))) }?.id
    var out: [String]
    if r.kind == .living && !eatsElsewhere && largest == room && s.area > 14 {
      // Give the table about a third of the room.
      out = types(kind: .living, area: s.area * 0.68, style: style)
      let big = s.area > 30, table = big ? "dining_table_6" : s.area > 20 ? "dining_table_4" : "dining_table_round", seats = big ? 6 : s.area > 20 ? 4 : 2
      let at = min(out.count, 4)
      out.insert(contentsOf: [table] + Array(repeating: "dining_chair", count: seats), at: at)
      out.append("pendant")
    } else { out = types(kind: r.kind, area: s.area, style: style) }
    if r.kind == .kitchen { // Units need wall: leave more than half of it free for doors and corners.
      let wide: [String: Double] = ["sink_cabinet": 0.91, "range": 0.76, "refrigerator": 0.91, "base_cabinet": 0.61, "dishwasher": 0.61, "tall_cabinet": 0.61]
      let wall = s.edges.reduce(0) { $0 + $1.length } - s.doors.reduce(0) { $0 + $1.width }
      for t in ["tall_cabinet", "base_cabinet", "base_cabinet", "dishwasher"] where out.reduce(0, { $0 + (wide[$1] ?? 0) }) > wall * 0.45 {
        if let i = out.lastIndex(of: t), t != "base_cabinet" || out.filter({ $0 == t }).count > 1 { out.remove(at: i) }
      }
      if out.filter({ $0 == "base_cabinet" }).count < 2 { out.removeAll { $0 == "plant_small" } } // The microwave fills the only worktop.
    }
    let n = s.windows.count
    if let i = out.firstIndex(of: "curtains") { out.replaceSubrange(i...i, with: Array(repeating: "curtains", count: n)) }
    if s.windows.isEmpty { out.removeAll { $0 == "curtains" } }
    return out
  }
}

/// Builds a list, adding optional furniture only while the floor stays comfortably open.
private struct Program {
  let area: Double, style: DesignStyle?
  var out: [String] = []
  private var used = 0.0
  init(area: Double, style: DesignStyle?) { self.area = area; self.style = style }

  /// Typical footprints in square metres, for budgeting only.
  private static let footprint: [String: Double] = [
    "loveseat": 1.23, "sofa_apartment": 1.57, "sofa_3seat": 1.9, "sofa_4seat": 2.38, "sectional_l": 4.2, "armchair": 0.83, "accent_chair": 0.47, "chaise_lounge": 1.36, "rocking_chair": 0.56,
    "pouf": 0.25, "ottoman": 0.39, "coffee_table_rect": 0.74, "coffee_table_round": 0.81, "side_table": 0.28, "tv_stand": 0.7, "bookcase": 0.27, "cube_shelf": 0.3, "sideboard": 0.7, "display_cabinet": 0.6,
    "floor_lamp": 0.16, "arc_lamp": 0.39, "plant_medium": 0.25, "plant_tree": 0.64, "console_table": 0.53, "bed_twin": 2.15, "bed_full": 2.95, "bed_queen": 3.47, "bed_king": 4.3, "nightstand": 0.28, "dresser": 0.7,
    "chest_drawers": 0.42, "wardrobe": 0.74, "bench_entry": 0.49, "floor_mirror": 0.25, "dining_table_4": 1.1, "dining_table_6": 1.67, "dining_table_8": 2.34, "dining_table_round": 1.49, "dining_chair": 0.2, "bench_dining": 0.5,
    "desk": 1.16, "desk_compact": 0.74, "desk_l": 2.2, "office_chair": 0.3, "filing_cabinet": 0.21, "base_cabinet": 0.37, "sink_cabinet": 0.56, "range": 0.5, "dishwasher": 0.37, "refrigerator": 0.78, "tall_cabinet": 0.37,
    "kitchen_island": 1.11, "bar_stool": 0.18, "toilet": 0.37, "bath_vanity": 0.5, "pedestal_sink": 0.25, "bathtub": 1.16, "shower": 0.83, "shoe_cabinet": 0.18, "coat_rack": 0.2, "washer": 0.56, "room_divider": 0.45,
  ]
  private func likes(_ s: DesignStyle...) -> Bool { style.map(s.contains) ?? false }
  private var sparse: Bool { likes(.minimalist, .japandi) }
  mutating func need(_ t: String...) { for x in t { out.append(x); used += Self.footprint[x] ?? 0 } }
  /// Added only if the floor stays under about 42% covered (36% for calmer styles).
  mutating func want(_ t: String..., up to: Double? = nil) {
    let sum = t.reduce(0) { $0 + (Self.footprint[$1] ?? 0) }
    if (used + sum) / area <= (to ?? (sparse ? 0.34 : 0.42)) { for x in t { out.append(x) }; used += sum }
  }
  private mutating func walls(_ n: Int) { for _ in 0..<(sparse ? min(1, n) : likes(.maximalist, .eclectic) ? n + 1 : n) { out.append("wall_art") } }

  mutating func living() {
    switch area {
    case ..<9: need("loveseat")
    case ..<14: need("sofa_apartment")
    case ..<24: need("sofa_3seat")
    default: if likes(.modern, .minimalist) { need("sectional_l") } else if area > 30 { need("sofa_4seat") } else { need("sofa_3seat") }
    }
    let round = likes(.midCentury, .bohemian, .scandinavian, .japandi) || area < 9
    need(round ? "coffee_table_round" : "coffee_table_rect")
    want("tv_stand"); if out.contains("tv_stand") { out.append(area > 22 ? "tv_65" : "tv_55") }
    out.append(area > 17 ? "rug_rect_large" : "rug_rect_small")
    let chair = likes(.midCentury, .scandinavian, .modern, .minimalist) ? "accent_chair" : likes(.farmhouse) ? "rocking_chair" : "armchair"
    if area >= 11 { want(chair) }
    if area >= 10 { want("side_table") }
    want(likes(.midCentury) && area > 14 ? "arc_lamp" : "floor_lamp")
    out.append("curtains"); walls(1)
    if area >= 17 && !sparse { want(chair) }
    if out.contains("side_table") { out.append("table_lamp") }
    want(area > 13 ? "plant_tree" : "plant_medium")
    if area >= 13 { want("bookcase") }
    if likes(.bohemian, .maximalist, .eclectic) { want("pouf"); out.append("plant_hanging") }
    if area >= 20 { want(likes(.traditional, .farmhouse) ? "display_cabinet" : "sideboard"); if out.contains("sideboard") { out += ["vase", "wall_mirror"] } }
    if likes(.traditional, .maximalist) && area > 16 { out.append("chandelier") } else { out.append("ceiling_light") }
    out += sparse ? ["vase"] : ["book_stack", "plant_small"]
    walls(area > 20 ? 1 : 0)
    if area >= 24 { want("console_table"); want("plant_medium"); want("bookcase") }
  }
  mutating func bedroom() {
    let bed = area < 8.2 ? "bed_twin" : area < 10 ? "bed_full" : area < 17 ? "bed_queen" : "bed_king"
    need(bed, "nightstand")
    if area >= 8.5 { need("nightstand") }
    if area >= 8 { want("wardrobe", up: 0.5) } else { want("chest_drawers", up: 0.5) }
    out += area >= 8.5 ? ["table_lamp", "table_lamp", "curtains"] : ["table_lamp", "curtains"]
    out.append(area > 14 ? "rug_rect_large" : "rug_rect_small")
    walls(1)
    if area >= 11 { want("dresser", up: 0.46); if out.contains("dresser") { out.append("wall_mirror") } }
    want(likes(.bohemian, .coastal, .eclectic, .maximalist) && area > 13 ? "plant_tree" : "plant_medium", up: 0.46)
    if area >= 14 { want("bench_entry") }
    if area >= 15 { want(likes(.maximalist, .traditional) ? "chaise_lounge" : "armchair"); want("floor_lamp") }
    if area >= 12 { want("floor_mirror") }
    out += ["ceiling_light", "book_stack", sparse ? "vase" : "plant_small"]
  }
  mutating func dining() {
    if area < 8 { need("dining_table_round", "dining_chair", "dining_chair"); if area > 6.5 { need("dining_chair", "dining_chair") } }
    else {
      let seats = area < 11 ? 4 : area < 18 ? 6 : 8
      need(seats == 4 ? "dining_table_4" : seats == 6 ? "dining_table_6" : "dining_table_8")
      let bench = likes(.farmhouse, .japandi)
      if bench { need("bench_dining") }
      for _ in 0..<(bench ? seats - 2 : seats) { need("dining_chair") }
    }
    out += [likes(.traditional, .maximalist) ? "chandelier" : "pendant"]
    if area >= 9 { want("sideboard", up: 0.46) }
    out += ["curtains"]; if area > 10 { out.append("rug_rect_large") }
    walls(1)
    out.append("vase")
    if out.contains("sideboard") { out.append("table_lamp") }
    want("plant_tree"); if area > 14 { want(likes(.traditional, .farmhouse) ? "display_cabinet" : "plant_medium") }
  }
  mutating func kitchen() {
    need("sink_cabinet", "range", "refrigerator", "base_cabinet")
    if area >= 5.5 { want("dishwasher", "base_cabinet", up: 0.5) }
    if area >= 8 { want("base_cabinet", "tall_cabinet", up: 0.45) }
    out += ["range_hood", "wall_cabinet", "wall_cabinet"]
    if area >= 14 { want("kitchen_island", "bar_stool", "bar_stool"); if out.contains("kitchen_island") { out += ["pendant", "pendant"] } }
    else if area >= 10.5 { want("dining_table_round", "dining_chair", "dining_chair", up: 0.48); if out.contains("dining_table_round") { out.append("pendant") } }
    out += ["ceiling_light", "microwave", "plant_small", "wall_clock"]
    if area >= 7 { out.append("rug_runner") }
  }
  mutating func bathroom() {
    need("toilet", area < 3 ? "pedestal_sink" : "bath_vanity")
    if area >= 4.2 { need("bathtub") } else if area >= 2.4 { need("shower") }
    if area >= 7.5 { want("shower", up: 0.5) }
    out += [area < 3 ? "medicine_cabinet" : "wall_mirror", "towel_rail", "ceiling_light"]
    if area >= 6 { want("plant_medium", up: 0.5) } else { out.append("plant_small") }
  }
  mutating func office() {
    need(area < 8 ? "desk_compact" : area > 16 && likes(.modern, .industrial) ? "desk_l" : "desk", "office_chair")
    want("bookcase", up: 0.45)
    out += ["monitor", "desk_lamp", "curtains"]
    if area > 6 { out.append("rug_rect_small") }
    walls(1)
    want("plant_medium")
    if area >= 8 { want("filing_cabinet"); want("armchair"); want("floor_lamp") }
    if area >= 12 { want("bookcase"); want("side_table"); if area > 15 { want("sofa_apartment") } }
    out += ["ceiling_light", "wall_shelf", "plant_small"]
  }
  mutating func hallway() {
    if area >= 3 { want("shoe_cabinet", up: 0.25) }
    if area >= 4 { want("bench_entry", up: 0.25) }
    if area >= 7 { want("console_table", up: 0.25); if out.contains("console_table") { out += ["table_lamp", "vase"] } }
    want("coat_rack", up: 0.25)
    out += ["wall_mirror", "wall_art", "ceiling_light"]
    if area >= 5 { out.append("rug_runner") }
  }
  mutating func closet() {
    if area >= 1.8 { want("wardrobe", up: 0.5); want("wardrobe", up: 0.45); want("shoe_cabinet", up: 0.45) }
    out.append("ceiling_light")
    if area >= 4 { out.append("wall_mirror") }
  }
}
