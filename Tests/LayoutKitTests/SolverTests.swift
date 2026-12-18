import DesignCore
import Foundation
@testable import LayoutKit
import simd
import Testing

/// Independent check of the hard rules, sharing no code with the solver's own cost.
enum Referee {
  static func faults(_ plan: FloorPlan, _ items: [PlacedItem]) -> [String] {
    var out: [String] = []
    let floor = items.filter { $0.asset.support == .floor }, ring = plan.polygon(plan.rooms[0])
    func name(_ i: PlacedItem) -> String { i.asset.type ?? "?" }
    for e in IssueFinder.find(plan: plan, items: items, shape: Fix.shape) where e.severity == .error {
      out.append("\(e.kind) \(String(format: "%.3f", e.amount)) " + e.items.compactMap { id in items.first { $0.id == id }.map(name) }.joined(separator: "+"))
    }
    // Every corner at least half a wall inside the centreline.
    for i in floor { for c in i.footprint.corners where !Geo.contains(ring, c) || ring.indices.contains(where: { simd_distance(Geo.closest(on: ring[$0], ring[($0 + 1) % ring.count], to: c).point, c) < 0.06 - 0.006 }) { out.append("wall \(name(i))"); break } }
    // Plain breadth-first walk, 5 cm cells, a body 50 cm wide.
    let lo = ring.reduce(ring[0], simd_min), hi = ring.reduce(ring[0], simd_max), W = Int((hi.x - lo.x) / 0.05), H = Int((hi.y - lo.y) / 0.05)
    let solid = floor.filter { !["dining_chair", "office_chair", "bar_stool", "bench_dining"].contains(name($0)) }.flatMap { i in Fix.shape(i.asset).boxes.count == 2 && name(i).hasSuffix("_l") ? IssueChecker.solids(i, Fix.shape(i.asset)).map(\.foot) : [i.footprint] }
    func at(_ k: Int) -> Vec2 { lo + Vec2(Double(k % W) + 0.5, Double(k / W) + 0.5) * 0.05 }
    let free = (0..<(W * H)).map { k -> Bool in let p = at(k); return Geo.contains(ring, p) && !ring.indices.contains { simd_distance(Geo.closest(on: ring[$0], ring[($0 + 1) % ring.count], to: p).point, p) < 0.06 + 0.25 } && !solid.contains { $0.distance(to: p) < 0.25 } }
    let doors = plan.openings.filter { $0.kind != .window }.compactMap { o -> Vec2? in plan.wall(o.wall).flatMap(plan.segment).map { s in let m = s.point(at: o.offset); return [WallSide.a, .b].map { m + s.normal($0) * 0.45 }.first { Geo.contains(ring, $0) } ?? m } }
    guard let d = doors.first, let start = free.indices.filter({ free[$0] && simd_distance(at($0), d) < 0.3 }).first else { return out + (doors.isEmpty ? [] : ["door blocked"]) }
    var seen = [Bool](repeating: false, count: W * H), queue = [start]; seen[start] = true
    while let k = queue.popLast() { for (n, ok) in [(k - 1, k % W > 0), (k + 1, k % W < W - 1), (k - W, k >= W), (k + W, k < W * (H - 1))] where ok && free[n] && !seen[n] { seen[n] = true; queue.append(n) } }
    let small: Set = ["floor_lamp", "arc_lamp", "plant_medium", "plant_tree", "side_table", "nightstand", "coat_rack", "pouf"] // Reached at arm's length.
    let reached = seen.indices.filter { seen[$0] }.map(at)
    for d in doors.dropFirst() where !reached.contains(where: { simd_distance($0, d) < 0.35 }) { out.append("door unreachable") }
    for i in floor where !["dining_chair", "office_chair", "bar_stool", "bench_dining"].contains(name(i)) && !reached.contains(where: { i.footprint.distance(to: $0) < (small.contains(name(i)) ? 0.75 : 0.5) }) { out.append("unreachable \(name(i))") }
    return out
  }
}

