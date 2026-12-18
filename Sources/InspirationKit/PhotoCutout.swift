import CoreGraphics
import CoreImage
import Foundation
import Vision

public enum PhotoCutout {
  /// The main object with a transparent background, or nil when none is found. Cropped to the object.
  public static func subject(_ image: CGImage) async -> CGImage? {
    let handler = VNImageRequestHandler(cgImage: image), request = VNGenerateForegroundInstanceMaskRequest()
    guard (try? handler.perform([request])) != nil, let found = request.results?.first, let main = largest(found.instanceMask), found.allInstances.contains(main),
          let masked = try? found.generateMaskedImage(ofInstances: [main], from: handler, croppedToInstancesExtent: true) else { return nil }
    let picture = CIImage(cvPixelBuffer: masked)
    return CIContext().createCGImage(picture, from: picture.extent, format: .RGBA8, colorSpace: Pixels.sRGB)
  }

  /// Label covering the most pixels; 0 is background. Specks under 1% of the picture do not count.
  private static func largest(_ mask: CVPixelBuffer) -> Int? {
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(mask), CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8 else { return nil }
    let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask), row = CVPixelBufferGetBytesPerRow(mask)
    var count = [Int](repeating: 0, count: 256)
    for y in 0..<h { for x in 0..<w { count[Int(base.load(fromByteOffset: y * row + x, as: UInt8.self))] += 1 } }
    guard let best = (1..<256).max(by: { count[$0] < count[$1] }), count[best] * 100 > w * h else { return nil }
    return best
  }
}
