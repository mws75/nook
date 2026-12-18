import CatalogKit
import CoreGraphics
import DesignCore
import Foundation
import GeometryKit
import InspirationKit
import LayoutKit
import simd

/// What stays when a room is generated.
enum Keep: String, CaseIterable, Sendable { case locked, everything, nothing
  var title: String { switch self { case .locked: "Keep locked pieces"; case .everything: "Keep all, add to it"; case .nothing: "Start empty" } }
  var detail: String {
    switch self {
    case .locked: "Pieces you locked, and fixtures from your floor plan, stay exactly where they are. The rest is replaced."
    case .everything: "Nothing already in the room moves. New pieces fit around it."
    case .nothing: "Everything in the room is replaced, locked or not. Only fixtures from your floor plan stay."
    }
  }
}

/// One idea: new items for some rooms, with a palette and style.
struct Idea: Identifiable, Sendable {
  struct RoomPlan: Sendable { var room: UUID, kept: Set<UUID>, items: [PlacedItem], palette: Palette? }
  struct LeftOut: Identifiable, Sendable { let id = UUID(); var name: String, room: String?, reason: String, count = 1 }
  let id = UUID()
  var title: String, detail: String
  var rooms: [RoomPlan]
  var leftOut: [LeftOut]
  var palette: Palette?
  var style: DesignStyle?

  var count: Int { rooms.reduce(0) { $0 + $1.items.count } }

  /// Puts the idea into a design. Rooms it does not cover are untouched.
  func apply(to design: inout Design, plan: FloorPlan) {
    for r in rooms {
      guard let room = plan.room(r.room) else { continue }
      let ring = plan.polygon(room)
      let inside = Set(design.items.filter { Geo.contains(ring, $0.position) }.map(\.id))
      design.items.removeAll { inside.contains($0.id) && !r.kept.contains($0.id) }
      // Something kept may have stood on something removed.
      let left = Set(design.items.map(\.id))
      for i in design.items.indices { if let p = design.items[i].parent, !left.contains(p) { design.items[i].parent = nil } }
      // New ids each time: the same idea may be used twice, with its first pieces moved elsewhere.
      let fresh = Dictionary(r.items.map { ($0.id, UUID()) }, uniquingKeysWith: { a, _ in a })
      design.items += r.items.map { var i = $0; i.id = fresh[i.id] ?? UUID(); i.parent = i.parent.map { fresh[$0] ?? $0 }; return i }
      if let p = r.palette {
        let wasLocked = Dictionary(design.items.map { ($0.id, $0.locked) }, uniquingKeysWith: { a, _ in a })
        for i in design.items.indices where r.kept.contains(design.items[i].id) { design.items[i].locked = true }
        PaletteApplier.apply(p, to: &design, plan: plan, room: r.room)
        for i in design.items.indices { design.items[i].locked = wasLocked[design.items[i].id] ?? false }
      }
    }
    if rooms.count > 1 { design.palette = palette }
    if let style, rooms.count > 1 || design.style == nil { design.style = style }
  }
}

/// Turns choices into ideas. No UI state, so it can be tested without a window.
enum Composer {
  static let shape: ShapeProvider = { FurnitureBuilder.shape($0) }

  /// What the app would pick for a room.
  static func suggestion(plan: FloorPlan, room: UUID, style: DesignStyle?, saved: [Asset]) -> [Asset] {
    let s = style ?? .scandinavian
    return RoomProgram.types(plan: plan, room: room, style: style).compactMap { s.dress($0, from: saved) }
  }
  static func kept(_ design: Design, plan: FloorPlan, room: UUID, keep: Keep) -> [PlacedItem] {
    guard let r = plan.room(room) else { return [] }
    let ring = plan.polygon(r), here = design.items.filter { Geo.contains(ring, $0.position) }
    if keep == .everything { return here }
    // A locked lamp keeps the table it stands on.
    let firm = here.filter { $0.builtIn == true || keep == .locked && $0.locked }
    var stay = Set(firm.map(\.id))
    for var i in firm { while let p = i.parent, let up = design.item(p), stay.insert(p).inserted { i = up } }
    return here.filter { stay.contains($0.id) }
  }
  /// Leaves out suggested pieces the room already has.
  /// Fixtures drawn on the floor plan are the whole kitchen or bathroom, so no more are added there.
  static func missing(_ wanted: [Asset], given kept: [PlacedItem]) -> [Asset] {
    var have = kept.map { $0.asset }
    let planned = kept.contains { $0.builtIn == true }
    return wanted.filter { a in
      if planned && a.isFixture { return false }
      let same = { (b: Asset) in a.type == b.type || (kind(a) != nil && kind(a) == kind(b)) }
      if let i = have.firstIndex(where: same) { have.remove(at: i); return false }
      return true
    }
  }
  /// Types that do the same job, so a room does not end up with two sofas.
  private static func kind(_ a: Asset) -> String? {
    guard let t = a.type else { return nil }
    for k in ["sofa", "bed_", "coffee_table", "dining_table", "desk", "rug_", "tv_5", "tv_6"] where t.hasPrefix(k) { return k.hasPrefix("tv_") ? "tv" : k }
    return ["loveseat", "sectional_l"].contains(t) ? "sofa" : nil
  }

