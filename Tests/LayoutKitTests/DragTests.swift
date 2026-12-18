import DesignCore
import Foundation
@testable import LayoutKit
import simd
import Testing

private func drag(_ a: Asset, to p: Vec2, _ plan: FloorPlan, _ others: [PlacedItem] = [], from: PlacedItem? = nil, _ edit: (inout DragQuery) -> Void = { _ in }) -> DragResult {
  var q = DragQuery(item: from ?? PlacedItem(asset: a, position: p), target: p)
  edit(&q)
  return DragResolver.resolve(q, plan: plan, items: others, shape: Fix.shape)
}

@Suite struct DragTests {
  let room = Fix.rect(5, 4)

  @Test func sofaTurnsAndSitsFlushToEveryWall() {
    let s = Fix.asset("sofa_3seat")
    for (p, facing) in [(Vec2(2, 0.4), Vec2(0, 1)), ([2, 3.6], [0, -1]), ([0.4, 2], [1, 0]), ([4.6, 2], [-1, 0])] as [(Vec2, Vec2)] {
      let r = drag(s, to: p, room)
      #expect(simd_distance(Geo.facing(r.item.rotation), facing) < 1e-6)
      let gap = IssueChecker(geo: PlanGeometry(room), items: [r.item], shape: Fix.shape).geo.walls.map { $0.foot.gap(to: r.item.footprint) }.min() ?? 1
      #expect(gap < 0.002, "gap \(gap)")
      #expect(r.guides.contains { $0.kind == .wall })
      #expect(!r.issues.contains { $0.kind == .throughWall })
    }
  }
  @Test func cornerSnapsBothWalls() {
    let r = drag(Fix.asset("sofa_3seat"), to: [1.2, 0.55], room)
    #expect(abs(r.item.position.x - (0.06 + 1.065)) < 0.002 && abs(r.item.position.y - (0.06 + 0.445)) < 0.002)
    #expect(r.guides.filter { $0.kind == .corner }.count == 2)
  }
  @Test func wallsHoldUntilHalfAMetrePast() {
    var p = Fix.rect(4, 4, [])
    // A second room to the right of the first.
    let a = Corner([8, 0]), b = Corner([8, 4])
    p.corners += [a, b]
    p.walls += [Wall(start: p.corners[1].id, end: a.id), Wall(start: a.id, end: b.id), Wall(start: b.id, end: p.corners[2].id)]
    p.rooms.append(Room(name: "Two", kind: .bedroom, corners: [p.corners[1].id, a.id, b.id, p.corners[2].id]))
    let c = Fix.asset("coffee_table_rect"), start = PlacedItem(asset: c, position: [3, 2])
    #expect(drag(c, to: [4.4, 2], p, from: start).item.position.x < 3.4)
    #expect(drag(c, to: [4.8, 2], p, from: start).item.position.x > 4.6)
    #expect(drag(c, to: [4.4, 2], p, from: start).issues.allSatisfy { $0.kind != .throughWall })
  }
  @Test func alcoveFit() {
    // 2.0 m clear between two walls.
    let p = Fix.rect(2.12, 3, [])
    let fits = drag(Fix.asset("sofa_3seat", w: 2.0), to: [1.0, 0.5], p), not = drag(Fix.asset("sofa_3seat", w: 2.02), to: [1.0, 0.5], p)
    #expect(!fits.issues.contains { $0.severity == .error })
    let over = not.issues.first { $0.kind == .throughWall }
    #expect(over != nil && abs((over?.amount ?? 0) - 0.02) < 0.003)
  }
  @Test func slidesAroundInsideCorner() {
    let p = Fix.ell()
    for k in 0..<400 {
      let t = Vec2(0.2 + Double(k % 20) * 0.3, 0.2 + Double(k / 20) * 0.28)
      if t.x > 3.85 && t.y > 3.65 { continue } // More than 50 cm outside the plan.
      let r = drag(Fix.asset("armchair"), to: t, p, from: PlacedItem(asset: Fix.asset("armchair"), position: [1.5, 1.5]))
      #expect(!r.issues.contains { $0.kind == .throughWall || $0.kind == .outside }, "target \(t) gave \(r.item.position)")
    }
  }
  @Test func turnedRoom() {
    let p = Fix.rect(5, 4, turn: 17 * .pi / 180)
    let r = drag(Fix.asset("sofa_3seat"), to: Geo.rotate([2, 0.5], 17 * .pi / 180), p)
    #expect(r.guides.contains { $0.kind == .wall } && !r.issues.contains { $0.severity == .error })
    #expect(abs(cos(r.item.rotation - 17 * .pi / 180)) > 0.99999)
  }
  @Test func optionDisablesSnapsButNotWalls() {
    let s = Fix.asset("dresser")
    for k in 0..<60 {
      let t = Vec2(1.5 + Double(k) * 0.03, 0.2 + Double(k) * 0.013)
      let r = drag(s, to: t, room) { $0.snapping = false }
      #expect(r.guides.isEmpty && !r.issues.contains { $0.kind == .throughWall })
      if t.y > 0.4 { #expect(simd_distance(r.item.position, t) < 0.001) }
    }
  }
  @Test func hysteresisDoesNotFlicker() {
    let c = Fix.asset("coffee_table_rect")
    var active: [SnapGuide] = [], last = PlacedItem(asset: c, position: [2.5, 0.6]), states: [Bool] = []
    // Jitter of 2 mm across the capture boundary.
    for k in 0..<300 {
      let r = drag(c, to: [2.0, 0.06 + 0.305 + 0.12 + (k % 2 == 0 ? 0.002 : -0.002)], room, from: last) { $0.active = active }
      active = r.guides; last = r.item; states.append(r.guides.contains { $0.kind == .wall })
    }
    #expect(zip(states, states.dropFirst()).filter { $0 != $1 }.count <= 1)
  }
  @Test func furnitureSnaps() {
    let sofa = PlacedItem(asset: Fix.asset("sofa_3seat"), position: [2.5, 0.505])
    let table = Fix.asset("coffee_table_rect")
    let r = drag(table, to: [2.54, 0.95 + 0.45 + 0.305 + 0.03], room, [sofa])
    #expect(abs(r.item.position.x - 2.5) < 0.002 && r.guides.contains { $0.kind == .center })
    #expect(abs(r.item.position.y - (0.95 + 0.45 + 0.305)) < 0.002 && r.guides.contains { $0.kind == .gap })
    let side = drag(Fix.asset("side_table"), to: [2.5 + 1.065 + 0.265 + 0.04, 0.33], room, [sofa])
    #expect(side.guides.contains { $0.kind == .edge } && abs(side.item.position.x - (2.5 + 1.33)) < 0.002)
    #expect(drag(table, to: [2.54, 1.74], room, [sofa]) { $0.pointerSpeed = 2000 }.guides.isEmpty)
  }
  @Test func equalSpacing() {
    let c = Fix.asset("cube_shelf", w: 0.5, d: 0.5), big = Fix.rect(8, 6)
    let a = PlacedItem(asset: c, position: [2, 3]), b = PlacedItem(asset: c, position: [3.1, 3])
    let r = drag(c, to: [4.23, 3.4], big, [a, b])
    #expect(r.guides.contains { $0.kind == .spacing } && abs(r.item.position.x - 4.2) < 0.002)
  }
  @Test func grid() {
    let r = drag(Fix.asset("pouf"), to: [2.33, 2.18], room) { $0.grid = 0.05; $0.snapping = false }
    #expect(abs(r.item.position.x - 2.35) < 1e-6 && abs(r.item.position.y - 2.2) < 1e-6)
  }
  @Test func lampGoesOnTableAndRespectsItsEdge() {
    let n = PlacedItem(asset: Fix.asset("nightstand"), position: [2, 2], rotation: .pi / 2), lamp = Fix.asset("table_lamp")
    let r = drag(lamp, to: [2.2, 2.25], room, [n]) { $0.surfaceItem = n.id }
    #expect(r.item.parent == n.id && abs(r.item.elevation - 0.66) < 1e-9)
    #expect(r.item.footprint.corners.allSatisfy { n.footprint.distance(to: $0) < 0.001 })
    #expect(!r.issues.contains { $0.kind == .overlap })
    let off = drag(lamp, to: [3, 3], room, [n], from: r.item)
    #expect(off.item.parent == nil && off.item.elevation == 0)
  }
  @Test func artAvoidsOpeningsAndCorners() {
    let art = Fix.asset("wall_art"), p = room
    // The window is 1.6 wide, centred at 2.5 on the top wall.
    let r = drag(art, to: [2.4, 0.3], p) { $0.wall = (p.walls[0].id, .b); $0.elevation = 1 }
    #expect(abs(r.item.position.x - 2.5) >= 0.8 + 0.35, "x \(r.item.position.x)")
    #expect(abs(r.item.position.y - (0.06 + 0.002 + 0.015)) < 0.001 && simd_distance(Geo.facing(r.item.rotation), [0, 1]) < 1e-6)
    let c = drag(art, to: [4.99, 2], p) { $0.elevation = 0.93 }
    #expect(abs(c.item.elevation + 0.5 - 1.45) < 0.001)
    #expect(!c.issues.contains { $0.severity == .error })
    let end = drag(art, to: [4.9, 0.1], p) { $0.wall = (p.walls[1].id, .b); $0.elevation = 1 }
    #expect(end.item.position.y >= 0.06 + 0.02 + 0.35 - 0.001)
    let curtain = drag(Fix.asset("curtains"), to: [2.3, 0.2], p) { $0.wall = (p.walls[0].id, .b) }
    #expect(abs(curtain.item.position.x - 2.5) < 0.001)
  }
  @Test func pendantCentresOverTable() {
    let t = PlacedItem(asset: Fix.asset("dining_table_4"), position: [2.4, 2.2])
    let r = drag(Fix.asset("pendant"), to: [2.45, 2.15], room, [t])
    #expect(simd_distance(r.item.position, [2.4, 2.2]) < 0.002 && abs(r.item.elevation - 2.3) < 1e-6)
  }
  @Test func distancesReachWalls() {
    let r = drag(Fix.asset("pouf"), to: [2.0, 1.7], room) { $0.snapping = false }
    #expect(r.distances.count == 4)
    let m = r.distances.map(\.metres).sorted()
    #expect(abs(m[0] - (1.7 - 0.06 - 0.25)) < 0.002 && abs(m[3] - (5 - 0.06 - 2.25)) < 0.002)
  }
  @Test func fastWith150Items() {
    let types = ["sofa_3seat", "armchair", "dining_chair", "bookcase", "dining_table_6", "side_table", "floor_lamp", "dresser"]
    let big = Fix.rect(16, 14), items = (0..<150).map { i in PlacedItem(asset: Fix.asset(types[i % types.count]), position: [0.8 + Double(i % 15) * 1.05, 0.8 + Double(i / 15) * 1.3]) }
    let sofa = Fix.asset("sofa_3seat"), clock = ContinuousClock()
    var times: [Duration] = []
    for k in 0..<200 { times.append(clock.measure { _ = drag(sofa, to: [1 + Double(k) * 0.07, 7], big, items) }) }
    times.sort()
    print("drag, 150 items: median \(times[100]), worst \(times[199])")
    #if !DEBUG
    #expect(times[190] < .milliseconds(2))
    #endif
  }
}

@Suite struct IssueTests {
  let room = Fix.rect(5, 4)
  private func find(_ items: [PlacedItem], _ p: FloorPlan? = nil) -> [DesignCore.Issue] { IssueFinder.find(plan: p ?? room, items: items, shape: Fix.shape) }

