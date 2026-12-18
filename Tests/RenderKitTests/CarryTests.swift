import DesignCore
import Foundation
import simd
import Testing
@testable import RenderKit

@MainActor @Suite struct CarryTests {
  @Test func aSecondPickReplacesTheFirst() {
    let s = Studio(twoRooms().project)
    s.workspace.carrying = thing("chair", [0.5, 0.8, 0.5]); s.c.sync(); s.move(s.at([1, 1]))
    let b = thing("table", [1, 0.7, 0.6]); s.workspace.carrying = b; s.c.sync()
    #expect(s.c.isMoving && s.workspace.carrying == b)
    s.move(s.at([2, 2])); s.click(s.at([2, 2]))
    #expect(s.items.map(\.asset.name) == ["table"])
  }
  @Test func undoWhileCarryingOnlyPutsItBack() async {
    let s = Studio(twoRooms().project)
    let start = Task { await s.c.start() }; await start.value
    s.session.editDesign("Add") { $0.items = [PlacedItem(asset: thing("stool", [0.4, 0.5, 0.4]), position: [1, 1])] }; s.c.sync()
    s.workspace.carrying = thing("chair", [0.5, 0.8, 0.5]); s.c.sync(); s.move(s.at([2, 2]))
    #expect(s.workspace.cancelMove?() == true)
    #expect(!s.c.isMoving && s.workspace.carrying == nil && s.items.count == 1)
    #expect(s.workspace.cancelMove?() == false)
    s.c.stop(); #expect(s.workspace.cancelMove == nil && s.workspace.currentView == nil)
  }
}