  static func room(_ plan: FloorPlan, _ room: Room, design: Design, assets: [Asset], keep: Keep, palette: Palette?, style: DesignStyle?, preferences: LayoutPreferences, seed: UInt64, variants: Int = 4) async -> [Idea] {
    let kept = kept(design, plan: plan, room: room.id, keep: keep)
    let v = await LayoutSolver.solve(LayoutRequest(plan: plan, room: room.id, assets: assets, fixed: kept, preferences: preferences, seed: seed, variants: variants), shape: shape)
    return v.enumerated().map { k, x in
      Idea(title: "Idea \(k + 1)", detail: describe(x.items + kept), rooms: [.init(room: room.id, kept: Set(kept.map(\.id)), items: x.items, palette: palette)],
           leftOut: leftOut(x, room: nil), palette: palette, style: style)
    }
  }
  /// One line for each kind of piece and reason, however many were left out.
  private static func leftOut(_ v: LayoutVariant, room: String?) -> [Idea.LeftOut] {
    var out: [Idea.LeftOut] = [], seen: [String: Int] = [:]
    for u in v.unplaced {
      if let k = seen[u.asset.name + u.reason] { out[k].count += 1 } else { seen[u.asset.name + u.reason] = out.count; out.append(.init(name: u.asset.name, room: room, reason: u.reason)) }
    }
    return out
  }
  /// A few words on what sets a layout apart.
  private static func describe(_ items: [PlacedItem]) -> String {
    func first(_ p: (Asset) -> Bool) -> PlacedItem? { items.first { $0.asset.support == .floor && p($0.asset) } }
    guard let main = first({ $0.type?.hasPrefix("sofa") == true || $0.type == "loveseat" || $0.type == "sectional_l" }) ?? first({ $0.category == .beds }) ?? first({ $0.type?.hasPrefix("dining_table") == true }) ?? first({ $0.type?.hasPrefix("desk") == true }) else { return "\(items.count) pieces" }
    let f = Geo.facing(main.rotation), side = abs(f.x) > abs(f.y) ? (f.x > 0 ? "right" : "left") : (f.y > 0 ? "down the plan" : "up the plan")
    let name = main.asset.category == .beds ? "Bed" : main.asset.category == .seating ? "Sofa" : main.asset.type?.hasPrefix("desk") == true ? "Desk" : nil
    return name.map { "\($0) faces \(side)" } ?? "\(items.count) pieces"
  }

  // MARK: Whole home

  struct Direction: Sendable { var title: String, detail: String, style: DesignStyle, palette: Palette, preferences: LayoutPreferences }

