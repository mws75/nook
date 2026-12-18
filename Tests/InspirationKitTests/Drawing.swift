import CoreGraphics
import DesignCore
import Foundation
import ImageIO
@testable import InspirationKit

/// Test pictures are drawn here, never read from the user's files.
enum Draw {
  static func canvas(_ w: Int, _ h: Int, alpha: Bool = false, _ body: (CGContext) -> Void) -> CGImage {
    let info: CGImageAlphaInfo = alpha ? .premultipliedLast : .noneSkipLast
    let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: Pixels.sRGB, bitmapInfo: info.rawValue)!
    if !alpha { g.setFillColor(color(RGB("#FFFFFF"))); g.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
    body(g)
    return g.makeImage()!
  }
  static func color(_ c: RGB) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1) }

  /// Horizontal bands with known areas, side-to-side shading and noise.
  static func bands(_ bands: [(RGB, Double)], seed: UInt64 = 7) -> CGImage {
    let n = 480
    var rng = SplitMix64(seed: seed), b = [UInt8](repeating: 255, count: n * n * 4), y = 0
    for (c, share) in bands {
      let end = min(n, y + Int((share * Double(n)).rounded()))
      while y < end {
        for x in 0..<n {
          let k = 1 - 0.1 * Double(x) / Double(n) + Double.random(in: -0.03...0.03, using: &rng)
          for (i, v) in [c.r, c.g, c.b].enumerated() { b[(y * n + x) * 4 + i] = UInt8(min(255, max(0, v * 255 * k))) }
        }
        y += 1
      }
    }
    let p = CGDataProvider(data: Data(b) as CFData)!
    return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: Pixels.sRGB,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
  }

  static func encode(_ i: CGImage, _ type: String, _ options: [CFString: Any] = [:]) -> Data? {
    let d = NSMutableData()
    guard let out = CGImageDestinationCreateWithData(d, type as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(out, i, options as CFDictionary)
    return CGImageDestinationFinalize(out) ? d as Data : nil
  }
  static func pixel(_ i: CGImage, _ x: Int, _ y: Int) -> (color: RGB, alpha: Double) {
    var b = [UInt8](repeating: 0, count: 4)
    let g = CGContext(data: &b, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: Pixels.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.draw(i, in: CGRect(x: -x, y: y - i.height + 1, width: i.width, height: i.height))
    return (RGB(Double(b[0]) / 255, Double(b[1]) / 255, Double(b[2]) / 255), Double(b[3]) / 255)
  }
  /// Writes to out/ in the working copy, for looking at by eye.
  static func save(_ i: CGImage, _ name: String) {
    let dir = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "out")
    guard ProcessInfo.processInfo.environment["NOOK_TEST_IMAGES"] != nil else { return }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? ImageLoader.png(i)?.write(to: dir.appending(path: name + ".png"))
  }
}
