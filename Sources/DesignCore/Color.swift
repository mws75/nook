import Foundation

/// sRGB colour, components 0...1. Encoded as "#RRGGBB".
public struct RGB: Hashable, Sendable, Codable {
  public var r, g, b: Double
  public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
  public init?(hex: String) {
    let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
    self.init(Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255)
  }
  /// For literals in code; traps on a malformed string.
  public init(_ literal: StaticString) { self.init(hex: "\(literal)")! }
  public var hex: String {
    func c(_ v: Double) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
  }
  public init(from d: Decoder) throws {
    let c = try d.singleValueContainer(), s = try c.decode(String.self)
    guard let v = RGB(hex: s) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad colour \(s)") }
    self = v
  }
  public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(hex) }

  /// OKLab (L, a, b).
  public var oklab: SIMD3<Double> {
    func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    let (r, g, b) = (lin(r), lin(g), lin(b))
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
  }
  public init(oklab o: SIMD3<Double>) {
    let l = pow(o.x + 0.3963377774 * o.y + 0.2158037573 * o.z, 3)
    let m = pow(o.x - 0.1055613458 * o.y - 0.0638541728 * o.z, 3)
    let s = pow(o.x - 0.0894841775 * o.y - 1.2914855480 * o.z, 3)
    func gam(_ c: Double) -> Double { min(1, max(0, c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055)) }
    self.init(gam(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
              gam(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
              gam(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
  }
}

public enum MaterialKind: String, Codable, Sendable, CaseIterable {
  case paint, fabric, velvet, leather, wood, metal, glass, ceramic, stone, plastic, foliage, carpet, tile, mirror, glow, paper
}

/// Surface look of one material channel, wall side or floor.
public struct Finish: Hashable, Codable, Sendable {
  public var color: RGB
  public var kind: MaterialKind
  /// Image blob name in the owning FileVault, used as the surface texture.
  public var image: String?
  /// Real-world width in metres of one texture repeat. Nil stretches the image across the surface once.
  public var imageWidth: Double?
  public init(_ color: RGB, _ kind: MaterialKind = .paint, image: String? = nil, imageWidth: Double? = nil) {
    self.color = color; self.kind = kind; self.image = image; self.imageWidth = imageWidth
  }
}

public enum ColorRole: String, Codable, Sendable, CaseIterable { case walls, floor, largeFurniture, accent, secondAccent }

public struct Swatch: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var color: RGB
  public var role: ColorRole?
  public var weight: Double
  public init(color: RGB, role: ColorRole? = nil, weight: Double = 0) { self.color = color; self.role = role; self.weight = weight }
}

public struct Palette: Hashable, Codable, Sendable, Identifiable {
  public var id = UUID()
  public var name: String
  public var swatches: [Swatch]
  public init(name: String, swatches: [Swatch]) { self.name = name; self.swatches = swatches }
  public subscript(role: ColorRole) -> RGB? { swatches.first { $0.role == role }?.color }
}