@Suite(.serialized) struct SolverTests {
  static let rooms: [(String, FloorPlan)] = [
    ("living", Fix.rect(5.2, 4.4, [.init(wall: 2, at: 0.85), .init(wall: 1, at: 0.8), .init(wall: 0, at: 0.5, kind: .window, width: 1.8)])),
    ("narrow", Fix.rect(6.5, 2.9, [.init(wall: 3, at: 0.5), .init(wall: 1, at: 0.5, kind: .window, width: 1.4)])),
    ("small", Fix.rect(3.1, 2.9, [.init(wall: 2, at: 0.8), .init(wall: 0, at: 0.5, kind: .window)])),
    ("ell", Fix.ell()),
    ("turned", Fix.rect(5, 4, turn: 0.3)),
    ("bedroom", Fix.rect(4.2, 3.7, kind: .bedroom, [.init(wall: 2, at: 0.85), .init(wall: 0, at: 0.5, kind: .window, width: 1.5)])),
    ("small-bedroom", Fix.rect(3.0, 2.8, kind: .bedroom, [.init(wall: 2, at: 0.8), .init(wall: 0, at: 0.5, kind: .window)])),
    ("dining", Fix.rect(4.2, 3.6, kind: .dining, [.init(wall: 3, at: 0.5, kind: .passage, width: 1.2), .init(wall: 1, at: 0.5, kind: .window, width: 1.6)])),
    ("office", Fix.rect(3.4, 3.0, kind: .office, [.init(wall: 2, at: 0.8), .init(wall: 0, at: 0.5, kind: .window, width: 1.4)])),
    ("kitchen", Fix.rect(3.6, 3.2, kind: .kitchen, [.init(wall: 2, at: 0.75, kind: .passage, width: 1.0), .init(wall: 0, at: 0.5, kind: .window, width: 1.2)])),
    ("bathroom", Fix.rect(2.6, 2.2, kind: .bathroom, [.init(wall: 2, at: 0.75, width: 0.76), .init(wall: 1, at: 0.5, kind: .window, width: 0.6)])),
    ("ell-dining", Fix.ell(kind: .dining)), ("ell-bedroom", Fix.ell(kind: .bedroom)),
    ("big-living", Fix.rect(7.4, 5.2, [.init(wall: 3, at: 0.7), .init(wall: 2, at: 0.3), .init(wall: 0, at: 0.3, kind: .window, width: 2), .init(wall: 0, at: 0.75, kind: .window, width: 2)])),
    ("hall", Fix.rect(4.4, 1.7, kind: .hallway, [.init(wall: 3, at: 0.5), .init(wall: 0, at: 0.8), .init(wall: 1, at: 0.5, kind: .passage)])),
    ("slanted", Fix.plan([[0, 0], [5, 0], [5, 2.5], [3.2, 4.4], [0, 4.4]], [.init(wall: 4, at: 0.5), .init(wall: 0, at: 0.5, kind: .window)])),
    ("slanted-bedroom", Fix.plan([[0, 0], [5, 0], [5, 2.5], [3.2, 4.4], [0, 4.4]], kind: .bedroom, [.init(wall: 4, at: 0.5), .init(wall: 0, at: 0.5, kind: .window)])),
    ("closet", Fix.rect(2.2, 1.8, kind: .closet, [.init(wall: 2, at: 0.5, width: 0.8, inward: false)])),
    ("other", Fix.rect(3.8, 3.4, kind: .other)), ("other-small", Fix.rect(2.6, 2.4, kind: .other, [.init(wall: 2, at: 0.7)])),
  ]
  static func request(_ p: FloorPlan, seed: UInt64 = 1, style: DesignStyle? = nil, fixed: [PlacedItem] = []) -> LayoutRequest {
    LayoutRequest(plan: p, room: p.rooms[0].id, assets: RoomProgram.types(plan: p, room: p.rooms[0].id, style: style).map { Fix.asset($0) }, fixed: fixed, seed: seed)
  }
  static func least(_ kind: RoomKind) -> Int { kind == .bathroom || kind == .office || kind == .hallway || kind == .other ? 2 : kind == .closet ? 1 : 4 }

  @Test(arguments: rooms.map(\.0)) func manySeeds(_ name: String) async throws {
    let plan = try #require(Self.rooms.first { $0.0 == name }?.1)
    let seeds = Int(ProcessInfo.processInfo.environment["NOOK_SEEDS"] ?? "") ?? 4
    var times: [Duration] = [], bad = 0, few = 100, short = 0, dropped: [String: Int] = [:], cells: [(title: String, plan: FloorPlan, items: [PlacedItem])] = []
    let clock = ContinuousClock()
    for s in 0..<seeds {
      let r = Self.request(plan, seed: UInt64(100 + s * 17))
      var v: [LayoutVariant] = []
      let t = await clock.measure { v = await LayoutSolver.solve(r, shape: Fix.shape) }
      times.append(t)
      if v.count < 3 { short += 1 }
      for x in v {
        let f = Referee.faults(plan, x.items)
        if !f.isEmpty { bad += 1; if bad < 4 { print("  \(name) seed \(s):", f) } }
        few = min(few, x.items.filter { $0.asset.support == .floor }.count)
      }
      for u in v.first?.unplaced ?? [] { dropped["\(u.asset.type ?? "") (\(u.reason))", default: 0] += 1 }
      if s < 2 { cells += v.map { ("\(name) seed \(s) cost \(String(format: "%.2f", $0.cost)), \($0.unplaced.count) left out", plan, $0.items) } }
      #expect(!v.isEmpty)
    }
    times.sort()
    print("\(name): \(seeds) seeds, faults \(bad), fewer than 3 variants \(short), fewest floor items \(few), median \(times[times.count / 2]), worst \(times[times.count - 1]), left out \(dropped.sorted { $0.key < $1.key }.map { "\($0.value)x \($0.key)" })")
    Picture.sheet(name, cells)
    #expect(bad == 0); #expect(few >= Self.least(plan.rooms[0].kind)); #expect(short == 0)
  }

