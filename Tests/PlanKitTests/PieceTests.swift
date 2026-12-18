import DesignCore
import Foundation
import simd
import Testing
@testable import PlanKit

@Suite struct Pieces {
  private func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: RoomKind = .bedroom, among: FloorPlan = .init()) -> FloorPlan {
    PlanPieces.room([[x, y], [x + w, y], [x + w, y + h], [x, y + h]], kind: k, among: among.rooms, thickness: 0.12, height: 2.6)
  }
  private func home() throws -> FloorPlan {
    let a = box(0, 0, 4, 3, .living), b = box(4, 0, 3, 3)
    var p = try #require(PlanPieces.place(b, shift: .zero, in: a))
    let w = try #require(wall(p, [4, 1.5]))
    PlanEdits.setOpening(&p, Opening(wall: w, kind: .door, offset: 1.5))
    return p
  }

  @Test func roomsSideBySideShareAWall() throws {
    let p = try home()
    #expect(p.walls.count == 7 && p.rooms.count == 2 && problems(p) == [])
  }
  @Test func liftedRoomTakesItsDoorAndLeavesTheSharedWall() throws {
    let p = try home(), r = try #require(p.room(at: [5.5, 1.5])), l = try #require(PlanPieces.lift(p, room: r.id))
    #expect(l.rest.walls.count == 4 && l.rest.rooms.count == 1 && l.rest.openings.isEmpty && problems(l.rest) == [])
    #expect(l.piece.walls.count == 4 && l.piece.rooms.map(\.id) == [r.id] && l.piece.openings.count == 1 && l.copies.count == 1 && problems(l.piece) == [])
    let back = try #require(PlanPieces.place(l.piece, shift: .zero, in: l.rest))
    #expect(back.walls.count == 7 && back.openings.count == 1 && Set(back.rooms.map(\.id)) == Set(p.rooms.map(\.id)) && problems(back) == [])
    let away = try #require(PlanPieces.place(l.piece, shift: [2, 0], in: l.rest))
    #expect(away.walls.count == 8 && away.room(at: [7.5, 1.5])?.id == r.id && problems(away) == [])
  }
  @Test func crossingAnotherRoomIsRefusedButStandingInsideIsNot() throws {
    let big = box(0, 0, 6, 5, .living)
    #expect(PlanPieces.place(box(5, 1, 3, 3), shift: .zero, in: big) == nil)
    #expect(PlanPieces.place(box(0, 0, 6, 5), shift: .zero, in: big) == nil)
    for at in [Vec2(0, 0), [2, 2]] {
      let p = try #require(PlanPieces.place(box(at.x, at.y, 2, 1.5, .closet), shift: .zero, in: big))
      #expect(p.rooms.count == 2 && p.room(at: at + 0.5)?.kind == .closet && p.room(at: [5.5, 4.5])?.kind == .living && problems(p) == [])
    }
  }
  @Test func aClosetInsideMovesWithItsRoom() throws {
    let big = box(0, 0, 6, 5, .living), p = try #require(PlanPieces.place(box(2, 2, 2, 1.5, .closet), shift: .zero, in: big))
    let outer = try #require(p.room(at: [0.5, 0.5])), l = try #require(PlanPieces.lift(p, room: outer.id))
    #expect(l.rest.walls.isEmpty && l.piece.rooms.count == 2)
    let q = try #require(PlanPieces.place(l.piece, shift: [10, 0], in: l.rest))
    #expect(q.room(at: [13, 2.5])?.kind == .closet && problems(q) == [])
  }
  @Test func snapsOntoAWall() {
    let a = box(0, 0, 4, 3), s = PlanPieces.snap(box(0, 0, 3, 3), shift: [4.07, -0.05], in: a, .init(reach: 0.15, grid: 0.1))
    #expect(simd_distance(s.shift, [4, 0]) < 1e-9 && s.guides.count == 2)
    let free = PlanPieces.snap(box(0, 0, 3, 3), shift: [7.07, 5.03], in: a, .init(reach: 0.15, grid: 0.1))
    #expect(simd_distance(free.shift, [7.1, 5]) < 1e-9)
  }
  @Test(arguments: PlanPieces.Shape.allCases) func shapesTurnAndFlip(_ s: PlanPieces.Shape) throws {
    var p = PlanPieces.room(s, width: 5, depth: 4, kind: nil, among: [], thickness: 0.12, height: 2.6)
    #expect(p.rooms.count == 1 && problems(p) == [])
    PlanEdits.setOpening(&p, Opening(wall: p.walls[0].id, kind: .door, offset: 0.8))
    let door = try #require(p.openings.first), size = try #require(p.bounds)
    /// Where the open door ends up must move with the room.
    func tip(_ q: FloorPlan) throws -> Vec2 { let o = try #require(q.openings.first), g = try #require(q.wall(o.wall).flatMap(q.segment)); return g.point(at: o.offset) + g.normal(o.swing) * 0.5 }
    let before = try tip(p), turned = PlanPieces.turned(p, about: .zero), flipped = PlanPieces.mirrored(p, about: .zero), b = try #require(turned.bounds)
    #expect(abs((b.max - b.min).x - (size.max - size.min).y) < 1e-9 && door.width > 0)
    let afterTurn = try tip(turned), afterFlip = try tip(flipped)
    #expect(simd_distance(afterTurn, [-before.y, before.x]) < 1e-9 && simd_distance(afterFlip, [-before.x, before.y]) < 1e-9)
    for q in [turned, flipped] { let o = try #require(PlanPieces.place(q, shift: [1, 1], in: FloorPlan())); #expect(o.rooms.map(\.id) == p.rooms.map(\.id) && problems(o) == []) }
  }
  @Test func aRectangleGetsRoundInsideSizes() {
    let s = PlanSnap.rectangle(from: .zero, to: [3.17, -2.31], in: FloorPlan(), .init(reach: 0.1, grid: 0.1, lengthBias: 0.12))
    #expect(simd_distance(s.point, [3.12, -2.32]) < 1e-9)
  }

  /// A bathroom over a hall, both left of a bedroom, so the bedroom's wall is one straight line of two parts.
  private func stepped() -> FloorPlan {
    var p = FloorPlan()
    PlanEdits.addWalls(&p, [[0, 0], [6, 0], [6, 5], [0, 5], [0, 0]]); PlanEdits.addWalls(&p, [[3, 0], [3, 5]]); PlanEdits.addWalls(&p, [[0, 3], [3, 3]])
    return p
  }
  @Test(arguments: [0.6, -0.5, 3.0 - 0.6]) func pushingPartOfAWallMakesAStep(_ d: Double) throws {
    var p = stepped(); let before = p
    let w = try #require(p.walls.first { w in p.segment(w).map { abs($0.a.x - 3) < 1e-6 && abs($0.b.x - 3) < 1e-6 && max($0.a.y, $0.b.y) < 3.1 } ?? false }), s = try #require(p.segment(w))
    p.openings = [Opening(wall: w.id, kind: .door, offset: 1.5)]
    PlanEdits.pushWall(&p, w.id, by: d * (s.normal(.a).x > 0 ? 1 : -1))
    let moved = try #require(p.wall(w.id).flatMap(p.segment))
    #expect(abs(moved.a.x - (3 + d)) < 1e-6 && abs(moved.length - 3) < 1e-6 && p.rooms.count == 3 && p.openings.count == 1)
    // The hall below keeps its wall, no floor is lost and the rooms are the same ones.
    #expect(p.segments.contains { abs($0.a.x - 3) < 1e-6 && abs($0.b.x - 3) < 1e-6 && max($0.a.y, $0.b.y) > 4.9 })
    let total = p.rooms.reduce(0) { $0 + abs(Geo.signedArea(p.polygon($1))) }
    #expect(abs(total - 30) < 1e-6 && Set(p.rooms.map(\.id)) == Set(before.rooms.map(\.id)))
  }
}