  /// Three clearly different takes on the same inspiration.
  static func directions(palette: Palette?, style: DesignStyle?) -> [Direction] {
    let main = style ?? .scandinavian, base = palette.map(complete) ?? main.palette
    var calm = LayoutPreferences(), cosy = LayoutPreferences()
    calm.openness = 0.85; calm.symmetry = 0.75; calm.faceWindow = 0.6
    cosy.openness = 0.2; cosy.symmetry = 0.35
    let quiet: DesignStyle = [.minimalist, .japandi].contains(main) ? .scandinavian : [.scandinavian, .coastal, .farmhouse].contains(main) ? .japandi : .minimalist
    let rich: DesignStyle = [.bohemian, .eclectic].contains(main) ? .maximalist : [.modern, .industrial, .minimalist].contains(main) ? .midCentury : main == .midCentury ? .eclectic : .bohemian
    return [
      Direction(title: "True to your taste", detail: palette == nil ? "\(main.title), in its classic colors" : "\(main.title), in your own colors", style: main, palette: named(base, "True to your taste"), preferences: .init()),
      Direction(title: "Light and calm", detail: "\(quiet.title), softer colors, more open floor", style: quiet, palette: named(soften(base), "Light and calm"), preferences: calm),
      Direction(title: "Rich and cozy", detail: "\(rich.title), deeper colors, fuller rooms", style: rich, palette: named(deepen(base), "Rich and cozy"), preferences: cosy),
    ]
  }
  private static func named(_ p: Palette, _ n: String) -> Palette { var q = p; q.id = UUID(); q.name = n; return q }
  /// Every role filled, using a neutral default where the palette has none.
  private static func complete(_ p: Palette) -> Palette {
    var q = p
    for s in DesignStyle.scandinavian.palette.swatches where s.role != nil && s.role != .accent && s.role != .secondAccent && p[s.role ?? .walls] == nil { q.swatches.append(s) }
    return q
  }
  private static func adjust(_ p: Palette, _ f: (ColorRole, SIMD3<Double>) -> SIMD3<Double>) -> Palette {
    var q = p
    for i in q.swatches.indices { if let r = q.swatches[i].role { q.swatches[i].color = RGB(oklab: f(r, q.swatches[i].color.oklab)) } }
    return q
  }
  private static func soften(_ p: Palette) -> Palette {
    adjust(p) { role, c in
      switch role {
      case .walls: [max(0.95, c.x), c.y * 0.5, c.z * 0.5]
      case .floor: [min(0.84, max(0.74, c.x + 0.1)), c.y * 0.8, c.z * 0.8]
      case .largeFurniture: [min(0.86, c.x + (0.84 - c.x) * 0.6), c.y * 0.55, c.z * 0.55]
      case .accent, .secondAccent: [min(0.8, c.x + 0.08), c.y * 0.65, c.z * 0.65]
      }
    }
  }
  private static func deepen(_ p: Palette) -> Palette {
    let a = (p[.accent] ?? p[.secondAccent] ?? p[.largeFurniture] ?? RGB("#8C6A52")).oklab
    return adjust(p) { role, c in
      switch role {
      case .walls: [min(0.86, c.x), c.y * 0.7 + a.y * 0.22, c.z * 0.7 + a.z * 0.22]
      case .floor: [min(0.52, c.x), c.y, c.z]
      case .largeFurniture: [min(0.46, max(0.32, c.x - 0.15)), c.y * 1.25, c.z * 1.25]
      case .accent, .secondAccent: [c.x, c.y * 1.1, c.z * 1.1]
      }
    }
  }

  /// Designs every room. `progress` is called with the number of finished rooms.
  static func home(_ plan: FloorPlan, direction d: Direction, design: Design, keep: Keep, saved: [Asset], seed: UInt64, progress: @Sendable (Int) async -> Void) async -> Idea? {
    var rooms: [Idea.RoomPlan] = [], left: [Idea.LeftOut] = []
    for (k, r) in plan.rooms.enumerated() {
      if Task.isCancelled { return nil }
      let kept = kept(design, plan: plan, room: r.id, keep: keep), assets = missing(suggestion(plan: plan, room: r.id, style: d.style, saved: saved), given: kept)
      let v = await LayoutSolver.solve(LayoutRequest(plan: plan, room: r.id, assets: assets, fixed: kept, preferences: d.preferences, seed: seed &+ UInt64(k) &* 101, variants: 1), shape: shape)
      if Task.isCancelled { return nil }
      if let x = v.first {
        rooms.append(.init(room: r.id, kept: Set(kept.map(\.id)), items: x.items, palette: d.palette))
        left += leftOut(x, room: r.name)
      }
      await progress(k + 1)
    }
    return rooms.isEmpty ? nil : Idea(title: d.title, detail: d.detail, rooms: rooms, leftOut: left, palette: d.palette, style: d.style)
  }

  /// Palette and style from the moodboard pictures, unless the user has already chosen them.
  static func inspiration(_ board: Moodboard, vault: FileVault) async -> (palette: Palette?, style: DesignStyle?) {
    if let p = board.palette, let s = board.style { return (p, s) }
    let images = board.images.compactMap { vault.data($0.file).flatMap { ImageLoader.load($0, maxPixels: 900) } }
    guard !images.isEmpty else { return (board.palette, board.style) }
    let p = board.palette ?? PaletteExtractor.extract(images, name: "From your moodboard")
    let guess = board.style == nil ? await StyleTagger.guess(images, palette: p)?.style : nil
    return (p.swatches.isEmpty ? nil : p, board.style ?? guess)
  }
}
