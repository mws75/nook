import Foundation
import simd
import Testing
@testable import DesignCore

@Test func parsesLengths() {
  func near(_ s: String, _ m: Double, _ bare: BareUnit = .feet) { #expect(abs((Length.parse(s, bare: bare) ?? -1) - m) < 1e-9, "\(s)") }
  near("12'6\"", 3.81); near("12 ft 6 in", 3.81); near("12’ 6”", 3.81); near("6' 2 1/2\"", 1.8923); near("84\"", 2.1336)
  near("3.8 m", 3.8); near("3,8m", 3.8); near("385 cm", 3.85); near("3850mm", 3.85); near("10", 3.048); near("10", 0.254, .inches)
  for bad in ["", "abc", "-3", "12'x", "1/0"] { #expect(Length.parse(bad, bare: .feet) == nil, "\(bad)") }
}
@Test func formatsLengths() {
  #expect(Length.format(3.81, .imperial) == "12' 6\""); #expect(Length.format(0.3048, .imperial) == "1'")
  #expect(Length.format(0.3047, .imperial) == "1'"); #expect(Length.format(0.85, .metric) == "85 cm"); #expect(Length.format(3.81, .metric) == "3.81 m")
}
@Test func rotationMatchesSimdQuaternion() {
  for a in [0.0, 0.4, 1.9, -2.2] {
    let q = simd_quatd(angle: a, axis: [0, 1, 0]).act([0.3, 0, -1.2]), p = Geo.rotate([0.3, -1.2], a)
    #expect(abs(q.x - p.x) < 1e-12 && abs(q.z - p.y) < 1e-12)
    #expect(simd_distance(Geo.facing(a), Geo.rotate([0, 1], a)) < 1e-12)
    #expect(simd_distance(Geo.facing(Geo.angle(facing: Geo.facing(a))), Geo.facing(a)) < 1e-12)
  }
}
@Test func footprintPenetration() {
  let a = Footprint(center: .zero, half: [1, 0.5], rotation: 0)
  #expect(a.penetration(Footprint(center: [2, 0], half: [1, 0.5], rotation: 0)) == 0)
  #expect(abs(a.penetration(Footprint(center: [1.9, 0], half: [1, 0.5], rotation: 0)) - 0.1) < 1e-9)
}
@Test func wallFootprintFollowsWall() {
  let w = WallSegment(id: UUID(), a: [1, 1], b: [3, 4], thickness: 0.2, height: 2.6)
  #expect(w.footprint.contains([1.01, 1.015]) && w.footprint.contains([2.99, 3.985]) && !w.footprint.contains([3, 1]))
  #expect(w.side(of: w.point(at: 1) + w.normal(.b)) == .b)
}
@Test func oklabRoundTrip() {
  for h in ["#000000", "#FFFFFF", "#B37E47", "#4C89C8"] { #expect(RGB(oklab: RGB(hex: h)!.oklab).hex == h) }
}

@MainActor @Suite struct SessionTests {
  func temp() -> URL { FileManager.default.temporaryDirectory.appending(path: "nook-\(UUID())") }
  func sofa() -> Asset { Asset(name: "Sofa", category: .seating, source: .parametric(type: "sofa_3seat", options: ["arms": "track"]), size: [2, 0.8, 0.9], finishes: ["fabric": Finish(RGB("#336655"), .velvet)]) }

  @Test func savesAndReopensIdentically() throws {
    let dir = temp(); defer { try? FileManager.default.removeItem(at: dir) }
    let s = try ProjectSession.create(Project(name: "Flat / 1"), in: dir)
    let blob = try s.vault.add(Data([1, 2, 3]), ext: "PNG")
    s.edit("Build") { p in
      let a = Corner([0, 0]), b = Corner([4, 0]); p.plan.corners = [a, b]
      let w = Wall(start: a.id, end: b.id); p.plan.walls = [w]; p.plan.openings = [Opening(wall: w.id, kind: .door, offset: 2)]
      p.design.items = [PlacedItem(asset: sofa(), position: [1, 2], rotation: 0.5)]
      p.design.wallFinishes[Design.wallKey(w.id, .a)] = Finish(RGB("#AABBCC"))
      p.moodboard.images = [BoardImage(file: blob, pixelSize: [10, 10])]
    }
    s.save(); #expect(s.saveError == nil)
    var back = try ProjectFile.read(s.url)
    #expect(ProjectFile.vault(s.url).data(blob) == Data([1, 2, 3]))
    back.modified = s.project.modified; back.created = s.project.created
    #expect(back == s.project)
    #expect(try ProjectSession.create(Project(name: "Flat / 1"), in: dir).url != s.url)
  }
  @Test func undoRedoCoalesceAndInteraction() {
    let s = ProjectSession(project: Project(name: "a"), url: temp())
    s.edit("n") { $0.name = "b" }
    for i in 0..<5 { s.edit("slide", coalesce: "k") { $0.name = "c\(i)" } }
    s.undo(); #expect(s.project.name == "b"); s.redo(); #expect(s.project.name == "c4")
    s.beginInteraction("drag"); s.updateInteraction { $0.name = "x" }; s.updateInteraction { $0.name = "y" }; s.cancelInteraction()
    #expect(s.project.name == "c4")
    s.beginInteraction("drag"); s.updateInteraction { $0.name = "x" }; s.updateInteraction { $0.name = "y" }; s.endInteraction()
    #expect(s.project.name == "y" && s.undoName == "drag"); s.undo(); #expect(s.project.name == "c4")
    s.undo(); s.undo(); #expect(s.project.name == "a" && !s.canUndo)
    s.edit("noop") { _ in }; #expect(!s.canUndo)
  }
  @Test func libraryCopiesFilesAndSurvivesCorruption() throws {
    let dir = temp(); defer { try? FileManager.default.removeItem(at: dir) }
    let project = FileVault(directory: dir.appending(path: "p")), folder = dir.appending(path: "lib")
    var a = sofa(); a.finishes["fabric"]?.image = try project.add(Data([9]), ext: "png")
    let lib = LibraryStore(folder: folder), saved = try lib.save(a, from: project)
    #expect(saved.id != a.id && lib.vault.data(a.finishes["fabric"]!.image!) == Data([9]))
    #expect(LibraryStore(folder: folder).library == lib.library)
    try Data("junk".utf8).write(to: folder.appending(path: "library.json"))
    #expect(LibraryStore(folder: folder).saveError != nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("library-unreadable") })
  }
}
