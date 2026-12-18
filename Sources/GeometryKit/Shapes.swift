import DesignCore
import simd

/// Collects boxes and surfaces, keeping every one inside the item.
private struct ShapeList {
  let s: Spec
  var boxes: [LocalBox] = [], surfaces: [LocalBox] = []
  private func clip(_ a: V3, _ b: V3) -> LocalBox {
    let lo = V3(-s.w / 2, 0, -s.d / 2), hi = V3(s.w / 2, s.h, s.d / 2)
    return LocalBox(min: Vec3(simd_clamp(simd_min(a, b), lo, hi)), max: Vec3(simd_clamp(simd_max(a, b), lo, hi)))
  }
  mutating func box(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float) {
    let b = clip([x0, y0, z0], [x1, y1, z1]), e = b.max - b.min
    if e.min() > 1e-4 { boxes.append(b) }
  }
  mutating func surface(_ x0: Float, _ x1: Float, _ y: Float, _ z0: Float, _ z1: Float) {
    let b = clip([x0, y, z0], [x1, y, z1])
    if b.max.x - b.min.x > 0.05, b.max.z - b.min.z > 0.05 { surfaces.append(b) }
  }
  /// Swaps left and right.
  mutating func mirror() {
    let f = { (b: LocalBox) in LocalBox(min: [-b.max.x, b.min.y, b.min.z], max: [-b.min.x, b.max.y, b.max.z]) }
    boxes = boxes.map(f); surfaces = surfaces.map(f)
  }
}

