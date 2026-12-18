import CatalogKit
import CoreGraphics
import DesignCore
import Foundation
import GeometryKit
import LayoutKit
import PlanKit
import simd
import Testing
@testable import PlanUI

@MainActor @Suite struct FixtureTests {
  /// A 4 x 3 m room (inside) from (1.06, 1.06) to (5.06, 4.06). 100 points to the meter.
  private func make() throws -> PlanEditor {
    let dir = FileManager.default.temporaryDirectory.appending(path: "nook-fixtures-\(UUID())")
    var p = Project(name: "Test"); p.units = .metric
    p.plan = PlanPieces.room([[1, 1], [5.12, 1], [5.12, 4.12], [1, 4.12]], kind: .kitchen, among: [], thickness: 0.12, height: 2.6)
    let e = PlanEditor(session: try ProjectSession.create(p, in: dir), workspace: Workspace(), library: LibraryStore(folder: dir))
    e.prepare(); e.scale = 100; e.offset = .zero; e.fitted = true; e.gridChoice = 0.1; e.tool = .fixtures
    return e
  }
  private func at(_ p: Vec2) -> CGPoint { CGPoint(x: p.x * 100, y: p.y * 100) }
  private func drag(_ e: PlanEditor, _ path: Vec2...) {
    e.pointerMoved(at(path[0])); e.pointerDown(at(path[0]))
    for (a, b) in zip(path, path.dropFirst()) { for i in 1...10 { e.pointerDragged(at(a + (b - a) * Double(i) / 10)) } }
    e.pointerUp(at(path[path.count - 1]))
  }
  private func types(_ e: PlanEditor) -> [String] { e.items.compactMap(\.asset.type).sorted() }
  private func counters(_ e: PlanEditor) -> [PlacedItem] { e.items.filter { $0.asset.type == "base_cabinet" } }
  /// Sums and gaps along x for things against the top wall.
  private func row(_ e: PlanEditor) -> [(lo: Double, hi: Double)] {
    e.items.filter { $0.asset.support == .floor && abs($0.position.y - $0.asset.size.z / 2 - 1.06) < 0.01 }.map { ($0.position.x - $0.asset.size.x / 2, $0.position.x + $0.asset.size.x / 2) }.sorted { $0.0 < $1.0 }
  }
  private func noOverlap(_ e: PlanEditor) -> Bool {
    let f = e.items.filter { $0.asset.support == .floor }.map(\.footprint)
    return f.indices.allSatisfy { i in f.indices.dropFirst(i + 1).allSatisfy { f[i].penetration(f[$0]) < 0.002 } }
  }