  @Test func overlap() {
    let a = PlacedItem(asset: Fix.asset("armchair"), position: [2, 2]), b = PlacedItem(asset: Fix.asset("armchair"), position: [2.87, 2])
    let i = find([a, b]).first { $0.kind == .overlap }
    #expect(abs((i?.amount ?? 0) - 0.04) < 0.001 && i?.severity == .error)
    let c = PlacedItem(asset: Fix.asset("armchair"), position: [2.906, 2])
    #expect(!find([a, c]).contains { $0.kind == .overlap })
  }
  @Test func rugsAndTuckedChairsAreFine() {
    let t = PlacedItem(asset: Fix.asset("dining_table_6"), position: [2.2, 1.9]), rug = PlacedItem(asset: Fix.asset("rug_rect_large"), position: [2.2, 1.9])
    func chair(_ tuck: Double) -> PlacedItem { PlacedItem(asset: Fix.asset("dining_chair"), position: [2.2, 1.9 + 0.455 + 0.28 - tuck], rotation: .pi) }
    #expect(!find([t, rug, chair(0.3)]).contains { $0.kind == .overlap })
    #expect(find([t, rug, chair(0.55)]).contains { $0.kind == .overlap })
  }
  @Test func wallsDoorsAndOutside() {
    let s = Fix.asset("dresser")
    #expect(find([PlacedItem(asset: s, position: [2, 0.2])]).contains { $0.kind == .throughWall && abs($0.amount - 0.09) < 0.001 })
    #expect(find([PlacedItem(asset: s, position: [9, 2])]).contains { $0.kind == .outside })
    // The door is on the bottom wall near the left end and swings in.
    #expect(find([PlacedItem(asset: s, position: [0.9, 3.4])]).contains { $0.kind == .doorBlocked && $0.severity == .error })
    #expect(!find([PlacedItem(asset: s, position: [3.5, 3.7], rotation: .pi)]).contains { $0.severity == .error })
  }
  @Test func walkwayWidth() {
    // Two wardrobes leave a 60 cm gap between door and desk.
    let w = Fix.asset("wardrobe", w: 2.14)
    let a = PlacedItem(asset: w, position: [0.06 + 1.07, 2]), b = PlacedItem(asset: w, position: [4.94 - 1.07, 2])
    let i = find([a, b, PlacedItem(asset: Fix.asset("desk"), position: [2.5, 0.5])]).first { $0.kind == .tightWalkway }
    #expect(i != nil && abs((i?.amount ?? 0) - 0.60) < 0.01, "\(String(describing: i))")
    let open = [PlacedItem(asset: Fix.asset("sofa_3seat"), position: [2.5, 0.51])]
    #expect(!find(open).contains { $0.kind == .tightWalkway })
  }
  @Test func clearanceInFront() {
    let d = PlacedItem(asset: Fix.asset("dresser"), position: [2.5, 0.29]), t = PlacedItem(asset: Fix.asset("dining_table_4"), position: [2.5, 0.52 + 0.4 + 0.455])
    let i = find([d, t]).first { $0.kind == .tightClearance && $0.items[0] == d.id }
    #expect(abs((i?.amount ?? 0) - 0.4) < 0.001 && i?.wanted == 0.91 && i?.severity == .warning)
  }
}
