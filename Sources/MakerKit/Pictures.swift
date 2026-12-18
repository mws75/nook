import CoreGraphics
import CoreImage
import CoreText
import DesignCore
import Foundation
import ImageIO
import InspirationKit
import UniformTypeIdentifiers

enum Pictures {
  static func jpeg(_ i: CGImage, pixels: Int, quality: Double = 0.86) -> Data? {
    let k = min(1, Double(pixels) / Double(max(i.width, i.height))), w = max(1, Int(Double(i.width) * k)), h = max(1, Int(Double(i.height) * k))
    guard let c = canvas(w, h) else { return nil }
    c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
    let d = NSMutableData()
    guard let small = c.makeImage(), let out = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(out, small, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    return CGImageDestinationFinalize(out) ? d as Data : nil
  }
  /// How different two pictures look, 0 (the same) to 1: the mean difference of their colors when both are shrunk to a small square.
  static func difference(_ a: CGImage, _ b: CGImage) -> Double {
    let n = 128
    func small(_ i: CGImage) -> [UInt8]? {
      guard let c = canvas(n, n) else { return nil }
      c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
      return c.data.map { Array(UnsafeBufferPointer(start: $0.assumingMemoryBound(to: UInt8.self), count: c.bytesPerRow * n)) }
    }
    guard let x = small(a), let y = small(b), x.count == y.count else { return 1 }
    var sum = 0
    for k in stride(from: 0, to: x.count, by: 4) { sum += abs(Int(x[k]) - Int(y[k])) + abs(Int(x[k + 1]) - Int(y[k + 1])) + abs(Int(x[k + 2]) - Int(y[k + 2])) }
    return Double(sum) / Double(x.count / 4 * 3 * 255)
  }
  static func canvas(_ w: Int, _ h: Int) -> CGContext? {
    guard let s = CGColorSpace(name: CGColorSpace.sRGB), let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: s, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    c.setFillColor(CGColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); return c
  }
  /// Pulls a four-cornered piece of a photo flat. Corners are 0...1 from the top left: top left, top right, bottom right, bottom left.
  static func flatten(_ i: CGImage, _ q: [Vec2]) -> CGImage? {
    guard q.count == 4 else { return nil }
    let w = Double(i.width), h = Double(i.height), at = { (k: Int) in CIVector(x: q[k].x * w, y: (1 - q[k].y) * h) }
    let out = CIImage(cgImage: i).applyingFilter("CIPerspectiveCorrection", parameters: ["inputTopLeft": at(0), "inputTopRight": at(1), "inputBottomRight": at(2), "inputBottomLeft": at(3)])
    guard out.extent.width >= 4, out.extent.height >= 4, out.extent.width < 20000, out.extent.height < 20000 else { return nil }
    return CIContext().createCGImage(out, from: out.extent)
  }
  /// Labelled pictures in rows.
  static func sheet(_ rows: [[(String, CGImage)]], cell: Int = 520) -> CGImage? {
    let wide = rows.map(\.count).max() ?? 0, bar = 26
    guard wide > 0, let c = canvas(wide * cell, rows.count * (cell + bar)) else { return nil }
    c.interpolationQuality = .high
    for (r, row) in rows.enumerated() { for (k, (label, i)) in row.enumerated() {
      let x = k * cell, y = (rows.count - 1 - r) * (cell + bar), s = min(Double(cell - 8) / Double(i.width), Double(cell - 8) / Double(i.height)), w = Double(i.width) * s, h = Double(i.height) * s
      c.draw(i, in: CGRect(x: Double(x) + (Double(cell) - w) / 2, y: Double(y) + (Double(cell) - h) / 2, width: w, height: h))
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica-Bold" as CFString, 17, nil)]))
      c.textPosition = CGPoint(x: x + 8, y: y + cell + 5); CTLineDraw(line, c)
    } }
    return c.makeImage()
  }

  /// Outline of an object: how wide it is in each of ten bands from the top, as a share of its height.
  struct Outline: Equatable, Sendable { var widths: [Double], aspect: Double }
  static func outline(_ cut: CGImage) -> Outline? {
    let n = 200, w = n, h = n; var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let s = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    let k = min(Double(w) / Double(cut.width), Double(h) / Double(cut.height))
    px.withUnsafeMutableBytes { b in
      CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: s, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(cut, in: CGRect(x: 0, y: 0, width: Double(cut.width) * k, height: Double(cut.height) * k))
    }
    let on = { (x: Int, y: Int) in px[(y * w + x) * 4 + 3] > 110 }
    var x0 = w, x1 = -1, y0 = h, y1 = -1
    for y in 0..<h { for x in 0..<w where on(x, y) { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
    guard x1 - x0 > 8, y1 - y0 > 8 else { return nil }
    let tall = Double(y1 - y0 + 1)
    let widths = (0..<10).map { b -> Double in
      let from = y0 + Int(Double(b) / 10 * tall), to = max(from + 1, y0 + Int(Double(b + 1) / 10 * tall)); var sum = 0.0
      for y in from..<min(h, to) { let r = (x0...x1).filter { on($0, y) }; if let a = r.first, let z = r.last { sum += Double(z - a + 1) } }
      return sum / Double(to - from) / tall
    }
    return Outline(widths: widths, aspect: Double(x1 - x0 + 1) / tall)
  }
  static func compare(_ photo: Outline, _ render: Outline) -> String {
    let f = { (v: [Double]) in v.map { String(format: "%.2f", $0) }.joined(separator: " ") }
    return "width/height: photo \(String(format: "%.2f", photo.aspect)), render \(String(format: "%.2f", render.aspect)). Outline width in ten bands from the top, as a share of height: photo \(f(photo.widths)); render \(f(render.widths))"
  }
}