  @Test(arguments: [0.1, 0.3, 0.7, 1.3, 2.9, 7.0]) func widthsFillExactly(_ l: Double) {
    let w = Fixtures.widths(l)
    #expect(l < 0.3 ? w.isEmpty : abs(w.reduce(0, +) - l) < 1e-9 && w.allSatisfy { $0 >= 0.3 - 1e-6 && $0 <= 1.22 + 1e-6 })
  }
  @Test func counterAlongOneWall() throws {
    let e = try make()
    drag(e, [1.1, 1.2], [3.5, 1.3])
    let r = row(e)
    #expect(abs(r.first!.lo - 1.06) < 1e-6 && abs(r.last!.hi - 3.46) < 1e-6)
    #expect(zip(r, r.dropFirst()).allSatisfy { abs($0.hi - $1.lo) < 1e-6 } && e.items.allSatisfy { $0.builtIn == true && simd_distance(Geo.facing($0.rotation), [0, 1]) < 1e-9 })
    e.session.undo(); #expect(e.items.isEmpty)
  }
  @Test func counterGoesRoundACorner() throws {
    let e = try make()
    drag(e, [3, 1.2], [4.9, 1.2], [4.95, 1.6], [4.95, 3.4])
    let side = e.items.filter { simd_distance(Geo.facing($0.rotation), [-1, 0]) < 1e-9 }
    #expect(abs(row(e).last!.hi - 5.06) < 1e-6 && !side.isEmpty && noOverlap(e))
    // The second wall starts where the first counter ends.
    #expect(abs(side.map { $0.position.y - $0.asset.size.x / 2 }.min()! - (1.06 + counters(e)[0].asset.size.z)) < 1e-6)
  }
  @Test func stopsAtDoorsAndRunsUnderWindows() throws {
    let e = try make(), w = try #require(PlanSnap.nearestWall(e.plan, to: [3, 1], within: 0.1))
    e.edit("Door") { p in PlanEdits.setOpening(&p, Opening(wall: w.segment.id, kind: .door, offset: 2, width: 0.8)); PlanEdits.setOpening(&p, Opening(wall: w.segment.id, kind: .window, offset: 3.3, width: 1)) }
    drag(e, [1.1, 1.2], [5, 1.2])
    let door = (2.6, 3.4)
    #expect(row(e).allSatisfy { $0.hi < door.0 || $0.lo > door.1 } && row(e).contains { $0.lo < 4.3 && $0.hi > 4.3 } && abs(row(e).last!.hi - 5.06) < 1e-6)
    e.run = .upper; let before = e.items.count
    drag(e, [1.1, 1.2], [5, 1.2])
    let upper = e.items.filter { $0.asset.type == "wall_cabinet" }
    #expect(e.items.count > before && upper.allSatisfy { $0.elevation > 1.2 && !($0.position.x + $0.asset.size.x / 2 > 2.61 && $0.position.x - $0.asset.size.x / 2 < 3.39) && abs($0.position.x - 4.3) > 0.5 })
  }
  @Test func sinkAndStoveFitIntoTheCounter() throws {
    let e = try make()
    drag(e, [1.1, 1.2], [5, 1.2])
    for (t, x) in [("sink_cabinet", 2.3), ("range", 3.9), ("dishwasher", 3.0)] {
      e.startFixture(t); e.pointerMoved(at([x, 1.35])); e.pointerDown(at([x, 1.35])); e.pointerUp(at([x, 1.35]))
      let r = row(e)
      #expect(abs(r.first!.lo - 1.06) < 1e-6 && abs(r.last!.hi - 5.06) < 1e-6 && zip(r, r.dropFirst()).allSatisfy { abs($0.hi - $1.lo) < 1e-6 }, "\(t) \(r)")
      #expect(counters(e).filter { $0.asset.size.x < 0.3 - 1e-6 }.count <= 1)
    }
    #expect(noOverlap(e) && Set(types(e)).isSuperset(of: ["sink_cabinet", "range", "dishwasher"]))
    let dw = try #require(e.items.first { $0.asset.type == "dishwasher" }), c = counters(e)[0]
    #expect(dw.asset.size.y == c.asset.size.y && dw.asset.finishes["top"] == c.asset.finishes["top"])
    // Dragging counter again closes the hole a removed piece leaves.
    let hole = dw.asset.size.x
    e.deleteFixture(dw.id)
    drag(e, [1.1, 1.2], [5, 1.2])
    #expect(hole > 0.3 && abs(row(e).reduce(0) { $0 + $1.hi - $1.lo } - 4) < 1e-6)
  }
  @Test func nearTheEndLeavesNoSliver() throws {
    let e = try make()
    drag(e, [1.1, 1.2], [5, 1.2])
    e.startFixture("range"); e.pointerMoved(at([1.62, 1.35])); e.dropCarried()
    #expect(abs(row(e)[0].lo - 1.06) < 1e-6 && row(e).allSatisfy { $0.hi - $0.lo >= 0.3 - 1e-6 } && abs(row(e).reduce(0) { $0 + $1.hi - $1.lo } - 4) < 1e-6)
  }
  @Test func thingsOnTheCounterStayOnIt() throws {
    let e = try make()
    drag(e, [1.1, 1.2], [5, 1.2])
    let c = try #require(e.items.first { $0.footprint.contains([3, 1.3]) }), micro = try #require(BuiltInCatalog.asset(type: "microwave"))
    e.session.editDesign("Add") { $0.items.append(PlacedItem(asset: micro, position: c.position, elevation: c.asset.size.y, parent: c.id)) }
    e.startFixture("range"); e.pointerMoved(at(c.position)); e.dropCarried()
    let m = try #require(e.items.first { $0.asset.type == "microwave" }), on = try #require(m.parent.flatMap(e.session.project.design.item))
    #expect(on.asset.type == "base_cabinet" && on.footprint.contains(m.position))
  }
  /// A partial wall from the top, ending in open space, splits the room.
  private func withPartialWall() throws -> PlanEditor {
    let e = try make()
    e.edit("Wall") { p in PlanEdits.addWalls(&p, [[3, 1], [3, 3]]); RoomDetector.update(&p) }
    return e
  }
  @Test func counterOnAWallThatEndsInOpenSpace() throws {
    let e = try withPartialWall()
    #expect(e.plan.rooms.count == 1)
    drag(e, [3.2, 1.8], [3.2, 2.9])
    #expect(!e.items.isEmpty && e.items.allSatisfy { simd_distance(Geo.facing($0.rotation), [1, 0]) < 1e-9 && abs($0.position.x - $0.asset.size.z / 2 - 3.06) < 1e-6 && $0.position.y + $0.asset.size.x / 2 < 3.001 })
    let right = e.items.count
    drag(e, [2.8, 1.8], [2.8, 2.9])
    #expect(e.items.count > right && e.items.dropFirst(right).allSatisfy { simd_distance(Geo.facing($0.rotation), [-1, 0]) < 1e-9 } && noOverlap(e))
  }
  @Test func cornerBesideAPartialWallStaysWithThePointer() throws {
    for path in [[Vec2(4.5, 1.2), [3.2, 1.2], [3.2, 2.9]], [[3.2, 2.9], [3.2, 1.2], [4.5, 1.2]]] {
      let e = try withPartialWall()
      drag(e, path[0], path[1], path[2])
      // Only the two walls in the corner, and nothing past the end of the partial one.
      #expect(!e.items.isEmpty && e.items.allSatisfy { $0.position.x > 3 && $0.position.x < 4.6 && $0.position.y < 3 } && noOverlap(e))
      #expect(Set(e.items.map { ($0.rotation * 100).rounded() }).count == 2)
    }
  }
  @Test func runGoesBackTheWayItCame() throws {
    let e = try make()
    drag(e, [4, 1.2], [4.95, 1.3], [4.95, 3.8], [1.2, 3.9], [4.95, 3.8], [4.95, 1.3], [3, 1.2])
    #expect(e.items.allSatisfy { abs($0.position.y - $0.asset.size.z / 2 - 1.06) < 1e-6 } && abs(row(e).last!.hi - 4) < 0.11)
  }
  @Test func singleFixturesUseAPartialWallToo() throws {
    let e = try withPartialWall()
    e.startFixture("toilet"); e.pointerMoved(at([3.4, 2.2])); e.dropCarried()
    let t = try #require(e.items.first)
    #expect(simd_distance(Geo.facing(t.rotation), [1, 0]) < 1e-6 && abs(t.position.x - t.asset.size.z / 2 - 3.06) < 0.005)
  }
  @Test func toiletTurnsItsBackToTheWall() throws {
    let e = try make()
    e.dragFixture("toilet", at: at([4.8, 2.5])); e.dropFixture("toilet", at: at([4.8, 2.5]))
    let t = try #require(e.items.first)
    #expect(simd_distance(Geo.facing(t.rotation), [-1, 0]) < 1e-6 && abs(t.position.x + t.asset.size.z / 2 - 5.06) < 0.005 && e.selection == .fixture(t.id))
    e.dragFixture("shower", at: at([2, 2])); e.dropFixture("shower", at: nil); #expect(e.items.count == 1 && e.carriedFixture == nil)
  }
  @Test func goesInTheRoomUnderThePointer() throws {
    let e = try make()
    e.edit("Room") { p in p = PlanPieces.place(PlanPieces.room([[5.12, 1], [8, 1], [8, 4.12], [5.12, 4.12]], kind: .bathroom, among: p.rooms, thickness: 0.12, height: 2.6), shift: .zero, in: p) ?? p }
    for x in stride(from: 7.5, through: 4.9, by: -0.1) { e.dragFixture("refrigerator", at: at([x, 2.5])) }
    e.dropFixture("refrigerator", at: at([4.9, 2.5]))
    #expect(e.items[0].position.x < 5)
  }
  @Test func aSensibleKitchenRaisesNoAlarms() throws {
    let e = try make()
    drag(e, [1.1, 1.2], [4.95, 1.2], [4.95, 3])
    for (t, x) in [("sink_cabinet", 2), ("dishwasher", 2.8), ("range", 3.8)] as [(String, Double)] { e.startFixture(t); e.pointerMoved(at([x, 1.35])); e.dropCarried() }
    let found = IssueFinder.find(plan: e.plan, items: e.items, shape: { FurnitureBuilder.shape($0) })
    #expect(found.isEmpty)
    // A stove shut in by the corner is still worth a warning.
    e.startFixture("range"); e.pointerMoved(at([4.7, 1.35])); e.dropCarried()
    let range = try #require(e.items.last { $0.asset.type == "range" })
    #expect(IssueFinder.find(plan: e.plan, items: e.items, shape: { FurnitureBuilder.shape($0) }).contains { $0.items.first == range.id })
  }
  @Test func movingIsOneUndoStepAndEscapePutsBack() throws {
    let e = try make()
    e.dragFixture("bathtub", at: at([3, 1.5])); e.dropFixture("bathtub", at: at([3, 1.5]))
    let was = e.items
    e.tool = .select
    e.pointerDown(at(was[0].position)); e.pointerDragged(at([3, 3.5])); _ = e.key("\u{1b}", code: 53); e.pointerUp(at([3, 3.5]))
    #expect(e.items == was)
    drag(e, was[0].position, [3, 3.7])
    #expect(e.items.count == 1 && e.items[0].position.y > 3)
    e.session.undo(); #expect(e.items == was)
  }
  @Test func fixturesFollowTheirWallAndTheirRoom() throws {
    let e = try make()
    drag(e, [1.1, 1.2], [3.5, 1.2])
    let was = counters(e).map(\.position), top = try #require(PlanSnap.nearestWall(e.plan, to: [3, 1], within: 0.1)).segment
    e.edit("Move") { PlanEdits.moveWall(&$0, top.id, by: simd_dot(Vec2(0, -0.5), top.normal(.a))) }
    #expect(zip(counters(e).map(\.position), was).allSatisfy { simd_distance($0, $1 + Vec2(0, -0.5)) < 1e-9 })
    e.tool = .select; let before = counters(e).map(\.position)
    drag(e, [4.5, 3], [7.5, 3])
    let d = counters(e)[0].position - before[0]
    #expect(d.x > 2.5 && zip(counters(e).map(\.position), before).allSatisfy { simd_distance($0, $1 + d) < 1e-9 })
  }
  @Test func savedPlansTakeFixturesAlong() throws {
    let e = try make()
    drag(e, [1.1, 1.2], [3.5, 1.2]); e.savePlan("Kitchen")
    let saved = try #require(e.library.library.plans.last), n = e.items.count
    #expect(saved.fixtures?.count == n)
    e.usePlan(saved); #expect(e.items.count == n)
    let old = try JSONDecoder().decode(SavedPlan.self, from: JSONEncoder().encode(SavedPlan(name: "Old", plan: e.plan))); #expect(old.fixtures == nil)
  }
  @Test func commandDragPushesOutPartOfAWall() throws {
    let e = try make(); e.tool = .select
    e.edit("Walls") { p in PlanEdits.addWalls(&p, [[3, 1], [3, 4.12]]); PlanEdits.addWalls(&p, [[3, 2.5], [5.12, 2.5]]) }
    let top = try #require(e.plan.segments.first { abs($0.a.x - 3) < 1e-6 && abs($0.b.x - 3) < 1e-6 && max($0.a.y, $0.b.y) < 2.6 })
    let k = PointerKeys(command: true)
    e.pointerDown(at([3, 1.7]), k)
    for i in 1...10 { e.pointerDragged(at([3 - 0.06 * Double(i), 1.7]), k) }
    e.pointerUp(at([2.4, 1.7]))
    let moved = try #require(e.plan.wall(top.id).flatMap(e.plan.segment))
    #expect(abs(moved.a.x - 2.4) < 0.051 && abs(moved.b.x - moved.a.x) < 1e-6 && e.plan.rooms.count == 3)
    #expect(e.plan.segments.contains { abs($0.a.x - 3) < 1e-6 && abs($0.b.x - 3) < 1e-6 && max($0.a.y, $0.b.y) > 4 })
    e.session.undo(); #expect(abs(e.plan.segment(e.plan.wall(top.id)!)!.a.x - 3) < 1e-6)
  }
  @Test func halfWallsHoldCountersButNotUpperCabinets() throws {
    let e = try withPartialWall(), w = try #require(e.plan.segments.first { abs($0.a.x - 3) < 1e-6 && abs($0.b.x - 3) < 1e-6 })
    e.edit("Half") { PlanEdits.setHeight(&$0, [w.id], PlanEdits.halfWall) }
    #expect(e.plan.wall(w.id)?.height == 1.07)
    drag(e, [3.2, 1.8], [3.2, 2.9]); let n = e.items.count
    e.run = .upper; drag(e, [3.2, 1.8], [3.2, 2.9])
    #expect(n > 0 && e.items.count == n)
    // The room keeps its full height, so nothing tall is called too tall.
    let fridge = PlacedItem(asset: try #require(BuiltInCatalog.asset(type: "refrigerator")), position: [4.5, 1.5])
    #expect(!IssueFinder.find(plan: e.plan, items: [fridge], shape: { FurnitureBuilder.shape($0) }).contains { $0.kind == .tooTall })
  }
}
