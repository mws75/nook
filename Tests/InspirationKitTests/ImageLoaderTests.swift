import CoreGraphics
import DesignCore
import Foundation
import ImageIO
import Testing
@testable import InspirationKit

@Suite struct ImageLoaderTests {
  /// Red on the left, blue on the right, 400 x 200.
  let image = Draw.canvas(400, 200) { g in
    g.setFillColor(Draw.color(RGB("#FF0000"))); g.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    g.setFillColor(Draw.color(RGB("#0000FF"))); g.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
  }

  @Test(arguments: ["public.png", "public.jpeg", "public.heic", "public.tiff"]) func formats(_ type: String) throws {
    let data = try #require(Draw.encode(image, type))
    let i = try #require(ImageLoader.load(data))
    #expect(i.width == 400 && i.height == 200)
    #expect(Draw.pixel(i, 50, 100).color.r > 0.85 && Draw.pixel(i, 350, 100).color.b > 0.85)
  }
  @Test func webP() throws {
    // 1 x 1 lossless WebP; macOS cannot write the format.
    let d = try #require(Data(base64Encoded: "UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA=="))
    #expect(ImageLoader.load(d)?.width == 1)
    #expect(ImageLoader.fileExtension(d) == "webp")
  }
  @Test func appliesOrientationAndLimit() throws {
    // Orientation 6: turn a quarter clockwise to view, so red ends up on top.
    let d = try #require(Draw.encode(image, "public.jpeg", [kCGImagePropertyOrientation: 6]))
    let i = try #require(ImageLoader.load(d))
    #expect(i.width == 200 && i.height == 400)
    #expect(Draw.pixel(i, 100, 40).color.r > 0.85 && Draw.pixel(i, 100, 360).color.b > 0.85)
    let small = try #require(ImageLoader.load(d, maxPixels: 100))
    #expect(small.width == 50 && small.height == 100)
  }
  @Test func pdf() throws {
    let out = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 360, height: 180)
    let consumer = try #require(CGDataConsumer(data: out))
    let g = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    g.beginPDFPage(nil); g.setFillColor(Draw.color(RGB("#FF0000"))); g.fill(CGRect(x: 0, y: 90, width: 90, height: 90)); g.endPDFPage(); g.closePDF()
    let i = try #require(ImageLoader.load(out as Data))
    #expect(i.width == 1100 && i.height == 550)
    #expect(Draw.pixel(i, 100, 100).color.g < 0.1 && Draw.pixel(i, 900, 400).color.g > 0.98)
    #expect(ImageLoader.load(out as Data, maxPixels: 500)?.width == 500)
    #expect(ImageLoader.fileExtension(out as Data) == "pdf")
    #expect(ImageLoader.load((out as Data).prefix(60)) == nil)
  }
  @Test func badDataIsNil() throws {
    var rng = SplitMix64(seed: 3)
    #expect(ImageLoader.load(Data()) == nil)
    #expect(ImageLoader.load(Data("<html>not an image</html>".utf8)) == nil)
    #expect(ImageLoader.load(Data((0..<5000).map { _ in UInt8.random(in: 0...255, using: &rng) })) == nil)
    // Damaged files may decode in part, but must never crash.
    for type in ["public.png", "public.jpeg", "public.heic"] {
      let good = try #require(Draw.encode(image, type))
      for _ in 0..<40 {
        var d = good.prefix(Int.random(in: 1...good.count, using: &rng))
        d[Int.random(in: 0..<d.count, using: &rng)] = UInt8.random(in: 0...255, using: &rng)
        _ = ImageLoader.load(Data(d))
      }
    }
  }
  @Test func pngKeepsTransparency() throws {
    let i = Draw.canvas(20, 20, alpha: true) { $0.setFillColor(Draw.color(RGB("#00FF00"))); $0.fill(CGRect(x: 0, y: 0, width: 10, height: 20)) }
    let data = try #require(ImageLoader.png(i))
    let back = try #require(ImageLoader.load(data))
    #expect(Draw.pixel(back, 15, 10).alpha == 0 && Draw.pixel(back, 5, 10).alpha == 1)
  }
}
