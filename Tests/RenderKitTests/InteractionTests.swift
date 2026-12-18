import DesignCore
import Foundation
import simd
import Testing
@testable import RenderKit

@MainActor @Suite struct InteractionTests {
  private func studio(_ items: [PlacedItem]) -> Studio { var p = twoRooms().project; p.design.items = items; return Studio(p) }
  private let table = PlacedItem(asset: thing("table", [1, 0.7, 0.6]), position: [2, 2])
  private func lamp(on t: PlacedItem) -> PlacedItem { PlacedItem(asset: thing("lamp", [0.3, 0.5, 0.3], .surface), position: t.position, elevation: 0.7, parent: t.id) }

  @Test func clickSelectsAndEmptyFloorClears() {
    let s = studio([table])
    s.click(s.at(table.position, 0.7)); #expect(s.workspace.selection == [table.id]); #expect(!s.session.canUndo)
    s.click(s.at([4, 3])); #expect(s.workspace.selection.isEmpty && s.workspace.room == s.c.plan.rooms[0].id)
  }
  @Test func dragKeepsTheGrabPointAndIsOneUndoStep() {
    let l = lamp(on: table), s = studio([table, l])
    // Grab the top near one end, and move that spot by exactly one metre.
    s.drag(s.at([2.3, 2.1], 0.7), s.at([3.3, 2.6], 0.7), release: false)
    #expect(s.items == [table, l], "the model must not change during a drag")
    s.up(s.at([3.3, 2.6], 0.7))
    #expect(simd_distance(s.items[0].position, [3, 2.5]) < 0.003)
    #expect(simd_distance(s.items[1].position, s.items[0].position) < 0.002 && s.items[1].parent == table.id)
    s.session.undo(); s.c.sync()
    #expect(s.items == [table, l] && !s.session.canUndo)
  }
  @Test func aTinyMoveIsAClick() {
    let s = studio([table]), p = s.at(table.position, 0.7)
    s.down(p); s.c.pointerDragged(CGPoint(x: p.x + 2, y: p.y + 2), [], time: 1); s.up(p)
    #expect(s.items == [table] && !s.session.canUndo)
  }
  @Test func escapeRestoresADrag() {
    let s = studio([table])
    s.drag(s.at(table.position, 0.7), s.at([4, 3], 0.7), release: false); s.c.keyDown(.escape, []); s.up(s.at([4, 3], 0.7))
    #expect(s.items == [table] && !s.session.canUndo && !s.c.isMoving)
    #expect(abs(s.c.scene.nodes[table.id]!.root.position.x - 2) < 1e-5)
  }
  @Test func lockedItemsStay() {
    var t = table; t.locked = true
    let s = studio([t]); s.drag(s.at(t.position, 0.7), s.at([4, 3], 0.7)); s.c.delete()
    #expect(s.items == [t] && s.workspace.toast != nil)
  }
  @Test func catalogItemsFollowThePointerUntilClicked() {
    let s = studio([])
    s.workspace.carrying = table.asset; s.c.sync()
    #expect(s.c.isMoving)
    s.move(s.at([1, 1])); s.move(s.at([3, 2])); #expect(s.items.isEmpty)
    s.click(s.at([3, 2]), .shift); #expect(s.items.count == 1 && s.c.isMoving && s.workspace.carrying != nil)
    s.move(s.at([1, 3])); s.click(s.at([1, 3])); #expect(s.items.count == 2 && !s.c.isMoving && s.workspace.carrying == nil)
    #expect(Set(s.items.map(\.id)).count == 2 && s.workspace.selection == [s.items[1].id])
    s.session.undo(); #expect(s.items.count == 1)
    s.workspace.carrying = table.asset; s.c.sync(); s.move(s.at([2, 2])); s.c.keyDown(.escape, []); #expect(s.items.count == 1 && s.workspace.carrying == nil)
    #expect(s.c.scene.nodes.count == 1)
  }
  @Test func duplicatesBringWhatStandsOnThem() {
    let l = lamp(on: table), s = studio([table, l])
    s.workspace.selection = [table.id]; s.move(s.at([2, 2])); s.c.keyDown(.character("d"), .command); s.move(s.at([4, 3])); s.click(s.at([4, 3]))
    #expect(s.items.count == 4)
    let t2 = s.items[2], l2 = s.items[3]
    #expect(l2.parent == t2.id && t2.id != table.id && simd_distance(t2.position, l2.position) < 0.002 && s.items[0] == table)
  }
  @Test func rotationStepsFromTheWallAndComesFullCircle() {
    var t = table; t.rotation = 0.1
    let s = studio([t]); s.workspace.selection = [t.id]
    s.c.keyDown(.character("."), []); let first = s.items[0].rotation
    #expect(abs(remainder(first, .pi / 4)) < 0.002)
    for _ in 0..<4 { s.c.keyDown(.character("."), []) }
    #expect(abs(abs(remainder(s.items[0].rotation - first, 2 * .pi)) - .pi) < 0.002)
    s.c.setRotation(degrees: 33); #expect(abs(s.items[0].rotation * 180 / .pi - 33) < 0.06)
  }
  @Test func draggingTheRingTurnsTheItem() throws {
    let s = studio([table]); s.workspace.selection = [table.id]; s.c.sync(); _ = s.c.step(0.016)
    let r = try #require(s.c.overlay.ring)
    let goal = s.at(table.position + Geo.facing(.pi / 2 + 0.03) * 1.2, 0.02)
    s.drag(r.handle, goal)
    #expect(abs(s.items[0].rotation - .pi / 2) < 0.002, "15 degree steps catch within 4 degrees")
    #expect(s.session.undoName == "Rotate"); s.session.undo(); #expect(s.items == [table])
  }
  @Test func nudgesMergeIntoOneStep() {
    let s = studio([table]); s.workspace.selection = [table.id]
    for _ in 0..<5 { s.c.keyDown(.right, []) }
    #expect(abs(s.items[0].position.x - 2.05) < 0.001 && abs(s.items[0].position.y - 2) < 0.001)
    s.session.undo(); #expect(s.items == [table])
  }
  @Test func removingATableRemovesTheLamp() {
    let l = lamp(on: table), s = studio([table, l]); s.workspace.selection = [table.id]
    s.c.keyDown(.delete, [])
    #expect(s.items.isEmpty && s.workspace.selection.isEmpty)
    s.session.undo(); #expect(s.items == [table, l])
  }
  @Test func aLampMovesFromTableToFloorAndBack() {
    let l = lamp(on: table), s = studio([table, l])
    s.drag(s.at(l.position, 1.0), s.at([4, 3], 0.3)); #expect(s.items[1].parent == nil && s.items[1].elevation == 0)
    s.session.undo(); s.c.sync(); #expect(s.items[1] == l)
  }
  @Test func paintCoversOneWallOrTheRoom() {
    let s = studio([table]), f = Finish(RGB("#335577"), .paint)
    s.workspace.tool = .paint(f); s.c.sync()
    s.click(s.at([4.3, 0.06], 1.2)); #expect(s.c.design.wallFinishes.count == 1)
    s.click(s.at([4.3, 0.06], 1.2), .shift); #expect(s.c.design.wallFinishes.count == 4)
    s.click(s.at(table.position, 0.7)); #expect(s.items[0].asset.finishes["body"] == Finish(RGB("#335577"), .fabric), "a colour keeps the material")
    s.workspace.tool = .eyedropper; s.c.sync(); s.click(s.at(table.position, 0.7), .option); #expect(s.workspace.tool == .paint(Finish(RGB("#335577"), .fabric)))
  }
  @Test func viewsChangeAndReturn() {
    let s = studio([table]), home = s.c.camera
    s.c.keyDown(.character("t"), []); _ = s.c.step(0.016); #expect(s.c.camera.ortho && s.workspace.view == .top)
    s.drag(s.at(table.position, 0.7), s.at([3, 3], 0.7)); #expect(simd_distance(s.items[0].position, [3, 3]) < 0.003)
    s.c.keyDown(.character("t"), []); _ = s.c.step(0.016); #expect(s.c.camera == home)
    s.workspace.selection = []; s.workspace.view = .walk; s.c.sync(); _ = s.c.step(0.016)
    #expect(abs(s.c.camera.position.y - 1.6) < 1e-4 && s.c.scene.lowered.isEmpty)
    s.c.keyDown(.escape, []); _ = s.c.step(0.016); #expect(s.workspace.view == .dollhouse && s.c.camera.distance > 2)
  }
  @Test func measuresBetweenCorners() throws {
    let s = studio([]); s.workspace.tool = .measure; s.c.sync()
    s.click(s.at([0.06, 0.06])); s.click(s.at([4.94, 0.06])); _ = s.c.step(0.016)
    #expect(abs(try #require(s.c.overlay.measures.first).metres - 4.88) < 0.01)
  }
  @Test func marqueeSelects() {
    let other = PlacedItem(asset: thing("box", [0.5, 0.5, 0.5]), position: [4, 3]), s = studio([table, other])
    let a = s.at(table.position, 0.35), b = s.at(other.position, 0.25)
    s.drag(CGPoint(x: min(a.x, b.x) - 60, y: max(a.y, b.y) + 60), CGPoint(x: max(a.x, b.x) + 60, y: min(a.y, b.y) - 60))
    #expect(s.workspace.selection == [table.id, other.id] && s.c.overlay.marquee == nil)
  }
}