  private func plan(_ n: String) -> FloorPlan { Self.rooms.first { $0.0 == n }!.1 }
  private func spots(_ v: [LayoutVariant]) -> [[Vec3]] { v.map { $0.items.map { [$0.position.x, $0.position.y, $0.rotation] } } }

  @Test func sameSeedSameResult() async {
    let a = await LayoutSolver.solve(Self.request(plan("ell"), seed: 9), shape: Fix.shape), b = await LayoutSolver.solve(Self.request(plan("ell"), seed: 9), shape: Fix.shape)
    let c = await LayoutSolver.solve(Self.request(plan("ell"), seed: 10), shape: Fix.shape)
    #expect(spots(a) == spots(b) && a.map(\.cost) == b.map(\.cost))
    #expect(spots(a) != spots(c))
  }
  @Test func variantsDiffer() async {
    let v = await LayoutSolver.solve(Self.request(plan("living")), shape: Fix.shape)
    for i in v.indices { for j in 0..<i {
      let moved = zip(v[i].items, v[j].items).filter { $0.asset.support == .floor && simd_distance($0.position, $1.position) > 0.3 }.count
      #expect(moved >= 3, "variants \(i) and \(j)")
    } }
  }
  @Test func lockedItemsStay() async {
    let p = plan("living"), sofa = PlacedItem(asset: Fix.asset("sofa_3seat"), position: [5.14 - 0.445, 2], rotation: 3 * .pi / 2, locked: true), odd = PlacedItem(asset: Fix.asset("bookcase"), position: [0.6, 1.2], rotation: 0.7, locked: true)
    let types = ["coffee_table_rect", "tv_stand", "tv_55", "armchair", "side_table", "plant_tree", "rug_rect_small"]
    let v = await LayoutSolver.solve(LayoutRequest(plan: p, room: p.rooms[0].id, assets: types.map { Fix.asset($0) }, fixed: [sofa, odd]), shape: Fix.shape)
    #expect(v.count >= 3)
    for x in v {
      #expect(!x.items.contains { $0.id == sofa.id || $0.id == odd.id } && x.items.count == types.count)
      #expect(Referee.faults(p, x.items + [sofa, odd]).isEmpty, "\(Referee.faults(p, x.items + [sofa, odd]))")
      if let c = x.items.first(where: { $0.asset.type == "coffee_table_rect" }) { #expect(abs(c.footprint.gap(to: sofa.footprint) - 0.42) < 0.15) }
      if let t = x.items.first(where: { $0.asset.type == "tv_stand" }) { #expect(simd_dot(simd_normalize(t.position - sofa.position), [-1, 0]) > 0.7) }
    }
    Picture.sheet("locked", v.map { ("locked sofa and shelf", p, $0.items + [sofa, odd]) })
  }
  @Test func tooMuchIsLeftOutWithReasons() async {
    let p = plan("small"), types = ["sofa_3seat", "coffee_table_rect", "tv_stand", "armchair", "armchair", "dining_table_6", "dining_chair", "dining_chair", "bookcase", "bed_king", "sideboard", "bed_queen"]
    let v = await LayoutSolver.solve(LayoutRequest(plan: p, room: p.rooms[0].id, assets: types.map { Fix.asset($0) } + [Fix.asset("wardrobe", w: 4)]), shape: Fix.shape)
    #expect(!v.isEmpty)
    for x in v {
      #expect(x.items.count + x.unplaced.count == types.count + 1 && Referee.faults(p, x.items).isEmpty && x.items.count >= 3)
      #expect(x.unplaced.allSatisfy { $0.reason.count > 10 })
      #expect(x.items.contains { $0.asset.type == "sofa_3seat" }, "the most important item stays")
    }
    print("VAR crowded:", v.first?.unplaced.map { "\($0.asset.name): \($0.reason)" } ?? [])
    Picture.sheet("crowded", v.map { ("crowded", p, $0.items) })
  }
  @Test func cancelsQuickly() async {
    let r = Self.request(plan("big-living")), t = Task { await LayoutSolver.solve(r, shape: Fix.shape) }
    try? await Task.sleep(for: .milliseconds(30))
    let c = ContinuousClock(), start = c.now
    t.cancel()
    #expect(await t.value.isEmpty); #expect(c.now - start < .milliseconds(500))
  }
  @Test func emptyAndMissingRooms() async {
    let p = plan("living")
    #expect(await LayoutSolver.solve(LayoutRequest(plan: p, room: UUID(), assets: [Fix.asset("sofa_3seat")]), shape: Fix.shape).isEmpty)
    #expect(await LayoutSolver.solve(LayoutRequest(plan: p, room: p.rooms[0].id, assets: []), shape: Fix.shape).count == 1)
    let slanted = Fix.plan([[0, 0], [5, 0], [5, 2.5], [3.2, 4.4], [0, 4.4]], [.init(wall: 4, at: 0.5), .init(wall: 0, at: 0.5, kind: .window)])
    let v = await LayoutSolver.solve(Self.request(slanted), shape: Fix.shape)
    #expect(v.count >= 3 && v.allSatisfy { Referee.faults(slanted, $0.items).isEmpty })
    Picture.sheet("slanted", v.map { ("slanted", slanted, $0.items) })
  }
  @Test func finishingTouches() async {
    let p = plan("living"), v = await LayoutSolver.solve(Self.request(p, style: .modern), shape: Fix.shape)
    for x in v {
      func first(_ t: String) -> PlacedItem? { x.items.first { $0.asset.type == t } }
      if let tv = first("tv_55"), let s = first("tv_stand") { #expect(simd_distance(tv.position, s.position) < 0.35 && tv.elevation >= 0.6) } else { Testing.Issue.record("no TV") }
      if let c = first("curtains") { #expect(abs(c.position.x - 2.6) < 0.35 && c.elevation + c.asset.size.y > 2.1) } else { Testing.Issue.record("no curtains") }
      if let l = first("table_lamp") { #expect(l.parent != nil && x.items.contains { $0.id == l.parent }) }
      if let r = x.items.first(where: { $0.asset.support == .rug }), let s = first("sofa_3seat") { #expect(r.footprint.penetration(s.footprint) > 0.1) }
    }
  }
  private func covered(_ types: [String]) -> Double {
    var sum = 0.0
    for a in types.map({ Fix.asset($0) }) where a.support == .floor { sum += a.size.x * a.size.z }
    return sum
  }
  @Test func programsAreSensible() {
    for kind in RoomKind.allCases {
      for area in stride(from: 2.0, through: 40, by: 1.5) {
        for style in [nil] + DesignStyle.allCases.map(Optional.some) {
          let t = RoomProgram.types(kind: kind, area: area, style: style)
          #expect(!t.isEmpty && t.allSatisfy { Fix.reference[$0] != nil })
          let share = covered(t) / area
          if area >= 10 && [.living, .bedroom, .dining].contains(kind) { #expect(share > 0.1 && share < 0.5, "\(kind) \(area) \(String(describing: style)) \(share)") }
        }
      }
    }
    func share(_ k: RoomKind, _ area: Double) -> Double { covered(RoomProgram.types(kind: k, area: area, style: nil)) / area }
    print("VAR floor covered:", [(RoomKind.living, 12.0), (.living, 18), (.living, 25), (.bedroom, 9), (.bedroom, 13), (.bedroom, 18), (.dining, 12), (.office, 9), (.kitchen, 9), (.bathroom, 5)].map { "\($0.0) \(Int($0.1)) m2 \(Int(share($0.0, $0.1) * 100))%" })
  }
  @Test func preferencesMatter() async {
    let p = Fix.rect(6, 5)
    func mean(_ open: Double) async -> Double {
      var r = Self.request(p); r.preferences.openness = open
      let v = await LayoutSolver.solve(r, shape: Fix.shape), mid = Footprint(center: [3, 2.5], half: [1, 0.8], rotation: 0)
      return v.map { x in Double(x.items.filter { $0.asset.support == .floor && $0.footprint.penetration(mid) > 0.1 }.count) }.reduce(0, +) / Double(v.count)
    }
    let a = await mean(1), b = await mean(0)
    #expect(a <= b, "open \(a), cosy \(b)")
  }
}