extension FurnitureBuilder {
  /// Boxes leave real gaps open, such as under tabletops and arc lamps, so chairs tuck in. The main surface comes first.
  static func shape(_ s: Spec) -> ItemShape {
    var l = ShapeList(s: s); let x = s.w / 2, z = s.d / 2, h = s.h
    func whole() { l.box(-x, x, 0, h, -z, z) }
    func wholeWithTop() { whole(); l.surface(-x, x, h, -z, z) }
    func legs(_ half: Float, _ ix: Float, _ iz: Float, _ top: Float) {
      for a in [-x + ix, x - ix] { for b in [-z + iz, z - iz] { l.box(a - half, a + half, 0, top, b - half, b + half) } }
    }
    switch s.type {
    case "sofa_3seat", "sofa_4seat", "sofa_apartment", "loveseat", "sectional_l", "sofa_chaise", "sofa_bed", "armchair":
      if s.type == "armchair", s["shape"] == "barrel" { l.box(-x, x, 0, min(h * 0.72, 0.62), -z, z); l.box(-x, x, 0, h, -z, -z + s.d * 0.4); l.surface(-x * 0.65, x * 0.65, clamp(h * 0.5, 0.34, 0.45), -z + s.d * 0.3, z); break }
      let c = Couch(s), corner = s.type == "sectional_l", chaise = s.type == "sofa_chaise", front = -z + c.run, soft = -z + c.back + 0.2
      l.box(-x, x, 0, c.seatTop, -z, front); l.box(-x, x, 0, h, -z, -z + c.back + 0.1); l.box(-x, -x + c.armW, 0, c.armTop, -z, front)
      if corner {
        l.box(x - c.run, x, 0, c.seatTop, -z, z); l.box(x - c.back - 0.1, x, 0, h, -z, z); l.box(x - c.run, x, 0, c.armTop, z - 0.18, z)
        l.surface(x - c.run, x - c.back - 0.2, c.seatTop, soft, z - 0.18)
      } else {
        l.box(x - c.armW, x, 0, c.armTop, -z, front)
        if chaise { let w = min(0.98, s.w * 0.4); l.box(x - w, x, 0, c.seatTop, -z, z); l.surface(x - w, x - c.armW, c.seatTop, soft, z) }
      }
      l.surface(-x + c.armW, corner ? x - c.run : x - c.armW, c.seatTop, soft, front)
      if s["side"] == "left" { l.mirror() }
      l.surfaces.sort { area($0) > area($1) }
    case "accent_chair", "chaise_lounge", "recliner":
      let seat = s.type == "recliner" ? min(0.66, h * 0.66) : clamp(h * 0.54, 0.34, 0.46), back = s.type == "chaise_lounge" ? Float(0.38) : s.d * 0.38
      l.box(-x, x, 0, seat, -z, z); l.box(-x, x, 0, h, -z, -z + back); l.surface(-x * 0.8, x * 0.8, s.type == "recliner" ? clamp(h * 0.47, 0.4, 0.5) : seat, -z + back, z)
    case "dining_chair", "office_chair", "rocking_chair":
      let seat = s.type == "dining_chair" ? clamp(h * 0.5, 0.42, 0.47) : s.type == "rocking_chair" ? min(0.65, h * 0.64) : clamp(h * 0.43, 0.42, 0.53) + (s["arms"] == "yes" ? 0.2 : 0)
      l.box(-x, x, 0, seat, -z, z); l.box(-x, x, 0, h, -z, -z + min(0.16, s.d * 0.3))
    case "bar_stool":
      l.box(-x, x, 0, stoolSeat(s), -z, z); if s["back"] == "low" { l.box(-x, x, 0, h, -z, -z + s.d * 0.4) }
    case "coffee_table_rect", "side_table", "console_table", "dining_table_4", "dining_table_6", "dining_table_8", "desk", "desk_compact", "desk_standing":
      let y = h - topThickness(s), dining = s.type.hasPrefix("dining"), under = s.type == "desk_compact" ? y - 0.1 : dining && s["legs"] != "panel" ? y - 0.07 : y - 0.03
      l.box(-x, x, under, h, -z, z); l.surface(-x, x, h, -z, z)
      if let r = deskDrawers(s) {
        l.box(r.lowerBound, r.upperBound, 0, h, -z, z - 0.06); let far = r.lowerBound > 0 ? -x + 0.05 : x - 0.05
        for b in [-z + 0.05, z - 0.05] { l.box(far - 0.03, far + 0.03, 0, y, b - 0.03, b + 0.03) }
      } else if s.type == "desk_standing" { for q in [Float(-1), 1] { l.box(q * (x - 0.22) - 0.04, q * (x - 0.22) + 0.04, 0, y, -z + 0.05, z - 0.05) } }
      else if s["legs"] == "panel" { let p = x - s.w * (s["corners"] == "round" ? 0.17 : 0.09) - 0.03; for q in [Float(-1), 1] { l.box(q * p - 0.03, q * p + 0.03, 0, y, -z * 0.9, z * 0.9) } }
      else { let k: Float = s["corners"] == "round" ? 0.17 : 0; legs(0.035, 0.05 + s.w * k, 0.05 + s.d * k, y) }
      if s["shelf"] == "yes", s["legs"] != "panel" { let y = shelfHeight(s); l.box(-x + 0.07, x - 0.07, y - 0.02, y, -z + 0.06, z - 0.06); l.surface(-x + 0.08, x - 0.08, y, -z + 0.06, z - 0.06) }
    case "desk_l":
      let y = h - 0.06, r = min(lDeskDepth, s.d * 0.6), q = min(lDeskDepth, s.w * 0.6)
      l.box(-x, x, y, h, -z, -z + r); l.box(x - q, x, y, h, -z, z)
      for p in [V2(-x + 0.05, -z + 0.05), V2(-x + 0.05, -z + r - 0.05), V2(x - 0.05, -z + 0.05), V2(x - 0.05, z - 0.05), V2(x - q + 0.05, z - 0.05)] { l.box(p.x - 0.03, p.x + 0.03, 0, y, p.y - 0.03, p.y + 0.03) }
      l.surface(-x, x, h, -z, -z + r); l.surface(x - q, x, h, -z + r, z); if s["side"] == "left" { l.mirror() }
    case "coffee_table_round", "dining_table_round":
      // Two overlapping slabs follow the round edge more closely than one square.
      let y = h - topThickness(s) - 0.02
      l.box(-x, x, y, h, -z * 0.6, z * 0.6); l.box(-x * 0.6, x * 0.6, y, h, -z, z); l.box(-x * 0.82, x * 0.82, y, h, -z * 0.82, z * 0.82)
      let f: Float = s["base"] == "drum" ? 0.6 : s["base"] == "legs" ? 0.55 : 0.16; l.box(-x * f, x * f, 0, y, -z * f, z * f)
      if f < 0.2 { l.box(-x * 0.4, x * 0.4, 0, 0.1, -z * 0.4, z * 0.4) }
      l.surface(-x * 0.71, x * 0.71, h, -z * 0.71, z * 0.71)
    case "ottoman", "pouf", "bench_entry", "bench_dining": whole(); let k: Float = s.type == "pouf" ? 0.6 : 0.95; l.surface(-x * k, x * k, h, -z * k, z * k)
    case "bed_twin", "bed_full", "bed_queen", "bed_king":
      let b = Bed(s); l.box(-x, x, 0, b.top + 0.05, -z, z); if b.headboard { l.box(-x, x, 0, h, -z, -z + b.head) } else { l.box(-x * 0.9, x * 0.9, 0, h, -z, -z + 0.5) }
      l.surface(-x * 0.9, x * 0.9, b.top + 0.05, -z + s.d * 0.3, z - 0.06)
    case "bunk_bed":
      let b = Bunk(s); l.box(-x, x, 0, b.lower + 0.05, -z, z); l.box(-x, x, b.upper - 0.24, h, -z, z)
      for a in [-x + 0.03, x - 0.03] { for c in [-z + 0.03, z - 0.03] { l.box(a - 0.03, a + 0.03, 0, h, c - 0.03, c + 0.03) } }
      l.surface(-x * 0.85, x * 0.85, b.lower + 0.05, -z * 0.4, z * 0.9); l.surface(-x * 0.85, x * 0.85, b.upper + 0.05, -z * 0.4, z * 0.9)
    case "daybed":
      let top = min(0.46, h * 0.55); l.box(-x, x, 0, top, -z, z); l.box(-x, x, 0, h, -z, -z + 0.2); for q in [Float(-1), 1] { l.box(q * x, q * (x - 0.05), 0, h, -z, z) }
      l.surface(-x + 0.06, x - 0.06, top, -z + 0.22, z)
    case "nightstand", "dresser", "chest_drawers", "filing_cabinet", "sideboard", "shoe_cabinet", "wardrobe", "display_cabinet", "refrigerator", "dishwasher", "washer", "dryer", "microwave", "speaker_floor", "base_cabinet": wholeWithTop()
    case "tv_stand": wholeWithTop(); let b = tvShelf(s); l.surface(-b.x + 0.02, b.x - 0.02, b.y, -z + 0.02, z - proud(s) - 0.02)
    case "bookcase":
      wholeWithTop()
      if s["books"] == "no" { let n = shelfCount(s), pitch = (h - 0.022 - 0.07) / Float(n); for k in (0..<n).reversed() { l.surface(-x + 0.024, x - 0.024, 0.07 + Float(k) * pitch + 0.022, -z + 0.01, z - 0.004) } }
    case "cube_shelf":
      wholeWithTop(); let g = cubeGrid(s), cw = (s.w - 0.068) / Float(g.columns), ch = (h - 0.068) / Float(g.rows)
      if s["bins"] == "no" { for j in (0..<g.rows).reversed() { for i in 0..<g.columns { let a = -x + 0.034 + cw * Float(i); l.surface(a + 0.01, a + cw - 0.01, 0.034 + ch * Float(j) + (j > 0 ? 0.008 : 0), -z + 0.01, z - 0.002) } } }
    case "wall_shelf": wholeWithTop()
    case "floor_lamp":
      let top = h * 0.75; l.box(-x * 0.75, x * 0.75, 0, 0.04, -z * 0.75, z * 0.75); l.box(-0.03, 0.03, 0, h, -0.03, 0.03); l.box(-x, x, top, h, -z, z)
    case "arc_lamp":
      let r = min(z, s.w * 0.2), low = min(h * 0.62, h * 0.8) - r; l.box(-x, -x + 1.64 * r, 0, 0.06, -r, r); l.box(-x, -x + 1.1 * r, 0, h, -0.05, 0.05); l.box(x - 2 * r, x, low - 0.03, h, -r, r); l.box(-x, x, h * 0.8, h, -0.05, 0.05)
    case "pendant": let t = pendantShadeHeight(s); l.box(-x, x, 0, t, -z, z); l.box(-0.03, 0.03, 0, h, -0.03, 0.03)
    case "plant_medium", "plant_tree":
      let pot = s.type == "plant_tree" ? min(x * 0.44, 0.2) : min(x * 0.56, h * 0.2), up = h * (s.type == "plant_tree" ? 0.38 : 0.32); l.box(-pot, pot, 0, up, -pot, pot); l.box(-x * 0.9, x * 0.9, up, h, -z * 0.9, z * 0.9)
    case "sink_cabinet", "bath_vanity":
      let y = counterTop(s), b = basin(s), side = x - b.w / 2; l.box(-x, x, 0, y, -z, z); l.box(-0.06, 0.06, y, h, -z + 0.03, 0)
      if side > 0.1 { for q in [Float(-1), 1] { l.surface(q * x, q * (b.w / 2 + 0.015), y, -z, z) } }
    case "kitchen_island":
      l.box(-x, x, h - 0.042, h, -z, z); l.box(-x + 0.025, x - 0.025, 0, h, -z + islandOverhang(s), z); l.surface(-x, x, h, -z, z)
    case "toilet":
      let tank = min(0.2, s.d * 0.27); l.box(-x * 0.78, x * 0.78, 0, min(0.42, h * 0.58) + 0.01, -z, z); l.box(-x, x, 0, h, -z, -z + tank + 0.012); l.surface(-x * 0.9, x * 0.9, h, -z, -z + tank)
    default: whole()
    }
    return ItemShape(boxes: l.boxes, surfaces: l.surfaces)
  }
  private static func area(_ b: LocalBox) -> Double { (b.max.x - b.min.x) * (b.max.z - b.min.z) }
}
