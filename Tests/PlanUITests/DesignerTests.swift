import CoreGraphics
import DesignCore
import Foundation
import PlanKit
import simd
import Testing
@testable import PlanUI

/// The floor plan designer driven by its pointer and keys. 100 points to the meter, page origin at the canvas corner.
@MainActor @Suite struct DesignerTests {
  private func make() throws -> PlanEditor {
    let dir = FileManager.default.temporaryDirectory.appending(path: "nook-designer-\(UUID())")
    var p = Project(name: "Test"); p.units = .metric
    let e = PlanEditor(session: try ProjectSession.create(p, in: dir), workspace: Workspace(), library: LibraryStore(folder: dir))
    e.prepare(); e.scale = 100; e.offset = .zero; e.fitted = true; e.gridChoice = 0.1
    return e
  }
  private func drag(_ e: PlanEditor, _ a: Vec2, _ b: Vec2) {
    func at(_ p: Vec2) -> CGPoint { CGPoint(x: p.x * 100, y: p.y * 100) }
    e.pointerMoved(at(a)); e.pointerDown(at(a))
    for i in 1...10 { e.pointerDragged(at(a + (b - a) * Double(i) / 10)) }
    e.pointerUp(at(b))
  }
  private func click(_ e: PlanEditor, _ a: Vec2) { let p = CGPoint(x: a.x * 100, y: a.y * 100); e.pointerMoved(p); e.pointerDown(p); e.pointerUp(p) }
  private func inside(_ e: PlanEditor, _ r: Room) -> Vec2 { let p = PlanMetrics.innerPolygon(e.plan, r); return p.reduce(p[0], simd_max) - p.reduce(p[0], simd_min) }

