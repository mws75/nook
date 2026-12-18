import DesignCore
import Foundation
import simd
import Testing
@testable import PlanKit

func plan(_ chains: [Vec2]...) -> FloorPlan {
  var p = FloorPlan()
  for c in chains { PlanEdits.addWalls(&p, c) }
  return p
}
func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [Vec2] { [[x, y], [x + w, y], [x + w, y + h], [x, y + h], [x, y]] }
func area(_ p: FloorPlan, _ r: Room) -> Double { Geo.signedArea(p.polygon(r)) }
func corner(_ p: FloorPlan, _ at: Vec2) -> UUID? { p.corners.first { simd_distance($0.position, at) < 0.02 }?.id }
func wall(_ p: FloorPlan, _ at: Vec2) -> UUID? { PlanSnap.nearestWall(p, to: at, within: 0.02)?.segment.id }

/// Everything a valid plan promises.
func problems(_ p: FloorPlan) -> [String] {
  var out: [String] = []
  let ids = Set(p.corners.map(\.id)), used = Set(p.walls.flatMap { [$0.start, $0.end] })
  if ids != used { out.append("unused or missing corners") }
  if ids.count != p.corners.count || Set(p.walls.map(\.id)).count != p.walls.count { out.append("repeated ids") }
  if Set(p.walls.map { Set([$0.start, $0.end]) }).count != p.walls.count { out.append("duplicate walls") }
  let s = p.segments
  if s.count != p.walls.count { out.append("zero-length wall") }
  for w in p.walls { for c in p.corners where c.id != w.start && c.id != w.end {
    if let g = p.segment(w) { let n = Geo.closest(on: g.a, g.b, to: c.position); if simd_distance(n.point, c.position) < 0.004 && n.t > 0 && n.t < 1 { out.append("corner on wall") } } } }
  for (i, a) in p.walls.enumerated() { for b in p.walls.dropFirst(i + 1) where Set([a.start, a.end]).isDisjoint(with: [b.start, b.end]) {
    if let x = p.segment(a), let y = p.segment(b), WallGraph.crossing(x.a, x.b, y.a, y.b) != nil { out.append("crossing walls") } } }
  for g in s {
    let o = p.openings(on: g.id).sorted { $0.offset < $1.offset }
    for k in o where k.offset - k.width / 2 < -1e-6 || k.offset + k.width / 2 > g.length + 1e-6 || k.sill + k.height > g.height + 1e-6 { out.append("opening outside wall") }
    for (a, b) in zip(o, o.dropFirst()) where a.offset + a.width / 2 > b.offset - b.width / 2 + 1e-6 { out.append("openings overlap") }
  }
  for o in p.openings where p.wall(o.wall) == nil { out.append("orphan opening") }
  for r in p.rooms where p.polygon(r).count != r.corners.count || area(p, r) <= 0 { out.append("bad room") }
  return out
}

