import CoreGraphics
import DesignCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageLoader {
  /// PNG, JPEG, HEIC, WebP, or page 1 of a PDF at 220 dpi. Applies EXIF rotation and limits the long edge.
  public static func load(_ data: Data, maxPixels: Int = 3000) -> CGImage? {
    guard data.count > 8, maxPixels > 0 else { return nil }
    return isPDF(data) ? pdf(data, maxPixels) : bitmap(data, maxPixels)
  }

  public static func png(_ image: CGImage) -> Data? { encode(image, .png, nil) }

  /// Smaller than PNG for photographs. Transparency is lost.
  public static func jpeg(_ image: CGImage, quality: Double = 0.88) -> Data? {
    encode(image, .jpeg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
  }

  /// File extension for image data the app can open, or nil when it is not a picture or PDF.
  public static func fileExtension(_ data: Data) -> String? {
    if isPDF(data) { return "pdf" }
    guard let s = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(s) > 0, let id = CGImageSourceGetType(s) else { return nil }
    return UTType(id as String)?.preferredFilenameExtension
  }

  static func isPDF(_ data: Data) -> Bool { data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil }

  private static func encode(_ image: CGImage, _ type: UTType, _ options: CFDictionary?) -> Data? {
    let out = NSMutableData()
    guard let d = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(d, image, options)
    return CGImageDestinationFinalize(d) ? out as Data : nil
  }

  private static func bitmap(_ data: Data, _ maxPixels: Int) -> CGImage? {
    guard let s = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(s) > 0 else { return nil }
    let i = CGImageSourceGetPrimaryImageIndex(s)
    guard let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any],
          let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int,
          w > 0, h > 0, w <= 60_000, h <= 60_000, w * h <= 400_000_000 else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: min(maxPixels, max(w, h)), kCGImageSourceShouldCacheImmediately: true]
    return CGImageSourceCreateThumbnailAtIndex(s, i, options as CFDictionary)
  }

  private static func pdf(_ data: Data, _ maxPixels: Int) -> CGImage? {
    guard let provider = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(provider), doc.isUnlocked, let page = doc.page(at: 1) else { return nil }
    let box = page.getBoxRect(.cropBox), turned = abs(page.rotationAngle / 90) % 2 == 1
    let size = turned ? CGSize(width: box.height, height: box.width) : box.size
    guard size.width > 1, size.height > 1, size.width < 100_000, size.height < 100_000 else { return nil }
    let scale = min(220.0 / 72, Double(maxPixels) / max(size.width, size.height))
    let w = max(1, Int((size.width * scale).rounded())), h = max(1, Int((size.height * scale).rounded()))
    guard let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: Pixels.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    g.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: w, height: h))
    g.interpolationQuality = .high
    g.scaleBy(x: scale, y: scale)
    // At the page's own size this transform only handles rotation and the crop offset.
    g.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
    g.drawPDFPage(page)
    return g.makeImage()
  }
}

enum Pixels {
  static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

  /// Opaque pixels of a small copy of the image, in OKLab.
  static func oklab(_ image: CGImage, side: Int) -> [SIMD3<Double>] {
    let k = min(1, Double(side) / Double(max(image.width, image.height)))
    let w = max(1, Int(Double(image.width) * k)), h = max(1, Int(Double(image.height) * k))
    var b = [UInt8](repeating: 0, count: w * h * 4)
    let drawn = b.withUnsafeMutableBytes { p -> Bool in
      guard let g = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: sRGB,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      g.interpolationQuality = .medium
      g.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard drawn else { return [] }
    return (0..<w * h).compactMap { i in
      let a = Double(b[i * 4 + 3])
      guard a >= 128 else { return nil }
      return RGB(min(1, Double(b[i * 4]) / a), min(1, Double(b[i * 4 + 1]) / a), min(1, Double(b[i * 4 + 2]) / a)).oklab
    }
  }
}