  @Test func emptyPageStartsWithTheRoomTool() throws { let e = try make(); #expect(e.tool == .room) }

  @Test func draggingOutTwoRoomsSharesAWall() throws {
    let e = try make()
    drag(e, [1, 1], [5.08, 4.14])
    let a = try #require(e.plan.rooms.first)
    #expect(simd_distance(inside(e, a), [4, 3]) < 1e-6 && e.selection == .room(a.id))
    drag(e, [5.15, 1.04], [8.02, 4.16])
    #expect(e.plan.rooms.count == 2 && e.plan.walls.count == 7)
    e.session.undo(); e.session.undo()
    #expect(e.plan.walls.isEmpty)
  }
  @Test func typedSizeAfterOneClick() throws {
    let e = try make()
    click(e, [1, 1]); e.pointerMoved(CGPoint(x: 300, y: 300))
    for c in "4.2 x 3.5" { #expect(e.key(String(c), code: 0)) }
    _ = e.key("\r", code: 36)
    let r = try #require(e.plan.rooms.first)
    #expect(simd_distance(inside(e, r), [4.2, 3.5]) < 1e-6)
  }
  @Test func movingARoomTakesItsFurnitureAndUndoesInOneStep() throws {
    let e = try make()
    drag(e, [1, 1], [4, 4]); drag(e, [4.1, 1], [7, 4])
    let r = try #require(e.plan.room(at: [5.5, 2.5])), still = try #require(e.plan.room(at: [2, 2]))
    let chair = Asset(name: "chair", category: .seating, source: .parametric(type: "x", options: [:]), size: [0.5, 0.8, 0.5])
    e.session.editDesign("Add") { $0.items = [PlacedItem(asset: chair, position: [5.5, 2.5]), PlacedItem(asset: chair, position: [2, 2])] }
    e.tool = .select
    let before = e.session.project, was = Geo.centroid(e.plan.polygon(r))
    drag(e, [6, 2], [6, 7])
    let now = try #require(e.plan.room(r.id)), moved = Geo.centroid(e.plan.polygon(now)) - was
    #expect(moved.y > 4 && e.plan.room(still.id) != nil && e.plan.walls.count == 8)
    #expect(simd_distance(e.session.project.design.items[0].position, Vec2(5.5, 2.5) + moved) < 1e-9 && e.session.project.design.items[1].position == [2, 2])
    e.session.undo()
    #expect(e.session.project.plan == before.plan && e.session.project.designs == before.designs)
  }
  @Test func aRoomDroppedAcrossAnotherGoesBack() throws {
    let e = try make()
    drag(e, [1, 1], [4, 4]); drag(e, [6, 1], [9, 4]); e.tool = .select
    let p = e.plan
    drag(e, [7, 2], [4, 2.4])
    #expect(e.plan == p && e.carry == nil && e.workspace.toast != nil)
  }
  @Test func escapeAndUndoPutACarriedRoomBack() throws {
    let e = try make()
    drag(e, [1, 1], [4, 4]); e.tool = .select
    let p = e.plan
    e.pointerDown(CGPoint(x: 200, y: 200)); e.pointerDragged(CGPoint(x: 500, y: 200))
    #expect(e.carry != nil)
    _ = e.key("\u{1b}", code: 53); e.pointerDragged(CGPoint(x: 520, y: 200)); e.pointerUp(CGPoint(x: 520, y: 200))
    #expect(e.carry == nil && e.plan == p)
    e.duplicate(p.rooms[0].id); #expect(e.workspace.cancelMove?() == true && e.workspace.cancelMove?() == false)
  }
  @Test func shapesAndDoorsDragInFromThePanels() throws {
    let e = try make()
    e.newRoom = NewRoom(shape: .ell, width: 4, depth: 3, kind: .office)
    e.dragIn(.room, at: nil); #expect(e.carry == nil)
    e.dragIn(.room, at: CGPoint(x: 400, y: 300)); e.dropIn(.room, at: CGPoint(x: 400, y: 300))
    #expect(e.plan.rooms.map(\.kind) == [.office] && e.plan.walls.count == 6)
    let b = try #require(e.plan.bounds), low = b.max.y
    let at = CGPoint(x: 400, y: low * 100 + 4)
    e.dragIn(.opening(.door), at: at); #expect(e.ghost != nil)
    e.dropIn(.opening(.door), at: at)
    #expect(e.plan.openings.count == 1 && e.tool == .select && e.selection == .opening(e.plan.openings[0].id))
    e.dragIn(.room, at: at); e.dropIn(.room, at: nil); #expect(e.plan.rooms.count == 1 && e.carry == nil)
  }
  @Test func turnFlipAndDuplicate() throws {
    let e = try make()
    drag(e, [2, 2], [6, 4.5])
    let r = e.plan.rooms[0], s = inside(e, r)
    e.turnRoom(r.id); #expect(simd_distance(inside(e, e.plan.rooms[0]), [s.y, s.x]) < 1e-6)
    e.flipRoom(r.id); #expect(e.plan.rooms.count == 1)
    e.duplicate(r.id); click(e, [9, 6])
    #expect(e.plan.rooms.count == 2 && Set(e.plan.rooms.map(\.name)).count == 2)
  }
  @Test func wallsDrawByDraggingAndShiftKeepsThemStraight() throws {
    let e = try make(); e.tool = .wall
    drag(e, [1, 1], [4, 1.02])
    #expect(e.plan.walls.count == 1 && e.chain.isEmpty)
    click(e, [1, 3]); e.pointerDown(CGPoint(x: 350, y: 430), .init(shift: true))
    let w = try #require(e.plan.segments.last); #expect(abs(w.a.y - w.b.y) < 1e-9)
  }
  @Test func measuringSnapsToWallFaces() throws {
    let e = try make()
    drag(e, [1, 1], [5.12, 4.12]); e.tool = .measure
    click(e, [1.1, 2.5]); click(e, [5.02, 2.53])
    let t = try #require(e.tape)
    #expect(t.done && abs(t.length - 4) < 1e-6)
  }
  @Test func snapOffAndOption() throws {
    let e = try make(); e.snapping = false
    drag(e, [1.013, 1.027], [4.041, 3.339])
    #expect(abs(inside(e, e.plan.rooms[0]).x - (3.028 - 0.12)) < 1e-6)
    #expect(e.snaps(.init(option: true)) && !e.snaps(.init()))
  }
}
