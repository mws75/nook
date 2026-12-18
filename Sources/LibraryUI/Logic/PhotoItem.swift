import CatalogKit
import CoreGraphics
import DesignCore
import Foundation
import ImageIO
import InspirationKit
import UniformTypeIdentifiers

/// Turns a photo plus a typed size into an asset.
enum PhotoItem {
  /// Whole-image crop, 0...1 from the top left.
  static let full = CGRect(x: 0, y: 0, width: 1, height: 1)

  static func crop(_ image: CGImage, to r: CGRect) -> CGImage {
    let w = Double(image.width), h = Double(image.height)
    return image.cropping(to: CGRect(x: r.minX * w, y: r.minY * h, width: max(1, r.width * w), height: max(1, r.height * h)).integral) ?? image
  }
  /// Colours of the main object, most common first. Uses the whole picture when no object stands out.
  static func colours(_ image: CGImage, wholePicture: Bool) async -> [RGB] {
    let subject = wholePicture ? nil : await PhotoCutout.subject(image)
    return await Task.detached(priority: .userInitiated) {
      func read(_ i: [CGImage]) -> [RGB] { PaletteExtractor.extract(i, name: "Photo").swatches.sorted { $0.weight > $1.weight }.map(\.color) }
      let all = read([subject ?? image])
      guard subject == nil, !wholePicture else { return all }
      // No object found: what runs along the edges is most likely the wall and floor behind it.
      let behind = read(edges(image)), rest = all.filter { c in !behind.contains { gap($0, c) < 0.07 } }
      return rest.isEmpty ? all : rest
    }.value
  }
  /// Thin strips from the top and both sides.
  private static func edges(_ i: CGImage) -> [CGImage] {
    let w = i.width, h = i.height, t = max(1, min(w, h) / 25)
    return [CGRect(x: 0, y: 0, width: w, height: t), CGRect(x: 0, y: 0, width: t, height: h), CGRect(x: w - t, y: 0, width: t, height: h)].compactMap(i.cropping)
  }
  /// Does the photo itself cover this item?
  static func isPictured(_ a: Asset) -> Bool { a.category == .rugs || a.type == "wall_art" }
  static func pictureChannel(_ a: Asset) -> String? { a.type.map(BuiltInCatalog.imageChannel) ?? Channels.ordered(a).first }

  /// Wood and metal parts keep a believable colour: only a photo colour close to the usual one is used, unless the part is the whole item.
  static func finishes(_ base: Asset, colours: [RGB]) -> [String: Finish] {
    guard let main = colours.first, !isPictured(base) else { return base.finishes }
    var out = base.finishes, rest = Array(colours.dropFirst())
    for (i, name) in Channels.ordered(base).enumerated() {
      guard var f = base.finishes[name] else { continue }
      switch f.kind {
      case .glass, .mirror, .glow, .foliage: continue
      case .wood, .metal:
        if let near = colours.min(by: { hueGap($0, f.color) < hueGap($1, f.color) }), hueGap(near, f.color) < 0.1 { f.color = near }
        // A blue dresser is painted, not blue wood.
        else if i == 0 { f.color = main; if f.kind == .wood { f.kind = .paint } }
        else { continue }
      default:
        if i == 0 { f.color = main }
        // Cushions and blankets are the part that stands out.
        else if name == "accent", let k = rest.indices.max(by: { gap(rest[$0], main) < gap(rest[$1], main) }) { f.color = rest.remove(at: k) }
        else if !rest.isEmpty { f.color = rest.removeFirst() } else { continue }
      }
      out[name] = f
    }
    return out
  }
  static func gap(_ a: RGB, _ b: RGB) -> Double { let d = a.oklab - b.oklab; return (d * d).sum().squareRoot() }

  /// Like `gap`, but hue matters more than lightness: an equally light green and grey are far apart.
  static func hueGap(_ a: RGB, _ b: RGB) -> Double { let d = (a.oklab - b.oklab) * SIMD3(0.6, 2.5, 2.5); return (d * d).sum().squareRoot() }

  static func make(_ base: Asset, name: String, size: Vec3, finishes: [String: Finish], picture: String?) -> Asset {
    var a = base
    a.id = UUID(); a.name = name; a.size = size; a.finishes = finishes
    // The typed size is the truth, even outside the usual range.
    a.minSize = pointwiseMin(a.minSize, size); a.maxSize = pointwiseMax(a.maxSize, size)
    if let picture, let c = pictureChannel(a) {
      a.finishes[c] = Finish(finishes[c]?.color ?? RGB("#FFFFFF"), a.category == .rugs ? .carpet : .paper, image: picture)
    }
    return a
  }
  static func jpeg(_ image: CGImage, maxPixels: Int = 1600) -> Data? {
    let scale = min(1, Double(maxPixels) / Double(max(image.width, image.height))), w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let d = NSMutableData()
    guard let small = c.makeImage(), let out = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(out, small, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
    return CGImageDestinationFinalize(out) ? d as Data : nil
  }
}
