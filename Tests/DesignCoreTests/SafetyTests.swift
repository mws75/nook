import Foundation
import Testing
@testable import DesignCore

/// Nothing the user did may be lost, and nothing they deleted may come back.
@MainActor @Suite struct SafetyTests {
  private func folder() throws -> URL { let u = FileManager.default.temporaryDirectory.appending(path: "nook-\(UUID())"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
  private func item() -> PlacedItem { PlacedItem(asset: Asset(name: "Stool", category: .seating, source: .parametric(type: "stool", options: [:]), size: [0.4, 0.5, 0.4], finishes: [:]), position: [1, 1]) }

  @Test func closingSavesAndThenRefusesEverything() throws {
    let s = try ProjectSession.create(Project(name: "Home"), in: try folder())
    s.editDesign("Add") { $0.items.append(item()) }
    #expect(s.close())
    s.editDesign("Late") { $0.items = [] }; s.editWithoutUndo { $0.name = "Late" }; s.undo()
    #expect(s.save())
    #expect(try ProjectSession.open(s.url).project.design.items.count == 1)
  }
  @Test func aDeletedProjectStaysDeleted() throws {
    let s = try ProjectSession.create(Project(name: "Home"), in: try folder())
    try FileManager.default.removeItem(at: s.url)
    s.editDesign("Add") { $0.items.append(item()) }
    #expect(!s.save() && s.saveError != nil && !s.close())
    #expect(throws: (any Error).self) { try s.vault.add(Data([1, 2, 3]), ext: "png") }
    #expect(!FileManager.default.fileExists(atPath: s.url.path))
    // The work itself is still there and can go somewhere else.
    let copy = try folder().appending(path: "Copy.nook"); try s.saveCopy(to: copy)
    #expect(try ProjectSession.open(copy).project.design.items.count == 1)
    #expect(s.close(discarding: true) && s.isClosed)
  }
  @Test func aCopyBringsItsPictures() throws {
    let s = try ProjectSession.create(Project(name: "Home"), in: try folder()), f = try s.vault.add(Data([1, 2, 3]), ext: "png")
    let copy = try folder().appending(path: "Copy.nook"); try s.saveCopy(to: copy)
    #expect(try Data(contentsOf: ProjectFile.vault(copy).url(f)) == Data([1, 2, 3]))
  }
  @Test func undoKeepsTheTimeOfDayAndTheVersionItBelongsTo() throws {
    var p = Project(name: "Home"); let other = Design(name: "Other"); p.designs.append(other)
    let first = p.activeDesign, s = try ProjectSession.create(p, in: try folder())
    s.editDesign("Add") { $0.items.append(item()) }
    s.editWithoutUndo { $0.design.timeOfDay = 21 }
    s.undo(); #expect(s.project.design.items.isEmpty && s.project.design.timeOfDay == 21)
    s.redo(); #expect(s.project.design.items.count == 1 && s.project.design.timeOfDay == 21)
    // Undo from another version shows the version that changes.
    s.editWithoutUndo { $0.activeDesign = other.id }
    s.editDesign("Add") { $0.items.append(item()) }
    s.undo(); #expect(s.project.activeDesign == other.id && s.project.design.items.isEmpty)
    s.undo(); #expect(s.project.activeDesign == first && s.project.design.items.isEmpty)
    s.redo(); #expect(s.project.activeDesign == first && s.project.design.items.count == 1)
    s.redo(); #expect(s.project.activeDesign == other.id && s.project.design.items.count == 1)
  }
}
