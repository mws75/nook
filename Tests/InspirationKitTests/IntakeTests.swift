import AppKit
import CoreGraphics
import DesignCore
import Foundation
import Testing
@testable import InspirationKit

@Suite(.serialized) struct IntakeTests {
  let image = Draw.bands([(RGB("#3366AA"), 0.5), (RGB("#EEDDCC"), 0.5)])
  func board(_ body: (NSPasteboard) -> Void) -> ImageDrop {
    let p = NSPasteboard(name: .init("nook-test-\(UUID().uuidString)"))
    defer { p.releaseGlobally() }
    p.clearContents(); body(p)
    return ImageIntake.read(p)
  }
  func ready(_ d: ImageDrop) -> [ReadyImage] { d.items.compactMap(ImageIntake.prepare) }

  @Test func filesPicturesAndLinks() throws {
    let png = try #require(ImageLoader.png(image)), f = FileManager.default.temporaryDirectory.appending(path: "nook-\(UUID().uuidString).png")
    try png.write(to: f); defer { try? FileManager.default.removeItem(at: f) }
    #expect(ready(board { $0.writeObjects([f as NSURL]) }).count == 1)
    let copied = board { $0.setData(png, forType: .png); $0.setString("https://www.pinterest.com/pin/1/", forType: .init("org.chromium.source-url")) }
    #expect(ready(copied).first?.pixelSize == [480, 480] && copied.link == "https://www.pinterest.com/pin/1/")
    let inline = board { $0.setString("<img src=\"data:image/png;base64,\(png.base64EncodedString())\">", forType: .html) }
    #expect(ready(inline).count == 1)
    let page = board { $0.writeObjects([NSURL(string: "https://www.pinterest.com/pin/2/")!]) }
    #expect(page.items.isEmpty && page.link == "https://www.pinterest.com/pin/2/")
    #expect(board { $0.setString("just some words", forType: .string) }.isEmpty)
    #expect(board { $0.setString("javascript:alert(1)", forType: .string) }.isEmpty)
  }
  @Test func prepares() throws {
    let tiff = try #require(Draw.encode(image, "public.tiff"))
    #expect(ImageIntake.prepare(.data(tiff))?.ext == "jpg")
    let clear = Draw.canvas(50, 50, alpha: true) { $0.setFillColor(Draw.color(RGB("#00FF00"))); $0.fill(CGRect(x: 0, y: 0, width: 20, height: 20)) }
    let t = try #require(Draw.encode(clear, "public.tiff"))
    #expect(ImageIntake.prepare(.data(t))?.ext == "png")
    #expect(ImageIntake.prepare(.data(Data("nope".utf8))) == nil && ImageIntake.prepare(.file(URL(filePath: "/nowhere.png"))) == nil)
  }
  @Test func paletteRolesSwap() {
    var p = Palette(name: "", swatches: [Swatch(color: RGB("#FFFFFF"), role: .walls), Swatch(color: RGB("#000000"), role: .accent), Swatch(color: RGB("#FF0000"))])
    p.assign(p.swatches[1].id, to: .walls)
    #expect(p[.walls]?.hex == "#000000" && p[.accent]?.hex == "#FFFFFF")
    p.assign(p.swatches[2].id, to: .accent)
    #expect(p[.accent]?.hex == "#FF0000" && p.swatches[0].role == nil)
    p.add(RGB("#00FF00"), role: .accent)
    #expect(p.swatches[3].role == nil)
    #expect(p.copy() != p && p.copy().swatches.map(\.color) == p.swatches.map(\.color))
  }
}

@Suite struct StyleTests {
  func style(_ c: [(String, Double)]) -> DesignStyle? { StyleRules.rank(Palette(name: "", swatches: c.compactMap { h, w in RGB(hex: h).map { Swatch(color: $0, weight: w) } }), tags: []).first?.style }
  @Test func rulesMatchTypicalBoards() {
    #expect(style([("#F4F2EE", 0.6), ("#D9BC94", 0.25), ("#B9B4AA", 0.15)]) == .scandinavian)
    #expect(style([("#2B2B2D", 0.5), ("#6B6662", 0.3), ("#8C5A3C", 0.2)]) == .industrial)
    #expect(style([("#F5F8F9", 0.5), ("#5E93B5", 0.3), ("#E3D3B8", 0.2)]) == .coastal)
    #expect(style([("#FAFAFA", 0.85), ("#E4E4E4", 0.15)]) == .minimalist)
    #expect([.maximalist, .eclectic, .bohemian].contains(style([("#C22E5A", 0.25), ("#1E6F6B", 0.25), ("#E0A020", 0.25), ("#5B3A8C", 0.25)])))
  }
  @Test func alwaysAnswers() async throws {
    #expect(await StyleTagger.guess([], palette: Palette(name: "", swatches: [])) == nil)
    let i = Draw.bands([(RGB("#F4F2EE"), 0.6), (RGB("#D9BC94"), 0.3), (RGB("#8A9A86"), 0.1)])
    let t = ContinuousClock(), p = PaletteExtractor.extract([i], name: "")
    var g: StyleGuess?
    let time = await t.measure { g = await StyleTagger.guess([i], palette: p) }
    print("style:", try #require(g).style, g?.confidence ?? 0, g?.reason ?? "", g?.tags ?? [], time)
    #expect(g?.reason.isEmpty == false)
  }
  @Test func cutoutOnDrawnObject() async {
    #expect(await PhotoCutout.subject(Draw.canvas(400, 400) { _ in }) == nil)
  }
}
