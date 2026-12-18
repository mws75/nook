import DesignCore
import Foundation
import PlanKit
import Testing
@testable import GenerateUI

@Suite struct ApplyTests {
  private func thing(_ type: String, _ support: Support = .floor) -> Asset { Asset(name: type, category: .decor, source: .parametric(type: type, options: [:]), size: [0.5, 0.5, 0.5], support: support, finishes: [:]) }
  private var plan: FloorPlan { PlanTemplates.room(width: 6, depth: 5, lShaped: false, name: "Living", kind: .living) }

  @Test func theSameIdeaTwiceNeverSharesIds() throws {
    let plan = plan, room = try #require(plan.rooms.first), b = try #require(plan.bounds), mid = (b.min + b.max) / 2
    let table = PlacedItem(asset: thing("table"), position: mid), lamp = PlacedItem(asset: thing("lamp", .surface), position: mid, elevation: 0.5, parent: table.id)
    let idea = Idea(title: "1", detail: "", rooms: [.init(room: room.id, kept: [], items: [table, lamp], palette: nil)], leftOut: [])
    var d = Design(name: "A"); idea.apply(to: &d, plan: plan)
    for i in d.items.indices { d.items[i].position = b.max + 3 } // moved out of the room
    idea.apply(to: &d, plan: plan)
    #expect(d.items.count == 4 && Set(d.items.map(\.id)).count == 4)
    for l in d.items where l.asset.support == .surface { #expect(l.parent.flatMap(d.item)?.position == l.position) }
  }
  @Test func aLockedLampKeepsItsTable() throws {
    let plan = plan, room = try #require(plan.rooms.first), b = try #require(plan.bounds), mid = (b.min + b.max) / 2
    let table = PlacedItem(asset: thing("table"), position: mid), chair = PlacedItem(asset: thing("chair"), position: mid + 1)
    var lamp = PlacedItem(asset: thing("lamp", .surface), position: mid, elevation: 0.5, parent: table.id); lamp.locked = true
    var d = Design(name: "A"); d.items = [table, chair, lamp]
    #expect(Set(Composer.kept(d, plan: plan, room: room.id, keep: .locked).map(\.id)) == [table.id, lamp.id])
    #expect(Composer.kept(d, plan: plan, room: room.id, keep: .nothing).isEmpty)
  }
  /// Locking or adding a piece after generating must not let an old idea remove it.
  @MainActor @Test func oldIdeasGoWhenWhatToKeepChanges() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "nook-\(UUID())")
    var p = Project(name: "Home"); p.plan = plan
    let room = try #require(p.plan.rooms.first), b = try #require(p.plan.bounds)
    p.design.items = [PlacedItem(asset: thing("stool"), position: (b.min + b.max) / 2)]
    let s = try ProjectSession.create(p, in: dir), m = GenerateModel(s, Workspace(), LibraryStore(folder: dir.appending(path: "lib")))
    m.room = room.id
    func make() async throws { m.generate(); for _ in 0..<600 where m.running || m.ideas.isEmpty { try await Task.sleep(for: .milliseconds(50)) } }
    try await make(); let idea = try #require(m.ideas.first)
    s.editDesign("Lock") { $0.items[0].locked = true }
    m.apply(idea)
    #expect(m.ideas.isEmpty && s.project.design.items.count == 1, "an idea made before the lock must not be used")
    try await make(); let next = try #require(m.ideas.first); m.apply(next)
    #expect(s.project.design.items.contains { $0.locked } && s.project.design.items.count > 1)
    m.refresh(); #expect(!m.ideas.isEmpty, "applying an idea keeps the others to choose from")
  }
}

@Suite struct FloorPlanFixtureTests {
  @Test func generatingWorksAroundFixturesFromThePlan() throws {
    let plan = PlanTemplates.room(width: 4, depth: 4, lShaped: false, name: "Kitchen", kind: .kitchen), room = try #require(plan.rooms.first)
    func thing(_ t: String, _ c: AssetCategory) -> Asset { Asset(name: t, category: c, source: .parametric(type: t, options: [:]), size: [0.6, 0.9, 0.6]) }
    var sink = PlacedItem(asset: thing("sink_cabinet", .kitchen), position: [1, 1]); sink.builtIn = true
    var d = Design(name: "A"); d.items = [sink, PlacedItem(asset: thing("stool", .seating), position: [2, 2])]
    for k in Keep.allCases { #expect(Composer.kept(d, plan: plan, room: room.id, keep: k).contains { $0.id == sink.id }) }
    let more = Composer.missing([thing("range", .appliances), thing("bar_stool", .seating)], given: [sink])
    #expect(more.map(\.type) == ["bar_stool"])
  }
}
