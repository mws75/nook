import DesignCore
import Foundation
import PlanKit
import simd
import Testing
@testable import LibraryUI

@Suite struct LibraryTests {
  private func thing(_ type: String, _ size: Vec3, _ support: Support = .floor) -> Asset { Asset(name: type, category: .decor, source: .parametric(type: type, options: [:]), size: size, support: support, finishes: [:]) }

  @Test(arguments: [false, true]) func aStyledRoomGoesBackWhereItCameFrom(ell: Bool) throws {
    let plan = PlanTemplates.room(width: 6, depth: 5, lShaped: ell, name: "Living", kind: .living), room = try #require(plan.rooms.first)
    let facts = try #require(RoomFacts(plan, room.id)), b = facts.bounds
    // Near the walls of the corner with the most room around it.
    let corner = try #require([b.min + Vec2(1, 1), Vec2(b.max.x - 1, b.min.y + 1), b.max - 1, Vec2(b.min.x + 1, b.max.y - 1)].first { Geo.contains(facts.polygon, $0) })
    var d = Design(name: "A"); d.items = [PlacedItem(asset: thing("stool", [0.5, 0.5, 0.5]), position: corner)]
    let s = try #require(RoomTransfer.capture(room.id, name: "Mine", design: d, plan: plan))
    var e = Design(name: "B")
    let left = RoomTransfer.apply(s, to: room.id, plan: plan, replacing: true, design: &e)
    #expect(left.isEmpty && e.items.count == 1)
    #expect(simd_distance(e.items[0].position, corner) < 0.02, "\(e.items[0].position) is not \(corner)")
  }
  @Test func aTurnedRoomIsSavedLevel() throws {
    var plan = PlanTemplates.room(width: 6, depth: 4, lShaped: false, name: "Living", kind: .living)
    for i in plan.corners.indices { plan.corners[i].position = Geo.rotate(plan.corners[i].position, 0.4) }
    let room = try #require(plan.rooms.first), facts = try #require(RoomFacts(plan, room.id)), mid = (facts.bounds.min + facts.bounds.max) / 2
    var d = Design(name: "A"); d.items = [PlacedItem(asset: thing("stool", [0.5, 0.5, 0.5]), position: mid, rotation: 0.4)]
    let s = try #require(RoomTransfer.capture(room.id, name: "Mine", design: d, plan: plan))
    #expect(abs(max(s.size.x, s.size.y) - 6) < 0.01 && abs(min(s.size.x, s.size.y) - 4) < 0.01)
    let r = s.items[0].rotation, off = r - (r / (.pi / 2)).rounded() * .pi / 2
    #expect(abs(off) < 1e-6 && simd_length(s.items[0].position) < 0.01)
  }
  @Test func aPendantKeepsItsTopAtTheCeiling() {
    var d = Design(name: "A"); let p = PlacedItem(asset: thing("pendant", [0.4, 0.6, 0.4], .ceiling), position: .zero, elevation: 2); d.items = [p]
    ItemEditing.resize(p.id, to: [0.4, 0.9, 0.4], in: &d)
    #expect(abs(d.items[0].elevation + d.items[0].asset.size.y - 2.6) < 1e-9)
  }
}