@Suite struct Rooms {
  @Test func rectangle() {
    let p = plan(rect(0, 0, 4, 3))
    #expect(p.rooms.count == 1 && p.corners.count == 4 && p.walls.count == 4)
    #expect(abs(area(p, p.rooms[0]) - 12) < 1e-9)
    #expect(p.rooms[0].name == "Living room")
  }
  @Test func sharedWall() {
    let p = plan(rect(0, 0, 4, 3), [[4, 0], [7, 0], [7, 3], [4, 3]])
    #expect(p.rooms.count == 2 && p.walls.count == 7)
    #expect(Set(p.rooms.map(\.name)).count == 2)
  }
  @Test func overlappingWallsAreShared() {
    let p = plan(rect(0, 0, 4, 3), rect(4, 1, 2, 4))
    #expect(p.rooms.count == 2)
    #expect(problems(p) == [])
  }
  @Test func lShape() {
    let p = plan([[0, 0], [3, 0], [3, 2], [5, 2], [5, 5], [0, 5], [0, 0]])
    #expect(p.rooms.count == 1 && abs(area(p, p.rooms[0]) - 21) < 1e-9)
    #expect(PlanMetrics.dimensions(p, p.rooms[0]).count == 6)
  }
  @Test func tJunctionSplitsWall() {
    let p = plan(rect(0, 0, 6, 3), [[2, 0], [2, 3]])
    #expect(p.rooms.count == 2 && p.walls.count == 7 && p.corners.count == 6)
    #expect(abs(p.rooms.map { area(p, $0) }.reduce(0, +) - 18) < 1e-9)
  }
  @Test func crossingWalls() {
    let p = plan(rect(0, 0, 4, 4), [[2, -1], [2, 5]], [[-1, 2], [5, 2]])
    #expect(p.rooms.count == 4)
    #expect(problems(p) == [])
  }
  @Test func danglingWall() {
    let p = plan(rect(0, 0, 4, 4), [[0, 2], [2, 2]], [[4, 0], [6, 0]])
    #expect(p.rooms.count == 1 && abs(area(p, p.rooms[0]) - 16) < 1e-9)
    #expect(p.walls.count == 7)
  }
  @Test func islandLoop() {
    var p = plan(rect(0, 0, 6, 6), rect(2, 2, 1, 1))
    #expect(p.rooms.count == 2)
    #expect(p.room(at: [2.5, 2.5])?.corners.count == 4)
    #expect(area(p, p.room(at: [2.5, 2.5])!) == 1 && area(p, p.room(at: [5, 5])!) == 36)
    #expect(abs(PlanMetrics.area(p, p.room(at: [5, 5])!) - (5.88 * 5.88 - 1)) < 1e-6)
    PlanEdits.addWalls(&p, [[0, 0], [2, 2]])   // a link to the island changes nothing
    #expect(p.rooms.count == 2 && area(p, p.room(at: [5, 5])!) == 36)
  }
  @Test func renamedRoomSurvives() throws {
    var p = plan(rect(0, 0, 6, 4), [[3, 0], [3, 4]])
    let left = try #require(p.room(at: [1, 1])).id
    let i = try #require(p.rooms.firstIndex { $0.id == left })
    p.rooms[i].name = "Den"; p.rooms[i].kind = .office
    PlanEdits.moveCorner(&p, try #require(corner(p, [0, 0])), to: [-1, -0.5])
    #expect(p.room(at: [1, 1])?.name == "Den" && p.room(at: [1, 1])?.id == left)
    PlanEdits.moveWall(&p, try #require(wall(p, [3, 2])), by: 0.7)
    #expect(p.room(left)?.name == "Den" && p.room(left)?.kind == .office && p.rooms.count == 2)
    PlanEdits.addWalls(&p, [[-1, 3], [1.5, 3], [1.5, 4]])
    #expect(p.room(left)?.name == "Den" && p.rooms.count == 3)
  }
  @Test func updateIsStable() {
    var p = PlanTemplates.sampleApartment()
    let q = p
    RoomDetector.update(&p)
    #expect(p == q)
  }
  @Test func junkInputIsSafe() {
    var p = FloorPlan()
    RoomDetector.update(&p)
    #expect(p.rooms.isEmpty)
    p.corners = [Corner([0, 0]), Corner([.nan, 1])]
    p.walls = [Wall(start: p.corners[0].id, end: p.corners[1].id), Wall(start: UUID(), end: p.corners[0].id)]
    p.openings = [Opening(wall: UUID(), kind: .door, offset: 1)]
    RoomDetector.update(&p)
    #expect(p == FloorPlan())
  }
}

@Suite struct Edits {
  @Test func moveWallKeepsRoomSquare() throws {
    var p = plan(rect(0, 0, 4, 3))
    let w = try #require(p.walls.first { p.segment($0)?.a.x == 4 && p.segment($0)?.b.x == 4 })
    PlanEdits.moveWall(&p, w.id, by: try #require(p.segment(w)).normal(.a).x)
    #expect(abs(area(p, p.rooms[0]) - 15) < 1e-9 && p.corners.allSatisfy { [0, 5].contains($0.position.x) })
  }
  @Test func moveWallTakesWholeStraightRun() throws {
    var p = plan(rect(0, 0, 6, 3), [[2, 0], [2, 3]])
    let id = try #require(wall(p, [1, 3])), s = try #require(p.wall(id).flatMap { p.segment($0) })
    PlanEdits.moveWall(&p, id, by: s.normal(.a).y * 1)
    #expect(abs(p.rooms.map { area(p, $0) }.reduce(0, +) - 24) < 1e-9)
  }
  @Test func slantedNeighbourKeepsDirection() throws {
    var p = plan([[0, 0], [4, 0], [5, 2], [0, 2], [0, 0]])
    let id = try #require(wall(p, [2, 2])), s = try #require(p.wall(id).flatMap { p.segment($0) })
    PlanEdits.moveWall(&p, id, by: s.normal(.a).y * 2)
    #expect(corner(p, [6, 4]) != nil && corner(p, [0, 4]) != nil)
  }
  @Test func exactInsideLength() throws {
    var p = plan(rect(0, 0, 4, 3))
    let d = try #require(PlanMetrics.dimensions(p, p.rooms[0]).first { abs($0.length - 3.88) < 1e-9 })
    PlanMetrics.set(d, to: 4.2, in: &p)
    let after = PlanMetrics.dimensions(p, p.rooms[0]).map(\.length).sorted()
    #expect(zip(after, [2.88, 2.88, 4.2, 4.2]).allSatisfy { abs($0 - $1) < 1e-9 })
    #expect(abs(PlanMetrics.area(p, p.rooms[0]) - 4.2 * 2.88) < 1e-9)
  }
  @Test func exactLengthOfLooseWall() throws {
    var p = plan([[0, 0], [2, 0]])
    PlanEdits.setDistance(&p, from: p.walls[0].start, to: p.walls[0].end, 3.3)
    #expect(abs(p.segments[0].length - 3.3) < 1e-9)
  }
  @Test func reflexCornerMeasuresInside() throws {
    let p = plan([[0, 0], [3, 0], [3, 2], [5, 2], [5, 5], [0, 5], [0, 0]])
    let d = PlanMetrics.dimensions(p, p.rooms[0]).map { ($0.length * 100).rounded() / 100 }.sorted()
    #expect(d == [2, 2, 2.88, 2.88, 4.88, 4.88])
  }
  @Test func splitKeepsDoorInPlace() throws {
    var p = plan(rect(0, 0, 6, 3))
    let id = try #require(wall(p, [3, 0]))
    #expect(PlanEdits.setOpening(&p, Opening(wall: id, kind: .door, offset: 4.5)))
    let at = try #require(p.wall(p.openings[0].wall).flatMap { p.segment($0) }).point(at: p.openings[0].offset)
    #expect(PlanEdits.split(&p, id, at: 2) != nil)
    let o = p.openings[0], s = try #require(p.wall(o.wall).flatMap { p.segment($0) })
    #expect(o.wall != id && simd_distance(s.point(at: o.offset), at) < 1e-9 && p.walls.count == 5 && problems(p) == [])
  }
  @Test func deletingPartitionHealsWalls() throws {
    var p = plan(rect(0, 0, 6, 3), [[2, 0], [2, 3]])
    PlanEdits.setOpening(&p, Opening(wall: try #require(wall(p, [1, 0])), kind: .window, offset: 1, width: 0.8))
    let big = try #require(p.room(at: [4, 1]))
    PlanEdits.deleteWalls(&p, [try #require(wall(p, [2, 1.5]))])
    #expect(p.walls.count == 4 && p.corners.count == 4 && p.rooms.count == 1 && p.openings.count == 1)
    #expect(p.rooms[0].id == big.id)
    #expect(problems(p) == [])
  }
  @Test func deleteCornerStraightens() throws {
    var p = plan([[0, 0], [2, -1], [4, 0], [4, 3], [0, 3], [0, 0]])
    #expect(PlanEdits.deleteCorner(&p, try #require(corner(p, [2, -1]))))
    #expect(p.walls.count == 4 && abs(area(p, p.rooms[0]) - 12) < 1e-9)
    var q = plan(rect(0, 0, 6, 3), [[2, 0], [2, 3]])
    #expect(!PlanEdits.deleteCorner(&q, try #require(corner(q, [2, 0]))))
  }
  @Test func mergeClosesNearMisses() {
    var p = plan([[0, 0], [4, 0], [4, 3], [0, 3], [0.05, 0.04]])
    #expect(p.rooms.isEmpty)
    PlanEdits.mergeNearby(&p)
    #expect(p.rooms.count == 1 && problems(p) == [])
  }
  @Test func openingsStayInsideAndApart() throws {
    var p = plan(rect(0, 0, 4, 3))
    let id = try #require(wall(p, [2, 0]))
    let a = Opening(wall: id, kind: .door, offset: -5)
    #expect(PlanEdits.setOpening(&p, a) && abs(p.openings[0].offset - (0.06 + 0.405)) < 1e-9)
    #expect(PlanEdits.setOpening(&p, Opening(wall: id, kind: .window, offset: 0.5)))
    #expect(problems(p) == [])
    var wide = a; wide.width = 9
    #expect(PlanEdits.setOpening(&p, wide) && problems(p) == [])
    while PlanEdits.setOpening(&p, Opening(wall: id, kind: .window, offset: 1)) { #expect(p.openings.count < 8 && problems(p) == []) }
    #expect(p.openings.count > 2)
  }
  @Test func doorKeepsDistanceFromFixedEnd() throws {
    var p = plan(rect(0, 0, 4, 3))
    let id = try #require(wall(p, [2, 0])), s = try #require(p.wall(id).flatMap { p.segment($0) })
    PlanEdits.setOpening(&p, Opening(wall: id, kind: .door, offset: s.a.x == 0 ? 1 : 3))
    PlanEdits.moveCorner(&p, try #require(corner(p, [4, 0])), to: [5, 0])
    let t = try #require(p.wall(id).flatMap { p.segment($0) })
    #expect(abs(t.point(at: p.openings[0].offset).x - 1) < 1e-9)
  }
  @Test func scaling() {
    var p = PlanTemplates.sampleApartment()
    let n = p.rooms.count, a = p.bounds!
    PlanEdits.scale(&p, by: 1.25, about: .zero)
    #expect(p.rooms.count == n && abs(p.bounds!.max.x - a.max.x * 1.25) < 1e-9 && problems(p) == [])
  }
  @Test func finishesFollowSplitsAndNewRooms() throws {
    let old = plan(rect(0, 0, 6, 3))
    var new = old, d = Design(name: "x")
    let red = Finish(RGB(1, 0, 0))
    for w in old.walls { d.wallFinishes[Design.wallKey(w.id, .a)] = red; d.wallFinishes[Design.wallKey(w.id, .b)] = Finish(RGB(0, 0, 1)) }
    d.floorFinishes[old.rooms[0].id.uuidString] = red
    PlanEdits.addWalls(&new, [[2, 0], [2, 3]])
    var all = [d]
    PlanEdits.carryFinishes(from: old, to: new, in: &all)
    let outer = new.walls.filter { new.segment($0).map { abs($0.direction.x) > 0.5 } ?? false }
    #expect(outer.count == 4 && outer.allSatisfy { all[0].wallFinishes[Design.wallKey($0.id, .a)] == red })
    #expect(new.rooms.allSatisfy { all[0].floorFinishes[$0.id.uuidString] == red })
  }
  @Test func kindRenamesOnlyAutomaticNames() {
    var p = plan(rect(0, 0, 4, 3))
    PlanEdits.setKind(&p, p.rooms[0].id, .kitchen)
    #expect(p.rooms[0].name == "Kitchen")
    p.rooms[0].name = "Mum's room"
    PlanEdits.setKind(&p, p.rooms[0].id, .bedroom)
    #expect(p.rooms[0].name == "Mum's room" && p.rooms[0].kind == .bedroom)
  }
  @Test func largePlanIsQuick() {
    var p = FloorPlan()
    for i in 0...10 { p.corners += [Corner([Double(i) * 3, 0]), Corner([Double(i) * 3, 30])]; p.walls.append(Wall(start: p.corners[p.corners.count - 2].id, end: p.corners[p.corners.count - 1].id)) }
    for i in 0...10 { p.corners += [Corner([0, Double(i) * 3]), Corner([30, Double(i) * 3])]; p.walls.append(Wall(start: p.corners[p.corners.count - 2].id, end: p.corners[p.corners.count - 1].id)) }
    RoomDetector.update(&p)
    #expect(p.rooms.count == 100 && p.walls.count == 220)
    let t = ContinuousClock().measure { RoomDetector.update(&p) }
    print("update of 220 walls, 100 rooms: \(t)")
  }
  /// Hundreds of random edits must never produce a broken plan.
  @Test func randomEditsStayValid() {
    for seed in 1...8 as ClosedRange<UInt64> {
      var g = SplitMix64(seed: seed), p = seed % 2 == 0 ? PlanTemplates.sampleApartment() : plan(rect(0, 0, 5, 4))
      func r(_ a: Double, _ b: Double) -> Double { .random(in: a...b, using: &g) }
      for step in 0..<40 {
        let w = p.walls.randomElement(using: &g)?.id ?? UUID(), c = p.corners.randomElement(using: &g)
        let op = Int.random(in: 0..<9, using: &g)
        switch op {
        case 0: if p.walls.count < 45 { PlanEdits.addWalls(&p, (0..<3).map { _ in [r(0, 8), r(0, 6)] }) }
        case 1: if let c { PlanEdits.moveCorner(&p, c.id, to: c.position + [r(-1, 1), r(-1, 1)]) }
        case 2: PlanEdits.moveWall(&p, w, by: r(-1, 1))
        case 3: if p.walls.count > 8 { PlanEdits.deleteWalls(&p, [w]) }
        case 4: PlanEdits.split(&p, w, at: r(0, 4))
        case 5: PlanEdits.setOpening(&p, Opening(wall: w, kind: Opening.Kind.allCases.randomElement(using: &g)!, offset: r(0, 5)))
        case 6: if let c { PlanEdits.deleteCorner(&p, c.id) }
        case 7: PlanEdits.mergeNearby(&p)
        default: if let r0 = p.rooms.first, let d = PlanMetrics.dimensions(p, r0).first { PlanMetrics.set(d, to: r(1, 6), in: &p) }
        }
        let bad = problems(p)
        #expect(bad == [], "seed \(seed) step \(step) op \(op)")
        if !bad.isEmpty { return }
      }
    }
  }
}

@Suite struct Templates {
  @Test func rooms() {
    let a = PlanTemplates.room(width: 4, depth: 3, lShaped: false, name: "Studio", kind: .living)
    #expect(a.rooms.count == 1 && a.rooms[0].name == "Studio" && a.openings.count == 2 && problems(a) == [])
    let b = PlanTemplates.room(width: 5, depth: 4, lShaped: true, name: "L", kind: .living)
    #expect(b.rooms.count == 1 && b.corners.count == 6 && b.openings.count == 2 && problems(b) == [])
    #expect(problems(PlanTemplates.room(width: 0, depth: .nan, lShaped: true, name: "", kind: .other)) == [])
  }
  @Test func sample() {
    let p = PlanTemplates.sampleApartment()
    #expect(problems(p) == [])
    #expect(Set(p.rooms.map(\.kind)) == [.living, .kitchen, .bedroom, .bathroom, .hallway, .office] && p.rooms.count == 6)
    #expect(p.openings.filter { $0.kind == .door }.count == 3 && p.openings.filter { $0.kind == .window }.count == 6 && p.openings.filter { $0.kind == .passage }.count == 3)
    let total = p.rooms.reduce(0) { $0 + PlanMetrics.area(p, $1) }
    #expect((55...62).contains(total), "\(total)")
  }
}

@Suite struct Snapping {
  let p = plan(rect(0, 0, 4, 3))
  let o = PlanSnap.Options(reach: 0.1, grid: 0.05)
  @Test func priorities() {
    #expect(PlanSnap.snap([3.95, 0.04], in: p, o).point == [4, 0])
    #expect(PlanSnap.snap([2, 0.06], in: p, o).kind == .wall)
    let s = PlanSnap.snap([7.02, 1.06], from: [5, 1], in: p, o)
    #expect(s.kind == .angle && s.point.y == 1 && abs(s.point.x - 7) < 1e-9)
    let meet = PlanSnap.snap([4.07, 1.03], from: [6, 1], in: p, o)
    #expect(meet.kind == .wall && simd_distance(meet.point, [4, 1]) < 1e-9)
    let line = PlanSnap.snap([6.03, 2.97], from: [6, 1], in: p, o)
    #expect(line.kind == .align && simd_distance(line.point, [6, 3]) < 1e-9 && line.guides.count == 1)
  }
  @Test func disabled() {
    var off = o; off.enabled = false
    #expect(PlanSnap.snap([3.95, 0.04], in: p, off).point == [3.95, 0.04])
  }
  @Test func roundInsideLength() {
    var b = o; b.lengthBias = 0.12
    #expect(abs(PlanSnap.snap([8.1, 8], from: [5, 8], in: FloorPlan(), b).point.x - 8.12) < 1e-9)
  }
}

@Suite struct Drafts {
  let u = Underlay(file: "x", pixelSize: [1000, 800], origin: [1, 2], metresPerPixel: 0.01)
  var draft: PlanDraft {
    PlanDraft(walls: [.init(a: [0, 0], b: [500, 0], thickness: 20, confidence: 0.9), .init(a: [500, 0], b: [500, 400], thickness: 20, confidence: 0.9),
                      .init(a: [500, 400], b: [0, 400], thickness: 20, confidence: 0.9), .init(a: [0, 400], b: [0, 5], thickness: 20, confidence: 0.4),
                      .init(a: [250, 4], b: [250, 396], thickness: 10, confidence: 0.9)],
              openings: [.init(wall: 2, kind: .door, offset: 100, width: 80, hingeAtStart: true, swing: .a, confidence: 1), .init(wall: 4, kind: .window, offset: 100, width: 90, confidence: 0.3)],
              labels: [.init(text: "KITCHEN", kind: .kitchen, center: [100, 100])])
  }
  @Test func accept() throws {
    var p = FloorPlan()
    DraftMerge.add(draft, walls: [0, 1, 2, 3, 4], openings: [0], underlay: u, to: &p)
    #expect(p.rooms.count == 2 && p.openings.count == 1 && problems(p) == [])
    #expect(p.room(at: [2, 3])?.kind == .kitchen)
    let o = p.openings[0], s = try #require(p.wall(o.wall).flatMap { p.segment($0) })
    #expect(simd_distance(s.point(at: o.offset), [5, 6]) < 0.02)
    #expect(DraftMerge.alreadyDrawn(draft, u, in: p) == [0, 1, 2, 3, 4])
  }
  @Test func rejectedWallsStayOut() {
    var p = FloorPlan()
    DraftMerge.add(draft, walls: [0, 1], openings: [0, 1], underlay: u, to: &p)
    #expect(p.walls.count == 2 && p.openings.isEmpty)
  }
}
